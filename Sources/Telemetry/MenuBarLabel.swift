import SwiftUI

/// The live view inside the menu bar item. Widths are fixed so the item never changes size.
struct MenuBarLabel: View {
    let monitor: Monitor

    var body: some View {
        let snapshot = monitor.snapshot
        HStack(spacing: 7) {
            MenuBarMetric(title: "CPU", value: snapshot.map { Format.percent($0.cpu.total) },
                          history: monitor.cpuHistory.values,
                          tint: Alert.level(snapshot?.cpu.total, warning: 0.85, critical: 0.95))
            MenuBarMetric(title: "GPU", value: snapshot?.gpu.map { Format.percent($0.utilization) },
                          history: monitor.gpuHistory.values,
                          tint: Alert.level(snapshot?.gpu?.utilization, warning: 0.85, critical: 0.95))
            MenuBarMetric(title: "MEM", value: snapshot.map { Format.percent($0.memory.fraction) },
                          history: monitor.memoryHistory.values,
                          tint: snapshot.map { Alert.pressure($0.memory.pressure) } ?? .primary)
            MenuBarText(title: "TEMP", value: Format.temperature(snapshot?.thermals.performanceCores),
                        tint: Alert.temperature(snapshot?.thermals.performanceCores))
        }
        .padding(.horizontal, 5)
        .frame(height: 22)
    }
}

private struct MenuBarMetric: View {
    var title: String
    var value: String?
    var history: [Double]
    var tint: Color

    var body: some View {
        HStack(spacing: 3) {
            Sparkline(values: Array(history.suffix(20)), color: tint, capacity: 20, lineWidth: 1)
                .frame(width: 20, height: 15)
            MenuBarText(title: title, value: value ?? "–", tint: tint)
        }
    }
}

private struct MenuBarText: View {
    var title: String
    var value: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: -1) {
            Text(title)
                .font(.system(size: 7, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                .foregroundStyle(tint)
        }
        .frame(width: 27, alignment: .leading)
    }
}

/// Colors that only appear when a value needs attention.
enum Alert {
    static func level(_ value: Double?, warning: Double, critical: Double) -> Color {
        guard let value else { return .primary }
        if value >= critical { return .red }
        if value >= warning { return .orange }
        return .primary
    }

    static func pressure(_ pressure: MemoryUsage.Pressure) -> Color {
        switch pressure {
        case .normal: .primary
        case .warning: .orange
        case .critical: .red
        }
    }

    static func temperature(_ celsius: Double?) -> Color {
        level(celsius, warning: 95, critical: 105)
    }
}
