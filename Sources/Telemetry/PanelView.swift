import ServiceManagement
import SwiftUI

/// The dropdown panel with every metric.
struct PanelView: View {
    let monitor: Monitor
    let checkForUpdates: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let snapshot = monitor.snapshot {
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 10) {
                        CPUCard(cpu: snapshot.cpu, monitor: monitor)
                        GPUCard(gpu: snapshot.gpu, temperature: snapshot.thermals.gpu, monitor: monitor)
                        MemoryCard(memory: snapshot.memory)
                        TopAppsCard(apps: monitor.apps)
                    }
                    VStack(spacing: 10) {
                        SensorsCard(thermals: snapshot.thermals)
                        PowerCard(thermals: snapshot.thermals, battery: snapshot.battery, monitor: monitor)
                        NetworkCard(network: snapshot.network, monitor: monitor)
                        DiskCard(disk: snapshot.disk)
                    }
                }
            } else {
                Text("Collecting the first sample…")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }
            footer
        }
        .padding(12)
        .frame(width: 620)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(System.chipName).font(.system(size: 13, weight: .semibold))
            Text("\(monitor.snapshot?.cpu.cores.count ?? 0) cores · \(Format.memory(System.physicalMemory)) · up \(Format.duration(minutes: Int(System.uptime / 60)))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var footer: some View {
        HStack {
            LoginItemToggle()
            Spacer()
            Button("Check for Updates…", action: checkForUpdates)
            Button("Quit Telemetry") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .controlSize(.small)
    }
}

// MARK: - Cards

private struct CPUCard: View {
    let cpu: CPUUsage
    let monitor: Monitor

    var body: some View {
        Card(title: "CPU", value: Format.percent(cpu.total)) {
            ZStack {
                Sparkline(values: monitor.cpuHistory.values, color: .blue)
                Sparkline(values: monitor.systemCPUHistory.values, color: .red)
            }
            .frame(height: 44)
            CoreBars(cores: cpu.cores, efficiencyCount: System.efficiencyCoreCount)
            HStack(spacing: 12) {
                LegendItem(color: .blue, label: "User", value: Format.percent(cpu.user))
                LegendItem(color: .red, label: "System", value: Format.percent(cpu.system))
            }
            StatRow(label: "Load average (1, 5, 15 min)",
                    value: cpu.loadAverage.map { $0.formatted(.number.precision(.fractionLength(1))) }.joined(separator: "  "))
        }
    }
}

private struct CoreBars: View {
    let cores: [Double]
    let efficiencyCount: Int

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            group("Efficiency", Array(cores.prefix(efficiencyCount)))
                .frame(width: CGFloat(efficiencyCount) * 11)
            group("Performance", Array(cores.dropFirst(efficiencyCount)))
        }
    }

    private func group(_ label: String, _ values: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(values.indices, id: \.self) { index in
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Rectangle()
                                .fill(Alert.level(values[index], warning: 0.85, critical: 0.95) == .primary
                                      ? Color.blue : Color.orange)
                                .frame(height: proxy.size.height * CGFloat(values[index]))
                        }
                        .background(.quaternary)
                        .clipShape(.rect(cornerRadius: 2))
                    }
                }
            }
            .frame(height: 22)
            Text(label).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }
}

private struct GPUCard: View {
    let gpu: GPUUsage?
    let temperature: Double?
    let monitor: Monitor

    var body: some View {
        Card(title: "GPU", value: gpu.map { Format.percent($0.utilization) } ?? "–") {
            Sparkline(values: monitor.gpuHistory.values, color: .purple)
                .frame(height: 36)
            StatRow(label: "Memory in use", value: gpu.map { Format.memory($0.memoryInUse) } ?? "–")
        }
    }
}

private struct MemoryCard: View {
    let memory: MemoryUsage

