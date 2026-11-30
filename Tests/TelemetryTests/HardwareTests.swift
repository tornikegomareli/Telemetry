import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Telemetry

/// Reads the real sensors of the Mac that runs the tests.
@Suite(.serialized)
struct HardwareTests {
    @Test func `a full sample reads every subsystem`() async throws {
        let monitor = Monitor()
        monitor.isPanelOpen = true
        monitor.tick()
        try await Task.sleep(for: .seconds(1))
        let start = ContinuousClock.now
        monitor.tick()
        let duration = ContinuousClock.now - start
        print("tick took", duration)

        let snapshot = try #require(monitor.snapshot)
        #expect(snapshot.cpu.cores.count == ProcessInfo.processInfo.activeProcessorCount)
        #expect((0...1).contains(snapshot.cpu.total))
        #expect(snapshot.memory.total == ProcessInfo.processInfo.physicalMemory)
        #expect(snapshot.memory.used > 0 && snapshot.memory.used <= snapshot.memory.total)
        #expect(snapshot.gpu != nil)
        #expect(snapshot.disk.total > 0 && snapshot.disk.free > 0)
        #expect(monitor.apps.contains { $0.processCount > 0 && $0.memory > 0 })
        #expect(snapshot.thermals.performanceCores.map { (20...120).contains($0) } == true)
        #expect(snapshot.thermals.systemPower.map { $0 > 0 } == true)
        #expect(duration < .milliseconds(100))
        print("CPU", snapshot.cpu.total, "GPU", snapshot.gpu as Any)
        print("Temps P/E/GPU/SSD/Batt", snapshot.thermals.performanceCores as Any, snapshot.thermals.efficiencyCores as Any,
              snapshot.thermals.gpu as Any, snapshot.thermals.ssd as Any, snapshot.thermals.battery as Any)
        print("Fans", snapshot.thermals.fans, "Power", snapshot.thermals.systemPower as Any, "Battery", snapshot.battery as Any)
        print("Memory used", snapshot.memory.used, "pressure", snapshot.memory.pressure, "Disk", snapshot.disk)
        print("Top apps", monitor.apps.sorted { $0.memory > $1.memory }.prefix(5).map { "\($0.name)×\($0.processCount) \($0.memory >> 20)MB \(Int($0.cpu))%" })
    }

    /// Renders the menu bar label and the panel to PNG files when SNAPSHOT_DIR is set.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SNAPSHOT_DIR"] != nil))
    func `render the label and the panel`() async throws {
        let directory = URL(fileURLWithPath: try #require(ProcessInfo.processInfo.environment["SNAPSHOT_DIR"]))
        let monitor = Monitor()
        monitor.isPanelOpen = true
        for _ in 0..<6 {
            monitor.tick()
            try await Task.sleep(for: .milliseconds(500))
        }
        for scheme in [ColorScheme.dark, .light] {
            try save(MenuBarLabel(monitor: monitor).padding(4), scheme: scheme, to: directory.appending(path: "label-\(scheme).png"))
            try save(PanelView(monitor: monitor, checkForUpdates: {}), scheme: scheme, to: directory.appending(path: "panel-\(scheme).png"))
        }
    }

    private func save(_ view: some View, scheme: ColorScheme, to url: URL) throws {
        let background = scheme == .dark ? Color(white: 0.16) : Color(white: 0.93)
        let renderer = ImageRenderer(content: view.background(background).environment(\.colorScheme, scheme))
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let data = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
}
