import SwiftUI
import AppKit
import Combine

@main
struct PackPilotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = ProjectStore.shared
    @StateObject private var processes = ProcessManager.shared
    @StateObject private var settings = SettingsStore.shared
    @StateObject private var console = ConsoleController.shared
    @StateObject private var history = RunHistoryStore.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(processes)
                .environmentObject(settings)
                .environmentObject(console)
                .environmentObject(history)
                .preferredColorScheme(settings.appearance.colorScheme)
                .ignoresSafeArea()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusBar: StatusBarController?
    private var dockCancellable: AnyCancellable?
    private var appearanceCancellable: AnyCancellable?
    private var closeGuard: MainWindowCloseGuard?

    /// Install the close interceptor on the main window once it exists. Called from
    /// `WindowConfigurator`; keeps PackPilot alive in the background when "Run in background"
    /// is on by hiding the window instead of letting the close tear it down.
    @MainActor
    func installCloseGuard(on window: NSWindow) {
        guard closeGuard == nil else { return }
        let guardDelegate = MainWindowCloseGuard()
        guardDelegate.forwarding = window.delegate
        window.delegate = guardDelegate
        closeGuard = guardDelegate
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Show the brand icon in the Dock even under `swift run` (no bundle icon).
            NSApp.applicationIconImage = Brand.logo
            AppDelegate.applyDockVisibility(SettingsStore.shared.showDockIcon)
            statusBar = StatusBarController()
            // Drive the whole app's light/dark appearance from the preference.
            // Emits the current value on subscribe, so this also applies at launch.
            appearanceCancellable = SettingsStore.shared.$appearance
                .receive(on: RunLoop.main)
                .sink { mode in
                    MainActor.assumeIsolated { NSApp.appearance = mode.nsAppearance }
                }
            // Hiding the Dock icon switches PackPilot to an accessory app; reflect the
            // preference live so toggling it in Settings takes effect immediately.
            dockCancellable = SettingsStore.shared.$showDockIcon
                .receive(on: RunLoop.main)
                .sink { visible in
                    MainActor.assumeIsolated { AppDelegate.applyDockVisibility(visible) }
                }
        }
    }

    /// `.regular` shows the Dock icon; `.accessory` hides it (menu-bar-only). When
    /// re-showing, re-activate so the window returns to the front.
    @MainActor
    private static func applyDockVisibility(_ visible: Bool) {
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
        guard visible else { return }
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // With "Run in background" on, the close guard only hides the window, so this
        // rarely fires — but if a close ever slips through, keep PackPilot alive anyway.
        MainActor.assumeIsolated { !SettingsStore.shared.runInBackground }
    }

    /// Clicking the Dock icon (or otherwise reopening) while the window is hidden
    /// brings the existing window back instead of letting AppKit spawn a duplicate.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        let restored = MainActor.assumeIsolated { StatusBarController.openApp() }
        return !restored
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let running = ProcessManager.shared.runningTasks.count
            // Only worth confirming if quitting will actually stop the scripts.
            guard SettingsStore.shared.terminateProcessesOnQuit,
                  SettingsStore.shared.confirmQuitWithRunningTasks,
                  running > 0 else {
                return .terminateNow
            }
            let alert = NSAlert()
            alert.messageText = "Quit PackPilot?"
            alert.informativeText = running == 1
                ? "1 script is still running and will be stopped."
                : "\(running) scripts are still running and will be stopped."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Quit")
            alert.addButton(withTitle: "Cancel")
            return alert.runModal() == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Kill every launched dev-server unless the user opts to leave them running.
            if SettingsStore.shared.terminateProcessesOnQuit {
                ProcessManager.shared.stopAllForQuit()
            }
        }
    }
}

/// Intercepts the main window's close. When "Run in background" is on, the window
/// is hidden (`orderOut`) rather than torn down, so PackPilot keeps running and the
/// window can be brought straight back. Every other delegate callback is forwarded
/// untouched to SwiftUI's own window delegate.
@MainActor
final class MainWindowCloseGuard: NSObject, NSWindowDelegate {
    weak var forwarding: NSWindowDelegate?

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard SettingsStore.shared.runInBackground else { return true }
        sender.orderOut(nil)
        return false
    }

    override func responds(to aSelector: Selector!) -> Bool {
        super.responds(to: aSelector) || (forwarding?.responds(to: aSelector) ?? false)
    }

    override func forwardingTarget(for aSelector: Selector!) -> Any? {
        super.responds(to: aSelector) ? nil : forwarding
    }
}