    var body: some View {
        Card(title: "Memory", value: "\(Format.memory(memory.used)) of \(Format.memory(memory.total))",
             valueColor: Alert.pressure(memory.pressure)) {
            let total = Double(max(memory.total, 1))
            SegmentBar(segments: [
                .init(fraction: Double(memory.app) / total, color: .teal, id: 0),
                .init(fraction: Double(memory.wired) / total, color: .orange, id: 1),
                .init(fraction: Double(memory.compressed) / total, color: .pink, id: 2),
                .init(fraction: Double(memory.cached) / total, color: .gray.opacity(0.45), id: 3),
            ])
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                GridRow {
                    LegendItem(color: .teal, label: "App", value: Format.memory(memory.app))
                    LegendItem(color: .orange, label: "Wired", value: Format.memory(memory.wired))
                }
                GridRow {
                    LegendItem(color: .pink, label: "Compressed", value: Format.memory(memory.compressed))
                    LegendItem(color: .gray.opacity(0.45), label: "Cached", value: Format.memory(memory.cached))
                }
            }
            StatRow(label: "Pressure", value: pressureLabel, valueColor: Alert.pressure(memory.pressure))
            StatRow(label: "Swap used", value: Format.memory(memory.swapUsed))
        }
    }

    private var pressureLabel: String {
        switch memory.pressure {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }
}

private struct TopAppsCard: View {
    enum Sort: String, CaseIterable { case cpu = "CPU", memory = "Memory" }

    let apps: [AppUsage]
    @State private var sort = Sort.cpu

