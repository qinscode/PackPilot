import Foundation
import Darwin

/// Spawns a script in its own process group so the whole tree (the package
/// manager *and* the node dev-server it forks) can be killed together, and
/// streams stdout/stderr back line by line.
final class ProcessRunner {
    private(set) var pid: pid_t = -1

    /// Seconds to wait after SIGTERM before escalating to SIGKILL.
    var graceSeconds: Double = 4

    private let outPipe = Pipe()
    private let errPipe = Pipe()
    private let lock = NSLock()
    private var outRemainder = Data()
    private var errRemainder = Data()
    private var finished = false
    private var outEOF = false
    private var errEOF = false
    private var exitStatus: Int32?

    /// Called on a background queue for every complete line.
    var onLine: ((String, LogKind) -> Void)?
    /// Called once with the exit code (128 + signal if killed).
    var onExit: ((Int32) -> Void)?

    // MARK: - Launch

    func launch(shellCommand: String, environment: [String: String]) throws {
        let outW = outPipe.fileHandleForWriting.fileDescriptor
        let errW = errPipe.fileHandleForWriting.fileDescriptor
        let outR = outPipe.fileHandleForReading.fileDescriptor
        let errR = errPipe.fileHandleForReading.fileDescriptor

        var fileActions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fileActions)
        posix_spawn_file_actions_adddup2(&fileActions, outW, STDOUT_FILENO)
        posix_spawn_file_actions_adddup2(&fileActions, errW, STDERR_FILENO)
        posix_spawn_file_actions_addclose(&fileActions, outR)
        posix_spawn_file_actions_addclose(&fileActions, errR)
        defer { posix_spawn_file_actions_destroy(&fileActions) }

        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        // New process group whose id == child pid, so kill(-pid) reaches the tree.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)
        defer { posix_spawnattr_destroy(&attr) }

        let argv = ["/bin/zsh", "-lc", shellCommand]
        let envp = environment.map { "\($0.key)=\($0.value)" }

        var newPid: pid_t = 0
        let rc = Self.withCArray(argv) { argvPtr in
            Self.withCArray(envp) { envPtr in
                posix_spawn(&newPid, "/bin/zsh", &fileActions, &attr, argvPtr, envPtr)
            }
        }
        guard rc == 0 else {
            throw NSError(domain: "ProcessRunner", code: Int(rc), userInfo: [
                NSLocalizedDescriptionKey: "posix_spawn failed: \(String(cString: strerror(rc)))"
            ])
        }
        pid = newPid

        // Parent must close the write ends so EOF is observed on read.
        outPipe.fileHandleForWriting.closeFile()
        errPipe.fileHandleForWriting.closeFile()

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; self?.markEOF(.stdout); return }
            self?.consume(data, kind: .stdout)
        }
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; self?.markEOF(.stderr); return }
            self?.consume(data, kind: .stderr)
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            var status: Int32 = 0
            waitpid(self.pid, &status, 0)
            self.lock.lock()
            self.exitStatus = status
            self.lock.unlock()
            self.tryFinish()
            // The child is reaped, but a stray grandchild that escaped the process
            // group could keep a pipe's write end open so EOF never arrives.
            // Finalize anyway after a short grace so the task can't hang forever.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in
                self?.forceFinish()
            }
        }
    }

    // MARK: - Termination

    func terminate(force: Bool = false) {
        guard pid > 0 else { return }
        let signal = force ? SIGKILL : SIGTERM
        kill(-pid, signal)
        if !force {
            let target = pid
            let grace = graceSeconds
            DispatchQueue.global().asyncAfter(deadline: .now() + grace) {
                kill(-target, SIGKILL)
            }
        }
    }

    // MARK: - Output handling

    private func consume(_ data: Data, kind: LogKind) {
        lock.lock()
        let lines: [String]
        if kind == .stderr {
            lines = Self.splitLines(appending: data, into: &errRemainder)
        } else {
            lines = Self.splitLines(appending: data, into: &outRemainder)
        }
        lock.unlock()
        for line in lines { onLine?(line, kind) }
    }

    /// Record that one stream drained to EOF, then try to finalize.
    private func markEOF(_ kind: LogKind) {
        lock.lock()
        if kind == .stderr { errEOF = true } else { outEOF = true }
        lock.unlock()
        tryFinish()
    }

    /// Finalize only once *both* pipes have drained to EOF and the child has been
    /// reaped — so buffered output isn't dropped. Closing the pipes from the
    /// waitpid thread the instant the child exits (the previous behavior) could
    /// truncate the final lines a chatty/short-lived command had just written.
    private func tryFinish() {
        lock.lock()
        guard !finished, outEOF, errEOF, let status = exitStatus else { lock.unlock(); return }
        finished = true
        let trailing = drainRemaindersLocked()
        lock.unlock()
        deliver(status: status, trailing: trailing)
    }

    /// Fallback finalize when EOF never arrives (see the waitpid grace timer).
    private func forceFinish() {
        lock.lock()
        guard !finished, let status = exitStatus else { lock.unlock(); return }
        finished = true
        let trailing = drainRemaindersLocked()
        lock.unlock()
        outPipe.fileHandleForReading.readabilityHandler = nil
        errPipe.fileHandleForReading.readabilityHandler = nil
        deliver(status: status, trailing: trailing)
    }

    /// Emit any partial trailing line, then report the exit code. Called once.
    private func deliver(status: Int32, trailing: [(String, LogKind)]) {
        for (text, kind) in trailing where !text.isEmpty { onLine?(text, kind) }
        let code: Int32 = (status & 0x7f) == 0 ? ((status >> 8) & 0xff) : (128 + (status & 0x7f))
        onExit?(code)
    }

    /// Pull any buffered partial (newline-less) lines out of the remainders.
    /// Caller must hold `lock`.
    private func drainRemaindersLocked() -> [(String, LogKind)] {
        var trailing: [(String, LogKind)] = []
        if !outRemainder.isEmpty { trailing.append((Self.decode(outRemainder), .stdout)); outRemainder.removeAll() }
        if !errRemainder.isEmpty { trailing.append((Self.decode(errRemainder), .stderr)); errRemainder.removeAll() }
        return trailing
    }

    // MARK: - Helpers

    private static func splitLines(appending data: Data, into remainder: inout Data) -> [String] {
        remainder.append(data)
        var lines: [String] = []
        while let newline = remainder.firstIndex(of: 0x0A) {
            let lineData = remainder.subdata(in: remainder.startIndex..<newline)
            remainder.removeSubrange(remainder.startIndex...newline)
            lines.append(decode(lineData))
        }
        return lines
    }

    /// Decode a line, preserving any ANSI codes — the console layer renders them
    /// (real terminal colors) and strips them for plain operations like copy.
    private static func decode(_ data: Data) -> String {
        var string = String(decoding: data, as: UTF8.self)
        if string.hasSuffix("\r") { string.removeLast() }
        return string
    }

    private static func withCArray<R>(_ array: [String],
                                      _ body: (UnsafePointer<UnsafeMutablePointer<CChar>?>) -> R) -> R {
        var cArray: [UnsafeMutablePointer<CChar>?] = array.map { strdup($0) }
        cArray.append(nil)
        defer { for pointer in cArray where pointer != nil { free(pointer) } }
        return cArray.withUnsafeBufferPointer { body($0.baseAddress!) }
    }
}
