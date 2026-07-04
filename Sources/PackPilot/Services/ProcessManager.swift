import Foundation
import SwiftUI

/// Owns every launched script, its live log buffer, and the underlying runner.
/// All published state is mutated on the main actor; runner callbacks hop back
/// onto it.
@MainActor
final class ProcessManager: ObservableObject {
    static let shared = ProcessManager()

    @Published private(set) var tasks: [String: RunningTask] = [:]

    private var runners: [String: ProcessRunner] = [:]
    private var pendingRestart: Set<String> = []
    private var lineSeq = 0

    /// Log lines buffered since the last flush, keyed by task. A chatty `dev`
    /// server emits far faster than SwiftUI can redraw, so output is coalesced
    /// and applied to `tasks` on a fixed cadence instead of once per line.
    private var pendingLines: [String: [LogLine]] = [:]
    private var flushScheduled = false
    private let flushInterval = Duration.milliseconds(50)

    static func key(_ projectID: String, _ script: String) -> String {
        projectID + "::" + script
    }

    // MARK: - Queries

    func task(_ projectID: String, _ script: String) -> RunningTask? {
        tasks[Self.key(projectID, script)]
    }

    func runningCount(forProject id: String) -> Int {
        tasks.values.filter { $0.projectID == id && $0.state.isRunning }.count
    }

    var runningTasks: [RunningTask] {
        tasks.values
            .filter { $0.state.isRunning }
            .sorted { $0.startedAt < $1.startedAt }
    }

    // MARK: - Lifecycle control

    func start(_ project: NpmProject, script: String) {
        let key = Self.key(project.id, script)
        if let existing = tasks[key], existing.state.isRunning { return }

        var task = RunningTask(
            id: key, projectID: project.id, projectName: project.name,
            path: project.path, script: script, pm: project.effectivePM,
            state: .running, logs: [], startedAt: Date()
        )
        task.logs = []
        tasks[key] = task
        RunHistoryStore.shared.recordStart(
            projectID: project.id, projectName: project.name, path: project.path,
            script: script, pm: project.effectivePM
        )
        appendLine(key, "▸ \(project.effectivePM.commandPreview(script: script))   ·   \(project.displayPath)", .system)
        startRunner(key, path: project.path, pm: project.effectivePM, script: script)
    }

    /// Launch a script straight from recorded usage history (used by the Dashboard
    /// recommendations), reconstructing the run from denormalised fields so it works
    /// even when the originating project isn't the current selection.
    func start(stat: RunStat) {
        let key = stat.key
        if let existing = tasks[key], existing.state.isRunning { return }

        let task = RunningTask(
            id: key, projectID: stat.projectID, projectName: stat.projectName,
            path: stat.path, script: stat.script, pm: stat.pm,
            state: .running, logs: [], startedAt: Date()
        )
        tasks[key] = task
        RunHistoryStore.shared.recordStart(
            projectID: stat.projectID, projectName: stat.projectName, path: stat.path,
            script: stat.script, pm: stat.pm
        )
        appendLine(key, "▸ \(stat.pm.commandPreview(script: stat.script))", .system)
        startRunner(key, path: stat.path, pm: stat.pm, script: stat.script)
    }

    func restart(_ project: NpmProject, script: String) {
        let key = Self.key(project.id, script)
        if SettingsStore.shared.clearConsoleOnRestart { clearLogs(key) }
        if let runner = runners[key], let task = tasks[key], task.state.isRunning {
            RunHistoryStore.shared.recordStart(
                projectID: project.id, projectName: project.name, path: project.path,
                script: script, pm: project.effectivePM
            )
            pendingRestart.insert(key)
            appendLine(key, "↻ restarting…", .system)
            runner.terminate()
        } else {
            start(project, script: script)
        }
    }