    var body: some View {
        Card(title: "Top apps") {
            Picker("Sort", selection: $sort) {
                ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            VStack(spacing: 4) {
                if apps.isEmpty {
                    Text("Measuring…").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                ForEach(top) { app in
                    HStack(spacing: 6) {
                        AppIcon(bundlePath: app.bundlePath)
                        Text(app.name).lineLimit(1).truncationMode(.middle)
                        if app.processCount > 1 {
                            Text("×\(app.processCount)").foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Text(sort == .cpu ? "\(Int(app.cpu.rounded()))%" : Format.memory(app.memory))
                            .monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .frame(height: 18)
                }
            }
            .frame(height: 5 * 18 + 4 * 4, alignment: .top)
        }
    }

    private var top: [AppUsage] {
        let sorted = switch sort {
        case .cpu: apps.sorted { $0.cpu > $1.cpu }
        case .memory: apps.sorted { $0.memory > $1.memory }
        }
        return Array(sorted.prefix(5))
    }
}

private struct AppIcon: View {
    let bundlePath: String?
    private static var cache: [String: NSImage] = [:]

    var body: some View {
        Group {
            if let bundlePath {
                Image(nsImage: Self.icon(for: bundlePath))
                    .resizable()
            } else {
                Image(systemName: "terminal")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 16, height: 16)
    }

    private static func icon(for path: String) -> NSImage {
        if let cached = cache[path] { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache[path] = icon
        return icon
    }
}

private struct SensorsCard: View {
    let thermals: Thermals

    var body: some View {
        Card(title: "Temperatures & fans") {
            VStack(spacing: 5) {
                TemperatureRow(label: "CPU performance cores", celsius: thermals.performanceCores)
                TemperatureRow(label: "CPU efficiency cores", celsius: thermals.efficiencyCores)
                TemperatureRow(label: "GPU", celsius: thermals.gpu)
                TemperatureRow(label: "SSD", celsius: thermals.ssd)
                TemperatureRow(label: "Battery", celsius: thermals.battery)
            }
            if !thermals.fans.isEmpty {
                Divider()
                VStack(spacing: 5) {
                    ForEach(thermals.fans.indices, id: \.self) { index in
                        FanRow(number: index + 1, fan: thermals.fans[index])
                    }
                }
            }
        }
    }
}

private struct TemperatureRow: View {
    let label: String
    let celsius: Double?

    var body: some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Meter(fraction: (celsius ?? 0) / 110, color: color)
                .frame(width: 70)
            Text(celsius.map { "\(Int($0.rounded())) °C" } ?? "–")
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
        .font(.system(size: 11))
    }

    private var color: Color {
        guard let celsius else { return .gray }
        if celsius >= 95 { return .red }
        if celsius >= 80 { return .orange }
        if celsius >= 60 { return .yellow }
        return .green
    }
}

private struct FanRow: View {
    let number: Int
    let fan: Fan

    var body: some View {
        HStack(spacing: 8) {
            Text("Fan \(number)").foregroundStyle(.secondary)
            Spacer()
            Meter(fraction: fraction, color: .cyan)
                .frame(width: 70)
            Text(fan.rpm < 1 ? "Off" : "\(Int(fan.rpm.rounded())) rpm")
                .monospacedDigit()
                .frame(width: 62, alignment: .trailing)
        }
        .font(.system(size: 11))
    }

    /// Position between the fan's minimum and maximum speed.
    private var fraction: Double {
        guard fan.maxRPM > fan.minRPM, fan.rpm > 0 else { return 0 }
        return (fan.rpm - fan.minRPM) / (fan.maxRPM - fan.minRPM)
    }
}

private struct PowerCard: View {
    let thermals: Thermals
    let battery: Battery?
    let monitor: Monitor

    var body: some View {
        Card(title: "Power", value: thermals.systemPower.map(Format.watts) ?? "–") {
            Sparkline(values: normalized(monitor.powerHistory.values, floor: 20), color: .orange)
                .frame(height: 32)
            if let battery {
                StatRow(label: "Battery", value: batteryText(battery))
            }
        }
    }

    private func batteryText(_ battery: Battery) -> String {
        var parts = ["\(battery.percent)%"]
        if battery.isCharging {
            parts.append("charging " + Format.watts(battery.watts))
        } else if battery.isPluggedIn {
            parts.append("on power adapter")
        } else {
            parts.append("draining " + Format.watts(-battery.watts))
        }
        if let minutes = battery.minutesRemaining, battery.isCharging || !battery.isPluggedIn {
            parts.append(Format.duration(minutes: minutes) + (battery.isCharging ? " to full" : " left"))
        }
        return parts.joined(separator: " · ")
    }
}

private struct NetworkCard: View {
    let network: NetworkRate
    let monitor: Monitor

    var body: some View {
        Card(title: "Network") {
            // Download grows up from the middle line, upload grows down. Both share one scale.
            let scale = max(monitor.downloadHistory.values.max() ?? 0, monitor.uploadHistory.values.max() ?? 0, 100_000)
            VStack(spacing: 1) {
                Sparkline(values: monitor.downloadHistory.values.map { $0 / scale }, color: .cyan)
                Sparkline(values: monitor.uploadHistory.values.map { $0 / scale }, color: .orange)
                    .scaleEffect(y: -1)
            }
            .frame(height: 40)
            HStack(spacing: 12) {
                LegendItem(color: .cyan, label: "Download", value: Format.rate(network.download))
                LegendItem(color: .orange, label: "Upload", value: Format.rate(network.upload))
            }
        }
    }
}

private struct DiskCard: View {
    let disk: DiskStatus

    var body: some View {
        Card(title: "Disk", value: "\(Format.storage(disk.free)) free") {
            Meter(fraction: disk.total > 0 ? 1 - Double(disk.free) / Double(disk.total) : 0, color: .indigo)
            HStack(spacing: 12) {
                LegendItem(color: .clear, label: "Read", value: Format.rate(disk.readRate))
                LegendItem(color: .clear, label: "Write", value: Format.rate(disk.writeRate))
                Spacer()
                Text("of \(Format.storage(disk.total))")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Building blocks

private struct Card<Content: View>: View {
    var title: String
    var value = ""
    var valueColor = Color.primary
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(valueColor)
            }
            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
    }
}

private struct LegendItem: View {
    let color: Color
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 4) {
            if color != .clear {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .font(.system(size: 10.5))
    }
}

private struct StatRow: View {
    let label: String
    let value: String
    var valueColor = Color.primary

    var body: some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(valueColor)
        }
        .font(.system(size: 11))
    }
}

private struct LoginItemToggle: View {
    @State private var isOn = SMAppService.mainApp.status == .enabled

    var body: some View {
        Toggle("Open at login", isOn: $isOn)
            .toggleStyle(.checkbox)
            .onChange(of: isOn) { _, enable in
                do {
                    if enable { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch {
                    isOn = SMAppService.mainApp.status == .enabled
                }
            }
    }
}
