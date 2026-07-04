import Foundation
import AppKit

/// One of the radial "glow" layers painted behind the app. Position and radius
/// are fixed in `AppBackground`; the tint and visibility are user-controlled.
struct GlowLayer: Codable, Equatable {
    var enabled: Bool
    var colorHex: UInt32
}

/// User-selectable theme. `system` follows macOS; the others pin the whole app
/// (windows *and* the menu-bar popover) to one appearance via `NSApp.appearance`.
enum AppearanceMode: String, Codable, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    /// `nil` lets AppKit follow the system setting.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

/// App-wide preferences. Mirrors `ProjectStore`'s storage approach (a JSON file
/// in Application Support); read directly by the process layer and observed by
/// settings-aware views.
@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    // Console
    @Published var consoleFontSize: Double = Defaults.consoleFontSize { didSet { persist() } }
    @Published var maxLogLines: Int = Defaults.maxLogLines { didSet { persist() } }
    @Published var autoscrollByDefault: Bool = Defaults.autoscrollByDefault { didSet { persist() } }
    @Published var clearConsoleOnRestart: Bool = Defaults.clearConsoleOnRestart { didSet { persist() } }

    // Processes
    @Published var stopGraceSeconds: Double = Defaults.stopGraceSeconds { didSet { persist() } }
    @Published var terminateProcessesOnQuit: Bool = Defaults.terminateProcessesOnQuit { didSet { persist() } }
    @Published var confirmQuitWithRunningTasks: Bool = Defaults.confirmQuitWithRunningTasks { didSet { persist() } }

    // Appearance
    @Published var appearance: AppearanceMode = Defaults.appearance { didSet { persist() } }
    @Published var backgroundOpacity: Double = Defaults.backgroundOpacity { didSet { persist() } }
    @Published var glows: [GlowLayer] = Defaults.glows { didSet { persist() } }

    // Menu bar & Dock
    @Published var showDockIcon: Bool = Defaults.showDockIcon { didSet { persist() } }
    @Published var showStatusBarIcon: Bool = Defaults.showStatusBarIcon { didSet { persist() } }
    @Published var runInBackground: Bool = Defaults.runInBackground { didSet { persist() } }

    private var isLoaded = false

    private let configURL: URL = AppSupport.directory().appendingPathComponent("settings.json")

    init() {
        load()
        isLoaded = true
    }

    func resetToDefaults() {
        consoleFontSize = Defaults.consoleFontSize
        maxLogLines = Defaults.maxLogLines
        autoscrollByDefault = Defaults.autoscrollByDefault
        clearConsoleOnRestart = Defaults.clearConsoleOnRestart
        stopGraceSeconds = Defaults.stopGraceSeconds
        terminateProcessesOnQuit = Defaults.terminateProcessesOnQuit
        confirmQuitWithRunningTasks = Defaults.confirmQuitWithRunningTasks
        appearance = Defaults.appearance
        backgroundOpacity = Defaults.backgroundOpacity
        glows = Defaults.glows
        showDockIcon = Defaults.showDockIcon
        showStatusBarIcon = Defaults.showStatusBarIcon
        runInBackground = Defaults.runInBackground
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONDecoder().decode(PersistedSettings.self, from: data)
        else { return }
        consoleFontSize = config.consoleFontSize
        maxLogLines = config.maxLogLines
        autoscrollByDefault = config.autoscrollByDefault
        clearConsoleOnRestart = config.clearConsoleOnRestart
        stopGraceSeconds = config.stopGraceSeconds
        terminateProcessesOnQuit = config.terminateProcessesOnQuit ?? Defaults.terminateProcessesOnQuit
        confirmQuitWithRunningTasks = config.confirmQuitWithRunningTasks
        appearance = config.appearance.flatMap(AppearanceMode.init(rawValue:)) ?? Defaults.appearance
        backgroundOpacity = config.backgroundOpacity ?? Defaults.backgroundOpacity
        if let saved = config.glows, saved.count == Defaults.glows.count { glows = saved }
        showDockIcon = config.showDockIcon ?? Defaults.showDockIcon
        showStatusBarIcon = config.showStatusBarIcon ?? Defaults.showStatusBarIcon
        runInBackground = config.runInBackground ?? Defaults.runInBackground
    }

    private func persist() {
        guard isLoaded else { return }   // don't rewrite the file while loading it
        let config = PersistedSettings(
            consoleFontSize: consoleFontSize,
            maxLogLines: maxLogLines,
            autoscrollByDefault: autoscrollByDefault,
            clearConsoleOnRestart: clearConsoleOnRestart,
            stopGraceSeconds: stopGraceSeconds,
            terminateProcessesOnQuit: terminateProcessesOnQuit,
            confirmQuitWithRunningTasks: confirmQuitWithRunningTasks,
            appearance: appearance.rawValue,
            backgroundOpacity: backgroundOpacity,
            glows: glows,
            showDockIcon: showDockIcon,
            showStatusBarIcon: showStatusBarIcon,
            runInBackground: runInBackground
        )
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    private enum Defaults {
        static let consoleFontSize: Double = 12
        static let maxLogLines = 2500
        static let autoscrollByDefault = true
        static let clearConsoleOnRestart = false
        static let stopGraceSeconds: Double = 4
        static let terminateProcessesOnQuit = true
        static let confirmQuitWithRunningTasks = false
        static let appearance: AppearanceMode = .system
        static let backgroundOpacity: Double = 0.34
        static let glows: [GlowLayer] = [
            GlowLayer(enabled: true, colorHex: 0x2E7E52),
            GlowLayer(enabled: true, colorHex: 0x1E5A3A),
            GlowLayer(enabled: true, colorHex: 0x2C6E62),
        ]
        static let showDockIcon = true
        static let showStatusBarIcon = true
        static let runInBackground = true
    }
}

private struct PersistedSettings: Codable {
    var consoleFontSize: Double
    var maxLogLines: Int
    var autoscrollByDefault: Bool
    var clearConsoleOnRestart: Bool
    var stopGraceSeconds: Double
    var terminateProcessesOnQuit: Bool? = nil   // added later; optional so older files decode
    var confirmQuitWithRunningTasks: Bool
    var appearance: String? = nil    // added later; optional so older files decode
    var backgroundOpacity: Double?   // added later; optional so older files still decode
    var glows: [GlowLayer]?          // added later; optional so older files still decode
    var showDockIcon: Bool? = nil    // added later; optional so older files decode
    var showStatusBarIcon: Bool? = nil   // added later; optional so older files decode
    var runInBackground: Bool? = nil // added later; optional so older files decode
}