    /// Restart an already-launched task using its recorded path/manager/script,
    /// without needing the originating project (used from the overview list).
    func restartByKey(_ key: String) {
        guard let task = tasks[key] else { return }
        if SettingsStore.shared.clearConsoleOnRestart { clearLogs(key) }
        RunHistoryStore.shared.recordStart(
            projectID: task.projectID, projectName: task.projectName, path: task.path,
            script: task.script, pm: task.pm
        )
        if let runner = runners[key], task.state.isRunning {
            pendingRestart.insert(key)
            appendLine(key, "↻ restarting…", .system)
            runner.terminate()
        } else {
            tasks[key]?.state = .running
            tasks[key]?.startedAt = Date()
            appendLine(key, "▸ \(task.pm.commandPreview(script: task.script))", .system)
            startRunner(key, path: task.path, pm: task.pm, script: task.script)
        }
    }

    func stop(_ projectID: String, script: String) {
        let key = Self.key(projectID, script)
        pendingRestart.remove(key)
        runners[key]?.terminate()
    }

    func clearLogs(_ key: String) {
        pendingLines[key]?.removeAll()
        tasks[key]?.logs.removeAll()
    }

    /// Remove a finished task's console entirely (no-op while running).
    func dismiss(_ key: String) {
        guard let task = tasks[key], !task.state.isRunning else { return }
        tasks[key] = nil
        runners[key] = nil
        pendingLines[key] = nil
    }

    /// All launched tasks for a project, oldest first (for the console switcher).
    func tasks(forProject id: String) -> [RunningTask] {
        tasks.values
            .filter { $0.projectID == id }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// Force-kill everything on app termination so no orphan dev-servers remain.
    func stopAllForQuit() {
        for runner in runners.values { runner.terminate(force: true) }
    }

    // MARK: - Internals

    private func startRunner(_ key: String, path: String, pm: PackageManagerKind, script: String) {
        let runner = ProcessRunner()
        runner.graceSeconds = SettingsStore.shared.stopGraceSeconds
        runner.onLine = { [weak self] text, kind in
            Task { @MainActor in self?.appendLine(key, text, kind) }
        }
        runner.onExit = { [weak self] code in
            Task { @MainActor in self?.handleExit(key, code) }
        }
        runners[key] = runner

        let command = "cd \(path.shellQuoted) && exec \(pm.commandPreview(script: script))"
        do {
            try runner.launch(shellCommand: command, environment: ShellEnvironment.shared.runEnvironment())
        } catch {
            appendLine(key, "Failed to launch: \(error.localizedDescription)", .system)
            tasks[key]?.state = .failed(error.localizedDescription)
            runners[key] = nil
        }
    }

    private func handleExit(_ key: String, _ code: Int32) {
        runners[key] = nil
        guard let task = tasks[key] else { return }

        // Fold the finished segment's wall-clock length into the usage history.
        RunHistoryStore.shared.recordEnd(key: key, duration: Date().timeIntervalSince(task.startedAt))

        if pendingRestart.remove(key) != nil {
            tasks[key]?.state = .running
            tasks[key]?.startedAt = Date()
            appendLine(key, "▸ \(task.pm.commandPreview(script: task.script))", .system)
            startRunner(key, path: task.path, pm: task.pm, script: task.script)
            return
        }

        appendLine(key, code == 0 ? "■ exited (code 0)" : "■ exited (code \(code))", .system)
        tasks[key]?.state = .exited(code)
    }

    /// Buffer a line and schedule a coalesced flush. Never mutates `tasks`
    /// (and so never triggers a redraw) on its own — that happens in `flush`.
    private func appendLine(_ key: String, _ text: String, _ kind: LogKind) {
        guard tasks[key] != nil else { return }
        lineSeq += 1
        pendingLines[key, default: []].append(LogLine(seq: lineSeq, raw: text, kind: kind))
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        Task { @MainActor in
            try? await Task.sleep(for: flushInterval)
            flush()
        }
    }

    /// Apply every buffered line in one mutation per task, so a burst of output
    /// costs at most one redraw per flush interval regardless of line count.
    private func flush() {
        flushScheduled = false
        guard !pendingLines.isEmpty else { return }
        let batches = pendingLines
        pendingLines.removeAll(keepingCapacity: true)
        for (key, newLines) in batches {
            guard var task = tasks[key] else { continue }
            task.logs.append(contentsOf: newLines)
            let maxLines = SettingsStore.shared.maxLogLines
            if task.logs.count > maxLines {
                task.logs.removeFirst(task.logs.count - maxLines)
            }
            tasks[key] = task
        }
    }
}
