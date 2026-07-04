import Foundation

extension String {
    /// Single-quote for safe inclusion in a shell command.
    var shellQuoted: String {
        "'" + replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

/// Resolves the user's real interactive-login PATH once, so spawned package
/// managers installed via nvm / Homebrew / Volta are found even though a GUI
/// app does not inherit the terminal's environment.
final class ShellEnvironment {
    static let shared = ShellEnvironment()

    private let lock = NSLock()
    private var cachedPath: String?

    /// The user's interactive-login PATH, resolved once. Thread-safe: the first
    /// caller (a main-thread launch *or* a background dependency check) runs the
    /// `zsh` probe while any concurrent caller waits, so it never runs twice.
    var resolvedPath: String {
        lock.lock()
        defer { lock.unlock() }
        if let cachedPath { return cachedPath }
        let path = Self.loginShellPath()
        cachedPath = path
        return path
    }

    private static func loginShellPath() -> String {
        let fallback = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/local/bin:/usr/bin:/bin"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-ilc", "echo $PATH"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return fallback
        }
        // Drain to EOF *before* waiting: a verbose `.zshrc` that prints more than
        // the pipe buffer (~64 KB) would otherwise block the child — and this call
        // with it — forever.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let path = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? fallback : path
    }

    /// Environment dictionary for launched scripts.
    func runEnvironment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = resolvedPath
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        return env
    }
}
