import SwiftUI
import AppKit

/// The single global console. Lives at the bottom of the detail panel, switches
/// between every launched task across all projects, and detects clickable links.
/// Minimized by default.
struct LogConsoleView: View {
    @EnvironmentObject private var procs: ProcessManager
    @EnvironmentObject private var console: ConsoleController
    @EnvironmentObject private var settings: SettingsStore
    @State private var autoscroll = true

    private let expandedHeight: CGFloat = 320

    private var tasks: [RunningTask] {
        procs.tasks.values.sorted { $0.startedAt < $1.startedAt }
    }

    private var activeTask: RunningTask? {
        if let id = console.activeTaskID, let task = procs.tasks[id] { return task }
        return tasks.last { $0.state.isRunning } ?? tasks.last
    }

    private var showSwitcher: Bool { tasks.count > 1 }
    private var isExpanded: Bool { console.isExpanded }

    var body: some View {
        let topShape = UnevenRoundedRectangle(
            topLeadingRadius: 10, bottomLeadingRadius: 0,
            bottomTrailingRadius: 0, topTrailingRadius: 10, style: .continuous
        )
        VStack(spacing: 0) {
            toolbar
            if showSwitcher {
                switcherRow
            }
            if isExpanded {
                Divider().overlay(Theme.stroke)
                consoleBody.frame(height: expandedHeight)
            }
        }
        .background(consoleBackground)
        .clipShape(topShape)
        .overlay(topShape.strokeBorder(Theme.stroke, lineWidth: 1))
        // Keep the console a dark terminal panel in both themes: its syntax palette
        // and log-line colors are tuned for a dark backdrop (and a light terminal
        // is the odd one out — cf. Xcode/VS Code). Pinning dark makes every
        // adaptive Theme token inside resolve to its light-on-dark variant.
        .environment(\.colorScheme, .dark)
        .onAppear { autoscroll = settings.autoscrollByDefault }
    }

    private func toggleExpanded() {
        withAnimation(.easeInOut(duration: 0.22)) { console.isExpanded.toggle() }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            Button(action: toggleExpanded) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textSecondary)
                    .rotationEffect(.degrees(isExpanded ? 0 : 180))
                    .frame(width: 24, height: 24)
                    .background(Theme.fillSubtle, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(isExpanded ? "Minimize console" : "Expand console")

            Image(systemName: "terminal")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)

            if showSwitcher {
                Text("Console")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            } else if let task = activeTask {
                Circle().fill(task.state.color).frame(width: 7, height: 7)
                    .shadow(color: task.state.color.opacity(0.7), radius: 3)
                Text(task.script)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Text(task.projectName)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                if !isExpanded, let peek = task.logs.last?.text, !peek.isEmpty {
                    Text(peek)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1).truncationMode(.tail)
                }
            } else {
                Text("Console")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            if let task = activeTask {
                if let url = LinkScanner.preferredURL(in: task.logs, taskID: task.id) {
                    OpenLinkButton(url: url)
                }

                Text("\(task.logs.count) lines")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)

                if isExpanded {
                    Toggle(isOn: $autoscroll) {
                        Image(systemName: "arrow.down.to.line")
                    }
                    .toggleStyle(.button).buttonStyle(.plain)
                    .foregroundStyle(autoscroll ? Theme.accent : Theme.textTertiary)
                    .help("Auto-scroll")

                    IconButton(symbol: "doc.on.doc", help: "Copy output") { copy(task) }
                }
                IconButton(symbol: "arrow.clockwise", help: "Restart") {
                    procs.restartByKey(task.id)
                }
                if task.state.isRunning {
                    IconButton(symbol: "stop.fill", help: "Stop", tint: Theme.error) {
                        procs.stop(task.projectID, script: task.script)
                    }
                }
                IconButton(symbol: "trash", help: "Clear output") {
                    procs.clearLogs(task.id)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture(perform: toggleExpanded)
    }

    // MARK: - Switcher

    private var switcherRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tasks) { task in
                    ConsoleTab(
                        task: task,
                        isActive: task.id == activeTask?.id,
                        onSelect: { console.focus(task.id) },
                        onDismiss: { dismiss(task) }
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
        }
    }

    private func dismiss(_ task: RunningTask) {
        if console.activeTaskID == task.id { console.activeTaskID = nil }
        procs.dismiss(task.id)
    }

    // MARK: - Console body

    @ViewBuilder
    private var consoleBody: some View {
        if let task = activeTask {
            ConsoleTextView(
                logs: task.logs,
                fontSize: settings.consoleFontSize,
                autoscroll: autoscroll,
                accent: Theme.accent,
                identity: task.id
            )
        } else {
            VStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 26))
                    .foregroundStyle(Theme.textTertiary)
                Text("Run a script to see its output here")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Styling

    private var consoleBackground: some View {
        ZStack {
            Color(hex: 0x07050C).opacity(0.55)
            LinearGradient(
                colors: [Color.white.opacity(0.035), .clear],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: 40)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(.ultraThinMaterial)
    }

    private func copy(_ task: RunningTask) {
        let text = task.logs.map(\.text).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Console switcher tab

private struct ConsoleTab: View {
    let task: RunningTask
    let isActive: Bool
    let onSelect: () -> Void
    let onDismiss: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(color: task.state.color, pulsing: task.state.isRunning)
            Text(task.script)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(isActive ? Theme.textPrimary : Theme.textSecondary)
                .lineLimit(1)
            Text(task.projectName)
                .font(.system(size: 9.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
            if !task.state.isRunning && hovering {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
            let shape = Capsule()
            if isActive {
                shape.fill(Color.white.opacity(0.10))
                    .overlay(shape.strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
            } else {
                shape.fill(hovering ? Theme.fillHover : Theme.fillSubtle)
            }
        }
        .contentShape(Capsule())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
    }
}

// MARK: - Open link button

private struct OpenLinkButton: View {
    let url: URL
    @State private var hovering = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "safari.fill").font(.system(size: 11, weight: .semibold))
                Text("Open").font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(hovering ? Color(hex: 0x0D0910) : Theme.accent)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background {
                let shape = Capsule()
                if hovering { shape.fill(Theme.accent) }
                else { shape.fill(Theme.accent.opacity(0.14)).overlay(shape.strokeBorder(Theme.accent.opacity(0.3), lineWidth: 1)) }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .handPointer()
        .help(url.absoluteString)
    }
}
