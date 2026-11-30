import Darwin

/// Resource use of one app, summed over all of its processes (for example, every Dia helper).
struct AppUsage: Identifiable {
    var name: String
    /// Path of the .app bundle, if the processes belong to one.
    var bundlePath: String?
    var processCount: Int
    /// Percent of one core, so a busy app can exceed 100.
    var cpu: Double
    var memory: UInt64

    var id: String { name }
}

/// Samples the current user's processes. Processes of root and other users are not readable without privileges.
struct ProcessSampler {
    private struct Identity {
        var name: String
        var bundlePath: String?
    }

    private var previousTicks: [pid_t: UInt64] = [:]
    private var previousTime: ContinuousClock.Instant?
    private var identities: [pid_t: Identity] = [:]
    private let nanosecondsPerTick: Double = {
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        return Double(timebase.numer) / Double(timebase.denom)
    }()

    /// Usage grouped by app since the last call. Nil on the first call, which only records a baseline.
    mutating func sample() -> [AppUsage]? {
        let now = ContinuousClock.now
        let elapsed = previousTime.map { (now - $0) / .seconds(1) } ?? 0
        previousTime = now
        var ticks: [pid_t: UInt64] = [:]
        var apps: [String: AppUsage] = [:]

        for pid in Self.allPIDs() {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { continue }

            let cpuTicks = info.ri_user_time + info.ri_system_time
            ticks[pid] = cpuTicks
            let delta = previousTicks[pid].map { cpuTicks >= $0 ? cpuTicks - $0 : 0 } ?? 0
            let cpu = Double(delta) * nanosecondsPerTick / (elapsed * 1e9) * 100

            let identity = identities[pid] ?? Self.identity(of: pid)
            identities[pid] = identity
            apps[identity.name, default: AppUsage(name: identity.name, bundlePath: identity.bundlePath,
                                                  processCount: 0, cpu: 0, memory: 0)]
                .add(cpu: cpu, memory: info.ri_phys_footprint)
        }

        defer {
            previousTicks = ticks
            identities = identities.filter { ticks[$0.key] != nil }
        }
        guard !previousTicks.isEmpty, elapsed > 0 else { return nil }
        return Array(apps.values)
    }

    /// The outermost .app bundle in a path: "/Applications/Dia.app/.../Helper.app/..." gives "Dia".
    static func appBundle(inPath path: String) -> (name: String, path: String)? {
        guard let range = path.range(of: ".app/") else { return nil }
        let bundlePath = String(path[..<range.lowerBound]) + ".app"
        let name = bundlePath.split(separator: "/").last.map { String($0.dropLast(4)) } ?? bundlePath
        return (name, bundlePath)
    }

    private static func identity(of pid: pid_t) -> Identity {
        var pathBuffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        if proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count)) > 0 {
            let path = System.string(fromCString: pathBuffer)
            if let bundle = appBundle(inPath: path) {
                return Identity(name: bundle.name, bundlePath: bundle.path)
            }
        }
        if let command = commandName(of: pid) {
            return Identity(name: command, bundlePath: nil)
        }
        var nameBuffer = [CChar](repeating: 0, count: 2 * Int(MAXCOMLEN) + 1)
        proc_name(pid, &nameBuffer, UInt32(nameBuffer.count))
        let name = System.string(fromCString: nameBuffer)
        return Identity(name: name.isEmpty ? "pid \(pid)" : name, bundlePath: nil)
    }

    /// The last component of argv[0]. Tools like `claude` run from a binary named after its version,
    /// so argv[0] is the name people recognize.
    private static func commandName(of pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        // Layout: argc (Int32), the executable path, NUL padding, then argv[0].
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        let start = index
        while index < size, buffer[index] != 0 { index += 1 }
        guard index > start else { return nil }
        let argv0 = String(decoding: buffer[start..<index], as: UTF8.self)
        return argv0.split(separator: "/").last.map(String.init)
    }

    private static func allPIDs() -> [pid_t] {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(estimate) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        return pids.prefix(Int(max(count, 0))).filter { $0 > 0 }
    }
}

private extension AppUsage {
    mutating func add(cpu: Double, memory: UInt64) {
        processCount += 1
        self.cpu += cpu
        self.memory += memory
    }
}
