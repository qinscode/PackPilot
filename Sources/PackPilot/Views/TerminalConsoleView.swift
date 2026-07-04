import SwiftUI
import AppKit
import Darwin
import SwiftTerm

/// PoC: a SwiftTerm `LocalProcessTerminalView` running a script inside a real
/// pseudo-terminal. SwiftTerm owns the pty plumbing (forkpty + login_tty gives the
/// child its OWN controlling terminal — without that, the child fights PackPilot's tty
/// when launched via `swift run` and the UI freezes). PackPilot still owns the lifecycle
/// decision: termination is a **group kill** via `kill(-shellPid)`, which works
/// because forkpty's setsid makes shellPid the process-group leader, so the whole
/// tree (the package manager *and* the node dev-server it forks) goes down.
struct TerminalConsoleView: NSViewRepresentable {
    let command: String                  // full shell command, e.g. "cd <path> && exec npm run dev"
    let environment: [String: String]
    var onExit: ((Int32) -> Void)? = nil

    func makeCoordinator() -> Coordinator { Coordinator(onExit: onExit) }

    func makeNSView(context: Context) -> LocalProcessTerminalView {
        let view = LocalProcessTerminalView(frame: CGRect(x: 0, y: 0, width: 720, height: 440))
        view.processDelegate = context.coordinator
        view.nativeBackgroundColor = NSColor(calibratedRed: 0.027, green: 0.020, blue: 0.047, alpha: 1)
        view.nativeForegroundColor = NSColor(calibratedWhite: 0.90, alpha: 1)
        if let font = NSFont(name: "SF Mono", size: 12) ?? NSFont(name: "Menlo", size: 12) {
            view.font = font
        }
        context.coordinator.view = view

        var env = environment
        if env["TERM"] == nil { env["TERM"] = "xterm-256color" }
        let envArray = env.map { "\($0.key)=\($0.value)" }

        // `exec`-ing the package manager inside the shell makes shellPid map to it;
        // login_tty already set up the controlling terminal, so isatty() is true.
        view.startProcess(executable: "/bin/zsh", args: ["-lc", command], environment: envArray)
        return view
    }

    func updateNSView(_ nsView: LocalProcessTerminalView, context: Context) {}

    static func dismantleNSView(_ nsView: LocalProcessTerminalView, coordinator: Coordinator) {
        coordinator.groupKill()
    }

    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        weak var view: LocalProcessTerminalView?
        let onExit: ((Int32) -> Void)?

        init(onExit: ((Int32) -> Void)?) { self.onExit = onExit }

        /// Force-kill the whole process group (view is going away). SIGKILL because
        /// dismantle = the sheet was closed; no point waiting on a graceful stop.
        func groupKill() {
            guard let process = view?.process, process.shellPid != 0 else { return }
            kill(-process.shellPid, SIGKILL)
            view?.terminate()   // let SwiftTerm tear its DispatchIO/fd down cleanly
        }

        func processTerminated(source: TerminalView, exitCode: Int32?) {
            onExit?(exitCode ?? 0)
        }

        func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    }
}
