import AppKit
import Sparkle

/// Sparkle updates. The feed is `appcast.xml` on GitHub, and every update is checked
/// against the EdDSA public key in Info.plist before it is installed.
final class Updater {
    private let userDriverDelegate = UserDriverDelegate()
    private var controller: SPUStandardUpdaterController?

    func start() {
        guard controller == nil else { return }
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: userDriverDelegate)
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}

/// Telemetry is `LSUIElement`, so Sparkle's window can open behind other apps.
/// A check the user asked for switches to the regular policy while the window is up.
private final class UserDriverDelegate: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard state.userInitiated else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func standardUserDriverWillFinishUpdateSession() {
        NSApp.setActivationPolicy(.accessory)
    }
}
