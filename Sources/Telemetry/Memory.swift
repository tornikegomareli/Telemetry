import Darwin

struct MemoryUsage {
    enum Pressure { case normal, warning, critical }

    var total: UInt64
    var app: UInt64
    var wired: UInt64
    var compressed: UInt64
    var cached: UInt64
    var swapUsed: UInt64
    var pressure: Pressure

    /// Same formula as Activity Monitor's "Memory Used".
    var used: UInt64 { app + wired + compressed }
    var fraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
}

enum MemorySampler {
    static func sample() -> MemoryUsage? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(System.host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(System.host, &pageSize) == KERN_SUCCESS else { return nil }

        func bytes(_ pages: some BinaryInteger) -> UInt64 { UInt64(pages) * UInt64(pageSize) }
        let purgeable = bytes(stats.purgeable_count)
        let level = System.sysctl("kern.memorystatus_vm_pressure_level", default: Int32(1)) ?? 1
        let swap = System.sysctl("vm.swapusage", default: xsw_usage())

        return MemoryUsage(
            total: System.physicalMemory,
            app: bytes(stats.internal_page_count) - min(purgeable, bytes(stats.internal_page_count)),
            wired: bytes(stats.wire_count),
            compressed: bytes(stats.compressor_page_count),
            cached: bytes(stats.external_page_count) + purgeable,
            swapUsed: swap?.xsu_used ?? 0,
            pressure: level >= 4 ? .critical : level >= 2 ? .warning : .normal
        )
    }
}
