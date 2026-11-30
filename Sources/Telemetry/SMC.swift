import CSystem
import IOKit

/// Reads keys from the System Management Controller: temperatures, fans, and power.
final class SMC {
    private var connection: io_connect_t = 0
    private var infoCache: [UInt32: SMCKeyInfo] = [:]

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit { IOServiceClose(connection) }

    /// The decoded value of `key`, or nil if the key does not exist on this Mac.
    func value(_ key: String) -> Double? {
        guard let (type, bytes) = raw(key) else { return nil }
        return SMC.decode(type: type, bytes: bytes)
    }

    /// Every key name the SMC exposes.
    func allKeys() -> [String] {
        guard let count = value("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            var input = SMCParam()
            input.data8 = UInt8(kSMCGetKeyFromIndex)
            input.data32 = index
            return call(&input).map { SMC.string(fromFourCC: $0.key) }
        }
    }

    private func raw(_ key: String) -> (type: String, bytes: [UInt8])? {
        let code = SMC.fourCC(key)
        guard let info = keyInfo(code) else { return nil }
        var input = SMCParam()
        input.key = code
        input.keyInfo.dataSize = info.dataSize
        input.data8 = UInt8(kSMCReadKey)
        guard var output = call(&input) else { return nil }
        let bytes = withUnsafeBytes(of: &output.bytes) { Array($0.prefix(Int(info.dataSize))) }
        return (SMC.string(fromFourCC: info.dataType), bytes)
    }

    private func keyInfo(_ code: UInt32) -> SMCKeyInfo? {
        if let cached = infoCache[code] { return cached }
        var input = SMCParam()
        input.key = code
        input.data8 = UInt8(kSMCGetKeyInfo)
        guard let output = call(&input) else { return nil }
        infoCache[code] = output.keyInfo
        return output.keyInfo
    }

    private func call(_ input: inout SMCParam) -> SMCParam? {
        var output = SMCParam()
        var outputSize = MemoryLayout<SMCParam>.stride
        let result = IOConnectCallStructMethod(
            connection, UInt32(kSMCHandleYPCEvent),
            &input, MemoryLayout<SMCParam>.stride,
            &output, &outputSize
        )
        guard result == kIOReturnSuccess, output.result == 0 else { return nil }
        return output
    }

    // MARK: - Encoding

    nonisolated static func fourCC(_ string: String) -> UInt32 {
        string.utf8.prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    nonisolated static func string(fromFourCC code: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Decodes SMC bytes. Apple Silicon uses little-endian `flt `; the integer and fixed-point types are big-endian.
    nonisolated static func decode(type: String, bytes: [UInt8]) -> Double? {
        func bigEndian(_ count: Int) -> UInt64? {
            guard bytes.count >= count else { return nil }
            return bytes.prefix(count).reduce(0) { $0 << 8 | UInt64($1) }
        }
        switch type {
        case "flt ":
            guard bytes.count >= 4 else { return nil }
            let bits = bytes.prefix(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return Double(Float(bitPattern: bits))
        case "ui8 ", "ui16", "ui32":
            return bigEndian(bytes.count).map { Double($0) }
        case "si8 ":
            return bytes.first.map { Double(Int8(bitPattern: $0)) }
        case "si16":
            return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) }
        case "sp78":
            return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) / 256 }
        case "fpe2":
            return bigEndian(2).map { Double($0) / 4 }
        default:
            return nil
        }
    }
}
