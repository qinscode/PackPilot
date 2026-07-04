import Foundation
import SwiftTerm

// Headless probe for the exact pty + terminal stack PackPilot uses (SwiftTerm's
// LocalProcess = forkpty/login_tty, Terminal = answers DA/DSR queries). Runs a
// command in a pseudo-terminal, periodically dumps the *rendered* screen so we
// can see whether an interactive CLI (expo/metro) draws its key menu, optionally
// sends keystrokes, then group-kills via kill(-shellPid) and checks for orphans.
//
// usage: swift run ExpoProbe <project-dir> [command] [keys-to-send]
//   command  defaults to "npx expo start"
//   keys     e.g. "w" or "?"; each char sent 0.6s apart after the menu appears

let argv = CommandLine.arguments
guard argv.count >= 2 else {
    FileHandle.standardError.write(Data("usage: ExpoProbe <project-dir> [command] [keys]\n".utf8))
    exit(2)
}
let dir = argv[1]
let command = argv.count >= 3 ? argv[2] : "npx expo start"
let keys = argv.count >= 4 ? argv[3] : ""

let ioQueue = DispatchQueue(label: "probe.io")          // LocalProcess delivers here, not main
let doneSem = DispatchSemaphore(value: 0)

let term = HeadlessTerminal(queue: ioQueue, options: TerminalOptions(cols: 100, rows: 30)) { code in
    print("\n=== process EXITED early: code \(code.map(String.init) ?? "nil") ===")
}

func dumpScreen(_ label: String) {
    ioQueue.sync {
        let text = String(decoding: term.terminal.getBufferAsData(), as: UTF8.self)
        print("\n────────── SCREEN: \(label) ──────────")
        print(text)
        print("────────── END: \(label) ──────────")
    }
}

var env = ProcessInfo.processInfo.environment
env["TERM"] = "xterm-256color"
let envArray = env.map { "\($0.key)=\($0.value)" }

let full = "cd \(dir) && exec \(command)"
print("=== launch: /bin/zsh -lc \(full.debugDescription) ===")
try? FileManager.default.createDirectory(atPath: "/tmp/expo_probe_raw", withIntermediateDirectories: true)
term.process.setHostLogging(directory: "/tmp/expo_probe_raw")
print("=== raw byte chunks → /tmp/expo_probe_raw/ ===")
term.process.startProcess(executable: "/bin/zsh", args: ["-lc", full], environment: envArray)

DispatchQueue.global().async {
    Thread.sleep(forTimeInterval: 10)               // give the dev server time to boot
    dumpScreen("after 10s")

    if !keys.isEmpty {
        print("\n=== sending keys \(keys.debugDescription) (0.6s apart) ===")
        for ch in keys {
            term.send(String(ch))
            Thread.sleep(forTimeInterval: 0.6)
        }
        Thread.sleep(forTimeInterval: 4)
        dumpScreen("after keys")
    }

    let pid = term.process.shellPid
    print("\n=== group-kill: kill(-\(pid), SIGTERM) then SIGKILL ===")
    if pid > 0 { kill(-pid, SIGTERM) }
    Thread.sleep(forTimeInterval: 2)
    if pid > 0 { kill(-pid, SIGKILL) }
    Thread.sleep(forTimeInterval: 1)

    print("\n=== orphan check: pgrep -fl 'expo|metro' ===")
    let check = Process()
    check.executableURL = URL(fileURLWithPath: "/bin/sh")
    check.arguments = ["-c", "pgrep -fl 'expo|metro' || echo '(none — clean)'"]
    try? check.run()
    check.waitUntilExit()

    doneSem.signal()
}

doneSem.wait()
print("\n=== probe done ===")
exit(0)
