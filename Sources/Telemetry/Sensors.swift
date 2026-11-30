struct Fan {
    var rpm: Double
    var minRPM: Double
    var maxRPM: Double
}

struct Thermals {
    var performanceCores: Double?
    var efficiencyCores: Double?
    var gpu: Double?
    var ssd: Double?
    var battery: Double?
    var fans: [Fan]
    /// Whole-system power draw in watts.
    var systemPower: Double?
}

/// Temperatures, fans, and power from the SMC.
final class SensorReader {
    private let smc = SMC()
    private let ssd = HIDTemperature(productPrefix: "NAND")
    private let performanceKeys: [String]
    private let efficiencyKeys: [String]
    private let gpuKeys: [String]
    private let fanCount: Int
    /// Last reading of each temperature key.
    private var latest: [String: Double] = [:]
    private var nextKeyIndex = 0

    init() {
        let keys = smc?.allKeys() ?? []
        performanceKeys = Self.temperatureKeys(keys, prefix: "Tp")
        efficiencyKeys = Self.temperatureKeys(keys, prefix: "Te")
        gpuKeys = Self.temperatureKeys(keys, prefix: "Tg")
        fanCount = Int(smc?.value("FNum") ?? 0)
    }

    func read() -> Thermals {
        refreshTemperatures()
        return Thermals(
            performanceCores: average(performanceKeys),
            efficiencyCores: average(efficiencyKeys),
            gpu: average(gpuKeys),
            ssd: ssd?.read(),
            battery: smc?.value("TB0T"),
            fans: (0..<fanCount).compactMap { index in
                guard let rpm = smc?.value("F\(index)Ac") else { return nil }
                return Fan(rpm: rpm, minRPM: smc?.value("F\(index)Mn") ?? 0, maxRPM: smc?.value("F\(index)Mx") ?? 0)
            },
            systemPower: smc?.value("PSTR")
        )
    }

    /// Sensor keys such as "Tp0D" or "Tg1U". Keys like "Tpx0" are derived values and are skipped.
    static func temperatureKeys(_ keys: [String], prefix: String) -> [String] {
        keys.filter { key in
            key.count == 4 && key.hasPrefix(prefix) && key.dropFirst(2).first?.isNumber == true
        }
    }

    /// An M4 Max has about 140 temperature keys and each SMC read takes about 0.2 ms.
    /// So each call reads one third of the keys, and every key is at most three samples old.
    private func refreshTemperatures() {
        let keys = performanceKeys + efficiencyKeys + gpuKeys
        guard !keys.isEmpty else { return }
        let count = latest.isEmpty ? keys.count : (keys.count + 2) / 3
        for _ in 0..<count {
            let key = keys[nextKeyIndex]
            latest[key] = smc?.value(key)
            nextKeyIndex = (nextKeyIndex + 1) % keys.count
        }
    }

    /// Mean of the plausible readings. Sensors of idle or absent blocks can read 0.
    private func average(_ keys: [String]) -> Double? {
        let values = keys.compactMap { latest[$0] }.filter { (1...150).contains($0) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}
