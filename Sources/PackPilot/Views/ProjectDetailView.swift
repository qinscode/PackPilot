import SwiftUI

private enum DetailTab {
    case scripts
    case dependencies
}

struct ProjectDetailView: View {
    let project: NpmProject
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var procs: ProcessManager
    @EnvironmentObject var console: ConsoleController
    @State private var tab: DetailTab = .scripts
    @State private var terminalScript: ScriptEntry?   // PoC: script shown in the SwiftTerm sheet

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                header
                tabBar
            }
            .padding(.horizontal, 28)
            .padding(.top, 30)
            .padding(.bottom, 16)

            Divider().overlay(Theme.stroke)

            switch tab {
            case .scripts:
                scriptsTab
            case .dependencies:
                DependenciesView(project: project)
                    .id(project.id)
            }
        }
        .sheet(item: $terminalScript) { script in
            TerminalSheet(project: project, script: script)
        }
    }

    // MARK: - Scripts tab

    private var scriptsTab: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(project.scripts) { script in
                    ScriptCard(
                        script: script,
                        state: procs.task(project.id, script.name)?.state,
                        isSelected: console.activeTaskID == ProcessManager.key(project.id, script.name),
                        onSelect: { focus(script.name) },
                        onRun: { run(script.name) },
                        onStop: { procs.stop(project.id, script: script.name) },
                        onRestart: { procs.restart(project, script: script.name) },
                        onTerminal: { terminalScript = script }
                    )
                }
                if project.scripts.isEmpty {
                    Text("This package defines no scripts.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textTertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 8)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 16)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func run(_ script: String) {
        procs.start(project, script: script)
        console.focus(ProcessManager.key(project.id, script))
    }

    /// Focus a script's console if it has been launched.
    private func focus(_ script: String) {
        let key = ProcessManager.key(project.id, script)
        if procs.tasks[key] != nil { console.focus(key) }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(project.name)
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    if project.isRoot {
                        Text("ROOT")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.14), in: Capsule())
                    }
                }
                Button {
                    SystemUI.reveal(project.path)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder")
                        Text(project.displayPath)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
                .help("Reveal in Finder")
            }

            Spacer()
            PackageManagerPicker(project: project)
        }
    }

    private var tabBar: some View {
        HStack(spacing: 8) {
            TabChip(title: "Scripts", icon: "command", count: project.scripts.count,
                    isActive: tab == .scripts) { tab = .scripts }
            TabChip(title: "Dependencies", icon: "arrow.up.circle", count: nil,
                    isActive: tab == .dependencies) { tab = .dependencies }
            Spacer()
        }
    }
}

private struct TabChip: View {
    let title: String
    let icon: String
    let count: Int?
    let isActive: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(title).font(.system(size: 12.5, weight: .semibold))
                if let count {
                    Text("\(count)").font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isActive ? Theme.accent : Theme.textTertiary)
                }
            }
            .foregroundStyle(isActive ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 13).padding(.vertical, 7)
            .background {
                let shape = Capsule()
                if isActive {
                    shape.fill(.ultraThinMaterial)
                        .overlay(shape.fill(Color.white.opacity(0.08)))
                        .overlay(shape.strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                } else {
                    shape.fill(hovering ? Theme.fillHover : .clear)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Package manager picker

private struct PackageManagerPicker: View {
    let project: NpmProject
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        Menu {
            Button {
                store.setOverride(project, pm: nil)
            } label: {
                Label("Auto (detected: \(project.detectedPM.displayName))",
                      systemImage: project.overridePM == nil ? "checkmark" : "")
            }
            Divider()
            ForEach(PackageManagerKind.allCases) { pm in
                Button {
                    store.setOverride(project, pm: pm)
                } label: {
                    Label(pm.displayName, systemImage: project.overridePM == pm ? "checkmark" : "")
                }
            }
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "cube.box.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text(project.effectivePM.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(project.overridePM == nil ? "auto" : "manual")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Theme.textTertiary)
                }
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glass(cornerRadius: 10)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

// MARK: - Script card

private struct ScriptCard: View {
    let script: ScriptEntry
    let state: RunState?
    let isSelected: Bool
    let onSelect: () -> Void
    let onRun: () -> Void
    let onStop: () -> Void
    let onRestart: () -> Void
    let onTerminal: () -> Void
    @State private var hovering = false

    private var isRunning: Bool { state?.isRunning ?? false }

    var body: some View {
        HStack(spacing: 14) {
            StatusDot(color: state?.color ?? Theme.idle, pulsing: isRunning)

            VStack(alignment: .leading, spacing: 3) {
                Text(script.name)
                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Text(script.command)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1).truncationMode(.tail)
            }

            Spacer()

            if let state, !state.isRunning {
                Text(state.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(state.color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(state.color.opacity(0.12), in: Capsule())
            }

            IconButton(symbol: "terminal", help: "Open in terminal (PoC)", action: onTerminal)
            controls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(cardBackground)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var controls: some View {
        if isRunning {
            HStack(spacing: 6) {
                CapsuleButton(symbol: "arrow.clockwise", title: "Restart", tint: Theme.warn, action: onRestart)
                CapsuleButton(symbol: "stop.fill", title: "Stop", tint: Theme.error, action: onStop)
            }
        } else {
            CapsuleButton(symbol: "play.fill", title: "Run", tint: Theme.running, prominent: true, action: onRun)
        }
    }

    @ViewBuilder
    private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        ZStack {
            shape.fill(.ultraThinMaterial)
            shape.fill(Color.white.opacity(isSelected ? 0.08 : (hovering ? 0.05 : 0.03)))
        }
        .overlay(
            shape.strokeBorder(
                isSelected ? Theme.accent.opacity(0.45) : Theme.stroke,
                lineWidth: isSelected ? 1.5 : 1
            )
        )
    }
}

// MARK: - Terminal PoC sheet

/// Temporary: runs a script inside the SwiftTerm-backed terminal, fully isolated
/// from ProcessManager so the PoC can be evaluated (and removed) without touching
/// the real console. Close = force-kill the tree (verify no orphan node remains).
private struct TerminalSheet: View {
    let project: NpmProject
    let script: ScriptEntry
    @Environment(\.dismiss) private var dismiss

    private var command: String {
        "cd \(project.path.shellQuoted) && exec \(project.effectivePM.commandPreview(script: script.name))"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "terminal").foregroundStyle(Theme.accent)
                Text(script.name)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Text(project.name)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                Spacer()
                Button("Close") { dismiss() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().overlay(Theme.stroke)

            TerminalConsoleView(
                command: command,
                environment: ShellEnvironment.shared.runEnvironment()
            )
        }
        .frame(width: 780, height: 500)
    }
}

private struct CapsuleButton: View {
    let symbol: String
    let title: String
    let tint: Color
    var prominent: Bool = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(prominent ? Color(hex: 0x0D0910) : tint)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background {
                let shape = Capsule()
                if prominent {
                    shape.fill(hovering ? tint : tint.opacity(0.9))
                } else {
                    shape.fill(tint.opacity(hovering ? 0.22 : 0.14))
                        .overlay(shape.strokeBorder(tint.opacity(0.3), lineWidth: 1))
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
