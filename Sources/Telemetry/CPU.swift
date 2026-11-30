import Darwin

struct CPUUsage {
    /// Shares of all cores together, 0...1.
    var user: Double
    var system: Double
    /// Usage of each logical core, 0...1. Efficiency cores come first.
    var cores: [Double]
    var loadAverage: [Double]

    var total: Double { user + system }
}

struct CPUSampler {
    struct Ticks: Equatable {
        var user: UInt32
        var system: UInt32
        var idle: UInt32
        var nice: UInt32
    }

    private var previous: [Ticks] = []

    /// Usage since the last call. Nil on the first call, which only records a baseline.
    mutating func sample() -> CPUUsage? {
        let current = Self.readTicks()
        defer { previous = current }
        guard !previous.isEmpty, previous.count == current.count else { return nil }
        var loads = [0.0, 0.0, 0.0]
        getloadavg(&loads, 3)
        return Self.usage(from: previous, to: current, loadAverage: loads)
    }

    /// Kernel tick counters wrap at 2^32, so deltas use wrapping subtraction.
    static func usage(from old: [Ticks], to new: [Ticks], loadAverage: [Double] = []) -> CPUUsage {
        var user = 0.0, system = 0.0, total = 0.0
        let cores = zip(old, new).map { old, new in
            let busyUser = Double((new.user &- old.user) &+ (new.nice &- old.nice))
            let busySystem = Double(new.system &- old.system)
            let all = busyUser + busySystem + Double(new.idle &- old.idle)
            user += busyUser
            system += busySystem
            total += all
            return all > 0 ? (busyUser + busySystem) / all : 0
        }
        guard total > 0 else { return CPUUsage(user: 0, system: 0, cores: cores, loadAverage: loadAverage) }
        return CPUUsage(user: user / total, system: system / total, cores: cores, loadAverage: loadAverage)
    }

    private static func readTicks() -> [Ticks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(System.host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount) == KERN_SUCCESS,
              let info else { return [] }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride))
        }
        return (0..<Int(cpuCount)).map { index in
            let base = index * Int(CPU_STATE_MAX)
            func tick(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
            return Ticks(user: tick(CPU_STATE_USER), system: tick(CPU_STATE_SYSTEM),
                         idle: tick(CPU_STATE_IDLE), nice: tick(CPU_STATE_NICE))
        }
    }
}
