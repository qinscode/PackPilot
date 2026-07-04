import SwiftUI
import AppKit

// MARK: - State presentation

extension RunState {
    var color: Color {
        switch self {
        case .running: return Theme.running
        case .exited(let code): return code == 0 ? Theme.info : Theme.error
        case .failed: return Theme.error
        }
    }

    var label: String {
        switch self {
        case .running: return "Running"
        case .exited(let code): return code == 0 ? "Exited" : "Exit \(code)"
        case .failed: return "Failed"
        }
    }
}

extension LogKind {
    var color: Color {
        switch self {
        case .stdout: return Theme.textPrimary.opacity(0.9)
        case .stderr: return Theme.error.opacity(0.95)
        case .system: return Theme.accent.opacity(0.85)
        }
    }
}

// MARK: - Status dot

struct StatusDot: View {
    let color: Color
    var pulsing: Bool = false
    @State private var animate = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .overlay {
                if pulsing {
                    Circle()
                        .stroke(color.opacity(0.6), lineWidth: 2)
                        .scaleEffect(animate ? 2.2 : 1)
                        .opacity(animate ? 0 : 0.8)
                }
            }
            .shadow(color: color.opacity(0.7), radius: 4)
            .onAppear {
                guard pulsing else { return }
                withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                    animate = true
                }
            }
    }
}

// MARK: - State pill

struct StatePill: View {
    let state: RunState

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(color: state.color, pulsing: state.isRunning)
            Text(state.label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(state.color)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(state.color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(state.color.opacity(0.25), lineWidth: 1))
    }
}

// MARK: - Small badge

struct CountBadge: View {
    let count: Int
    var tint: Color = Theme.accent

    var body: some View {
        Text("\(count)")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(minWidth: 18, minHeight: 18)
            .padding(.horizontal, 4)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

// MARK: - Icon button

struct IconButton: View {
    let symbol: String
    var help: String = ""
    var tint: Color = Theme.textSecondary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hovering ? Theme.textPrimary : tint)
                .frame(width: 28, height: 28)
                .background(hovering ? Theme.fillHover : .clear,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Search field

struct SearchField: View {
    @Binding var text: String
    var placeholder: String = "Search"

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Theme.textPrimary)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .glass(cornerRadius: 10, fill: Theme.fillSubtle)
    }
}

// MARK: - System helpers

extension View {
    /// Show the pointing-hand cursor while hovering (for links / clickable text).
    /// Uses continuous hover + `set()` so it overrides the I-beam that
    /// `textSelection` installs on selectable log lines.
    func handPointer() -> some View {
        onContinuousHover { phase in
            switch phase {
            case .active: NSCursor.pointingHand.set()
            case .ended: NSCursor.arrow.set()
            }
        }
    }

    /// Conditionally apply `handPointer()` — used for log lines that contain a URL.
    @ViewBuilder
    func handPointer(when condition: Bool) -> some View {
        if condition { handPointer() } else { self }
    }
}

enum SystemUI {
    /// Present a directory picker, returning the chosen folder.
    static func pickDirectory(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = message
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func reveal(_ path: String) {
        NSWorkspace.shared.selectFile(path, inFileViewerRootedAtPath: "")
    }
}
