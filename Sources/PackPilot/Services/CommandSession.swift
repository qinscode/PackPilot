import Foundation
import SwiftUI

/// A standalone streaming run of a one-off command (e.g. a dependency update),
/// kept separate from ProcessManager so it never counts as a "running script".
@MainActor
final class CommandSession: ObservableObject {
    @Published private(set) var lines: [LogLine] = []
    @Published private(set) var state: RunState = .running

    let title: String
    let subtitle: String

    private var runner: ProcessRunner?
    private var seq = 0

    init(title: String, subtitle: String) {
        self.title = title
        self.subtitle = subtitle
    }

    var isRunning: Bool { state.isRunning }

    func start(path: String, command: String) {
        append("▸ \(command)", .system)
        let runner = ProcessRunner()
        runner.onLine = { [weak self] text, kind in
            Task { @MainActor in self?.append(text, kind) }
        }
        runner.onExit = { [weak self] code in
            Task { @MainActor in self?.finish(code) }
        }
        self.runner = runner

        let full = "cd \(path.shellQuoted) && \(command)"
        do {
            try runner.launch(shellCommand: full, environment: ShellEnvironment.shared.runEnvironment())
        } catch {
            append("Failed to launch: \(error.localizedDescription)", .system)
            state = .failed(error.localizedDescription)
        }
    }

    func cancel() {
        runner?.terminate()
    }

    private func finish(_ code: Int32) {
        append(code == 0 ? "■ done (code 0)" : "■ exited (code \(code))", .system)
        state = .exited(code)
        runner = nil
    }

    private func append(_ text: String, _ kind: LogKind) {
        seq += 1
        lines.append(LogLine(seq: seq, raw: text, kind: kind))
        if lines.count > 2000 { lines.removeFirst(lines.count - 2000) }
    }
}
