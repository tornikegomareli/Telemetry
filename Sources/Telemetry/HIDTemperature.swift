import CSystem
import Foundation

/// Averages the IOHID temperature sensors whose product name starts with a prefix.
/// Used for sensors the SMC does not name clearly, such as the SSD ("NAND CH0 temp").
final class HIDTemperature {
    private let services: [AnyObject]
    private static let temperatureEvent: Int64 = 15

    init?(productPrefix: String) {
        guard let client = IOHIDEventSystemClientCreate(kCFAllocatorDefault) else { return nil }
        // Usage page 0xff00, usage 5: Apple vendor temperature sensors.
        let matching = ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary
        IOHIDEventSystemClientSetMatching(client, matching)
        // The client is never released: it lives as long as the app.
        let all = IOHIDEventSystemClientCopyServices(client) as? [AnyObject] ?? []
        services = all.filter { object in
            let name = IOHIDServiceClientCopyProperty(Self.pointer(object), "Product" as CFString) as? String
            return name?.hasPrefix(productPrefix) == true
        }
        if services.isEmpty { return nil }
    }

    func read() -> Double? {
        let values = services.compactMap { object -> Double? in
            guard let event = IOHIDServiceClientCopyEvent(Self.pointer(object), Self.temperatureEvent, 0, 0) else { return nil }
            defer { Unmanaged<AnyObject>.fromOpaque(UnsafeRawPointer(event)).release() }
            return IOHIDEventGetFloatValue(event, Int32(Self.temperatureEvent << 16))
        }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private static func pointer(_ object: AnyObject) -> OpaquePointer {
        OpaquePointer(Unmanaged.passUnretained(object).toOpaque())
    }
}
