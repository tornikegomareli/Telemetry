import Testing
@testable import Telemetry

struct SMCDecodingTests {
    @Test func `flt is little-endian Float32`() {
        let bytes = withUnsafeBytes(of: Float(42.5).bitPattern.littleEndian, Array.init)
        #expect(SMC.decode(type: "flt ", bytes: bytes) == 42.5)
    }

    @Test(arguments: [
        ("sp78", [0x2A, 0x80], 42.5),
        ("sp78", [0xFF, 0x00], -1.0),
        ("fpe2", [0x1C, 0x20], 1800.0),
        ("ui8 ", [0x02], 2.0),
        ("ui16", [0x01, 0x00], 256.0),
        ("ui32", [0x00, 0x00, 0x0D, 0xBA], 3514.0),
        ("si16", [0xFF, 0xFE], -2.0),
    ] as [(String, [UInt8], Double)])
    func `fixed-point and integer types are big-endian`(type: String, bytes: [UInt8], expected: Double) {
        #expect(SMC.decode(type: type, bytes: bytes) == expected)
    }

    @Test func `unknown types and short buffers give nil`() {
        #expect(SMC.decode(type: "ch8*", bytes: [0x41]) == nil)
        #expect(SMC.decode(type: "flt ", bytes: [0x00, 0x01]) == nil)
    }

    @Test func `four-character codes round-trip`() {
        #expect(SMC.fourCC("#KEY") == 0x234B_4559)
        #expect(SMC.string(fromFourCC: SMC.fourCC("Tp0D")) == "Tp0D")
    }
}

struct SamplerMathTests {
    @Test func `CPU usage is weighted across cores`() {
        let old = [CPUSampler.Ticks(user: 0, system: 0, idle: 0, nice: 0),
                   CPUSampler.Ticks(user: 0, system: 0, idle: 0, nice: 0)]
        let new = [CPUSampler.Ticks(user: 50, system: 25, idle: 25, nice: 0),   // 75% busy
                   CPUSampler.Ticks(user: 0, system: 0, idle: 100, nice: 0)]    // idle
        let usage = CPUSampler.usage(from: old, to: new)
        #expect(usage.cores == [0.75, 0])
        #expect(usage.user == 0.25)
        #expect(usage.system == 0.125)
    }

    @Test func `CPU ticks that wrap past UInt32 max still give the right delta`() {
        let old = [CPUSampler.Ticks(user: .max - 9, system: 0, idle: .max - 9, nice: 0)]
        let new = [CPUSampler.Ticks(user: 10, system: 0, idle: 10, nice: 0)]   // +20 user, +20 idle
        #expect(CPUSampler.usage(from: old, to: new).cores == [0.5])
    }

    @Test func `network delta wraps per interface and ignores new interfaces`() {
        let old: NetworkSampler.Counters = ["en0": (received: .max - 99, sent: 1000)]
        let new: NetworkSampler.Counters = ["en0": (received: 100, sent: 1500), "en5": (received: 9999, sent: 9999)]
        let delta = NetworkSampler.delta(from: old, to: new)
        #expect(delta.received == 200)
        #expect(delta.sent == 500)
    }

    @Test func `processes group under their outermost app bundle`() {
        let helper = "/Applications/Dia.app/Contents/Frameworks/ArcCore.framework/Helpers/Browser Helper.app/Contents/MacOS/Browser Helper"
        #expect(ProcessSampler.appBundle(inPath: helper)?.name == "Dia")
        #expect(ProcessSampler.appBundle(inPath: helper)?.path == "/Applications/Dia.app")
        #expect(ProcessSampler.appBundle(inPath: "/usr/bin/python3") == nil)
    }

    @Test func `temperature keys skip derived values`() {
        let keys = ["Tp01", "Tp0D", "Tpx0", "Te05", "Tg1U", "TpA", "TB0T"]
        #expect(SensorReader.temperatureKeys(keys, prefix: "Tp") == ["Tp01", "Tp0D"])
        #expect(SensorReader.temperatureKeys(keys, prefix: "Tg") == ["Tg1U"])
    }
}

struct PresentationTests {
    @Test func `history keeps only the newest values`() {
        var history = History()
        for value in 0..<(History.capacity + 5) { history.append(Double(value)) }
        #expect(history.values.count == History.capacity)
        #expect(history.values.first == 5)
    }

    @Test func `normalizing never divides by less than the floor`() {
        #expect(normalized([10, 20], floor: 100) == [0.1, 0.2])
        #expect(normalized([200, 100], floor: 100) == [1, 0.5])
    }

    @Test(arguments: [(5, "5m"), (125, "2h 5m"), (1500, "1d 1h")])
    func `durations are compact`(minutes: Int, expected: String) {
        #expect(Format.duration(minutes: minutes) == expected)
    }
}
