import AppKit
import ServiceManagement
import SwiftUI

@main
enum TelemetryApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let monitor = Monitor()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let updater = Updater()

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = statusItem.button else { return }
        let label = ClickThroughHostingView(rootView: MenuBarLabel(monitor: monitor))
        let size = label.fittingSize
        // The label has a fixed size, so skip recomputing size constraints on every update.
        label.sizingOptions = []
        label.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(label)
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalToConstant: size.width),
            label.heightAnchor.constraint(equalToConstant: size.height),
            label.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: button.centerYAnchor),
        ])
        statusItem.length = size.width
        button.target = self
        button.action = #selector(togglePanel)

        popover.behavior = .transient
        popover.delegate = self
        monitor.start()
        updater.start()
        openAtLoginOnFirstLaunch()
    }

    /// Turns on Open at login once, the first time the app runs from /Applications.
    /// After that the checkbox in the panel owns the setting.
    private func openAtLoginOnFirstLaunch() {
        let key = "didRegisterLoginItem"
        guard !UserDefaults.standard.bool(forKey: key),
              Bundle.main.bundleURL.path.hasPrefix("/Applications/"),
              (try? SMAppService.mainApp.register()) != nil
        else { return }
        UserDefaults.standard.set(true, forKey: key)
    }

    @objc private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let button = statusItem.button else { return }
        let panel = PanelView(monitor: monitor) { [weak self] in
            self?.popover.performClose(nil)
            self?.updater.checkForUpdates()
        }
        let controller = NSHostingController(rootView: panel)
        controller.sizingOptions = .preferredContentSize
        popover.contentViewController = controller
        monitor.isPanelOpen = true
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate()
    }

    func popoverDidClose(_ notification: Notification) {
        // Drop the panel so it does not keep rendering while hidden.
        popover.contentViewController = nil
        monitor.isPanelOpen = false
    }
}

/// Lets clicks reach the status bar button under the SwiftUI label.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
