import Foundation

/// Origin of a log line, used for tinting in the console.
enum LogKind: Sendable {
    case stdout
    case stderr
    case system   // PackPilot's own annotations (start, exit, restart)
}

/// A single rendered console line.
struct LogLine: Identifiable, Sendable {
    let seq: Int
    let text: String        // plain, ANSI stripped — used for copy, links, line peek
    let ansi: String?       // original text with ANSI codes intact, nil when none present
    let kind: LogKind
    var id: Int { seq }

    /// Build a line from raw process output. Keeps the ANSI-bearing original only
    /// when it actually carries escape codes, so plain lines stay cheap.
    init(seq: Int, raw: String, kind: LogKind) {
        self.seq = seq
        self.kind = kind
        if ANSI.contains(raw) {
            self.text = ANSI.strip(raw)
            self.ansi = raw
        } else {
            self.text = raw
            self.ansi = nil
        }
    }
}

/// Lifecycle state of a launched script.
enum RunState: Equatable, Sendable {
    case running
    case exited(Int32)
    case failed(String)

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

/// A script that has been launched at least once, with its live output.
struct RunningTask: Identifiable, Sendable {
    let id: String          // ProcessManager key: "<projectPath>::<script>"
    let projectID: String
    let projectName: String
    let path: String
    let script: String
    let pm: PackageManagerKind
    var state: RunState
    var logs: [LogLine]
    var startedAt: Date
}
