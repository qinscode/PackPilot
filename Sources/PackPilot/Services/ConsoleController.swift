import SwiftUI

/// App-wide state for the single global console: which launched task is shown
/// and whether the panel is expanded. Persists across sidebar navigation so the
/// console can switch between running processes from any project.
@MainActor
final class ConsoleController: ObservableObject {
    static let shared = ConsoleController()

    @Published var activeTaskID: String?
    @Published var isExpanded = false

    /// Show a task's output (called when a script is launched or a tab is picked).
    func focus(_ id: String) {
        activeTaskID = id
    }
}
