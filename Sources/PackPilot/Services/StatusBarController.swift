import AppKit
import SwiftUI
import Combine

/// `NSHostingView` that participates in the enclosing menu's vibrancy so the
/// SwiftUI content *fuses into* the native menu glass instead of compositing
/// opaquely on top of it. This is the key trick borrowed from CodexBar: without
/// `allowsVibrancy`, a custom menu-item view sits over the blur rather than
/// blending with it, and you lose the translucent "one surface" look.
@MainActor
private final class MenuItemHostingView<Content: View>: NSHostingView<Content> {
    override var allowsVibrancy: Bool { true }

    /// NSMenu tracking hands mouse events to the item's view; accepting the first
    /// mouse lets clicks register without a prior activating click.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    required init(rootView: Content) {
        super.init(rootView: rootView)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        // No forced appearance: the menu (and thus this view) follows the app's
        // Theme preference via NSApp.appearance, so the glass and content track
        // light/dark together — matching CodexBar's system-pinned popover.
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Lay out against the SwiftUI content's fitting height so the enclosing menu
    /// item reserves the right space for the current running-task count.
    func sizeToFit(width: CGFloat) {
        frame = NSRect(x: 0, y: 0, width: width, height: 1)
        layoutSubtreeIfNeeded()
        frame = NSRect(x: 0, y: 0, width: width, height: fittingSize.height)
    }
}

/// Owns the system menu-bar item and a native `NSMenu` whose single custom-view
/// item hosts the SwiftUI dropdown. Using a real menu (rather than a bespoke
/// panel) means the translucent glass, rounded corners, drop shadow, ESC/outside-
/// click dismissal, and screen-edge placement all come from macOS for free — the
/// same way CodexBar renders its status-bar popover. The hosted SwiftUI view
/// observes the shared stores, so it stays live while the menu is open.
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    private static let menuWidth: CGFloat = 320

    private var statusItem: NSStatusItem?
    private var menu: NSMenu?
    private var hostingView: MenuItemHostingView<AnyView>?
    private var cancellable: AnyCancellable?
    private var visibilityCancellable: AnyCancellable?
    private var runningCount = 0

    override init() {
        super.init()

        cancellable = ProcessManager.shared.$tasks
            .receive(on: RunLoop.main)
            .sink { [weak self] tasks in
                let running = tasks.values.filter { $0.state.isRunning }.count
                self?.runningCount = running
                self?.updateButton(running: running)
            }
        // Add or remove the menu-bar item to match the preference, live.
        visibilityCancellable = SettingsStore.shared.$showStatusBarIcon
            .receive(on: RunLoop.main)
            .sink { [weak self] visible in self?.setVisible(visible) }
    }

    /// Create the menu-bar item (and its menu) when shown; tear both down when
    /// hidden. Idempotent.
    private func setVisible(_ visible: Bool) {
        if visible {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            // Assigning `.menu` makes the button pop the menu natively on click.
            item.menu = makeMenu()
            statusItem = item
            updateButton(running: runningCount)
        } else {
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
            menu = nil
            hostingView = nil
        }
    }

    private func updateButton(running: Int) {
        guard let button = statusItem?.button else { return }
        // Monochrome `{…}` template glyph — matches the other menu-bar icons and
        // auto-tints for light/dark bars.
        button.image = Brand.menuBarIcon(height: 14)
        button.imagePosition = .imageOnly
        button.title = ""
    }

    // MARK: - Menu

    private func makeMenu() -> NSMenu {
        let root = AnyView(
            StatusBarMenu(
                openApp: { [weak self] in
                    self?.menu?.cancelTracking()
                    StatusBarController.openApp()
                },
                quit: { NSApp.terminate(nil) }
            )
            .environmentObject(ProcessManager.shared)
            .environmentObject(ProjectStore.shared)
            .environmentObject(ConsoleController.shared)
            .environmentObject(SettingsStore.shared)
        )

        let hosting = MenuItemHostingView(rootView: root)
        hosting.sizeToFit(width: Self.menuWidth)
        self.hostingView = hosting

        let item = NSMenuItem()
        item.view = hosting

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(item)
        self.menu = menu
        return menu
    }

    /// Re-measure the content just before display so the menu height matches the
    /// current running-task count (the SwiftUI view itself refreshes live via its
    /// observed stores).
    func menuNeedsUpdate(_ menu: NSMenu) {
        // Pin the glass shell to the app's resolved appearance (System/Light/Dark
        // from the Theme preference) so shell and content stay in step, the way
        // CodexBar pins its menu to `effectiveAppearance`.
        menu.appearance = NSApp.effectiveAppearance
        hostingView?.sizeToFit(width: Self.menuWidth)
    }

    // MARK: - App activation

    /// Bring the main window forward. Returns whether an existing window was found
    /// and restored (false means there's nothing to show — e.g. it was torn down).
    @discardableResult
    static func openApp() -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        var restored = false
        for window in NSApp.windows where window.canBecomeMain {
            window.makeKeyAndOrderFront(nil)
            restored = true
        }
        return restored
    }
}
