import Foundation

struct GPUUsage {
    var utilization: Double
    var memoryInUse: UInt64
}

struct Battery {
    var percent: Int
    var isCharging: Bool
    var isPluggedIn: Bool
    /// Positive while charging, negative while draining.
    var watts: Double
    var minutesRemaining: Int?
}

struct NetworkRate {
    var download: Double
    var upload: Double
}

struct DiskStatus {
    var free: Int64
    var total: Int64
    var readRate: Double
    var writeRate: Double
}

enum GPUSampler {
    static func sample() -> GPUUsage? {
        for properties in System.registryProperties("IOAccelerator", keys: ["PerformanceStatistics"]) {
            guard let stats = properties["PerformanceStatistics"] as? [String: Any],
                  let utilization = stats["Device Utilization %"] as? Int else { continue }
            let memory = (stats["In use system memory"] as? NSNumber)?.uint64Value ?? 0
            return GPUUsage(utilization: Double(utilization) / 100, memoryInUse: memory)
        }
        return nil
    }
}

enum BatterySampler {
    static func sample() -> Battery? {
        guard let properties = System.registryProperties("AppleSmartBattery", keys: [
            "CurrentCapacity", "Voltage", "Amperage", "TimeRemaining", "IsCharging", "ExternalConnected",
        ]).first,
              let percent = properties["CurrentCapacity"] as? Int else { return nil }
        let millivolts = (properties["Voltage"] as? NSNumber)?.doubleValue ?? 0
        let milliamps = (properties["Amperage"] as? NSNumber)?.int64Value ?? 0
        let minutes = properties["TimeRemaining"] as? Int
        return Battery(
            percent: percent,
            isCharging: properties["IsCharging"] as? Bool ?? false,
            isPluggedIn: properties["ExternalConnected"] as? Bool ?? false,
            watts: millivolts * Double(milliamps) / 1_000_000,
            // The battery reports 65535 while it is still estimating.
            minutesRemaining: minutes.flatMap { $0 > 0 && $0 < 65535 ? $0 : nil }
        )
    }
}

struct NetworkSampler {
    typealias Counters = [String: (received: UInt32, sent: UInt32)]
    private var previous: Counters?

    mutating func sample(elapsed: Double) -> NetworkRate? {
        let current = Self.readCounters()
        defer { previous = current }
        guard let previous, elapsed > 0 else { return nil }
        let delta = Self.delta(from: previous, to: current)
        return NetworkRate(download: Double(delta.received) / elapsed, upload: Double(delta.sent) / elapsed)
    }

    /// Interface counters are 32-bit and wrap, so each interface uses wrapping subtraction.
    static func delta(from old: Counters, to new: Counters) -> (received: UInt64, sent: UInt64) {
        new.reduce(into: (received: UInt64(0), sent: UInt64(0))) { sum, entry in
            guard let before = old[entry.key] else { return }
            sum.received += UInt64(entry.value.received &- before.received)
            sum.sent += UInt64(entry.value.sent &- before.sent)
        }
    }

    /// Byte counters of Ethernet and Wi-Fi interfaces ("en*"). VPN tunnels are skipped to avoid double counting.
    private static func readCounters() -> Counters {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [:] }
        defer { freeifaddrs(first) }
        var counters: Counters = [:]
        var cursor = first
        while let entry = cursor?.pointee {
            defer { cursor = entry.ifa_next }
            guard entry.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            counters[name] = (data.ifi_ibytes, data.ifi_obytes)
        }
        return counters
    }
}

struct DiskSampler {
    private var previous: (read: UInt64, written: UInt64)?
    private var space: (free: Int64, total: Int64) = (0, 0)
    private var ticksUntilSpaceRefresh = 0

    mutating func sample(elapsed: Double) -> DiskStatus? {
        // Free space changes slowly and is costly to compute, so refresh it every 15 samples.
        if ticksUntilSpaceRefresh == 0 {
            space = Self.readSpace()
            ticksUntilSpaceRefresh = 15
        }
        ticksUntilSpaceRefresh -= 1

        let current = Self.readCounters()
        defer { previous = current }
        guard let previous, elapsed > 0 else { return nil }
        return DiskStatus(
            free: space.free, total: space.total,
            readRate: Double(current.read &- previous.read) / elapsed,
            writeRate: Double(current.written &- previous.written) / elapsed
        )
    }

    private static func readCounters() -> (read: UInt64, written: UInt64) {
        System.registryProperties("IOBlockStorageDriver", keys: ["Statistics"]).reduce(into: (read: UInt64(0), written: UInt64(0))) { sum, properties in
            let stats = properties["Statistics"] as? [String: Any]
            sum.read += (stats?["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            sum.written += (stats?["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
    }

    /// Free space as Finder reports it, including purgeable space.
    private static func readSpace() -> (free: Int64, total: Int64) {
        let values = try? URL(fileURLWithPath: "/").resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return (values?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(values?.volumeTotalCapacity ?? 0))
    }
}
