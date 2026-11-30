import Darwin
import IOKit

/// Small wrappers around sysctl and the IORegistry.
enum System {
    static let host = mach_host_self()

    static func sysctl<T: BitwiseCopyable>(_ name: String, default value: T) -> T? {
        var value = value
        var size = MemoryLayout<T>.size
        let status = withUnsafeMutableBytes(of: &value) { sysctlbyname(name, $0.baseAddress, &size, nil, 0) }
        return status == 0 ? value : nil
    }

    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return string(fromCString: buffer)
    }

    static func string(fromCString buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The requested properties of every IORegistry entry of `className`.
    /// Reading only these keys is much cheaper than copying all properties of an entry.
    static func registryProperties(_ className: String, keys: [String]) -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var result: [[String: Any]] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            var properties: [String: Any] = [:]
            for key in keys {
                properties[key] = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue()
            }
            result.append(properties)
            IOObjectRelease(entry)
        }
        return result
    }

    static let chipName = sysctlString("machdep.cpu.brand_string") ?? "Mac"
    static let physicalMemory = sysctl("hw.memsize", default: UInt64(0)) ?? 0
    static let efficiencyCoreCount = Int(sysctl("hw.perflevel1.logicalcpu", default: Int32(0)) ?? 0)

    static var uptime: Double {
        guard let boot = sysctl("kern.boottime", default: timeval()) else { return 0 }
        var now = timeval()
        gettimeofday(&now, nil)
        return Double(now.tv_sec - boot.tv_sec)
    }
}
