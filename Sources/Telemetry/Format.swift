import Foundation

enum Format {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// Memory sizes use binary units, like Activity Monitor.
    static func memory(_ bytes: UInt64) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .memory, spellsOutZero: false))
    }

    /// Storage sizes use decimal units, like Finder.
    static func storage(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file, spellsOutZero: false))
    }

    static func rate(_ bytesPerSecond: Double) -> String {
        storage(Int64(bytesPerSecond)) + "/s"
    }

    static func temperature(_ celsius: Double?) -> String {
        celsius.map { "\(Int($0.rounded()))°" } ?? "–"
    }

    static func watts(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + " W"
    }

    /// "3d 4h", "4h 12m", or "12m".
    static func duration(minutes: Int) -> String {
        let days = minutes / 1440, hours = minutes % 1440 / 60, rest = minutes % 60
        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(rest)m" }
        return "\(rest)m"
    }
}
