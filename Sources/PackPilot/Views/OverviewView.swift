import SwiftUI

struct OverviewView: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var procs: ProcessManager
    @EnvironmentObject var history: RunHistoryStore
    @Binding var selection: SidebarSelection
    @State private var query = ""

    private let maxRecommendations = 4

    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 360), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                header
                statRow

                if !procs.runningTasks.isEmpty {
                    section("Running now") {
                        VStack(spacing: 10) {
                            ForEach(procs.runningTasks) { task in
                                RunningTaskRow(task: task) { selection = .project(task.projectID) }
                            }
                        }
                    }
                }

                if !recommendations.isEmpty {
                    section("Recommended") {
                        VStack(spacing: 7) {
                            ForEach(recommendations) { stat in
                                RecommendationRow(
                                    stat: stat,
                                    onRun: { run(stat) },
                                    onOpen: { selection = .project(stat.projectID) },
                                    onDismiss: { history.forget(stat.key) }
                                )
                            }
                        }
                    }
                }

                section("Packages") {
                    SearchField(text: $query, placeholder: "Filter packages")
                        .frame(maxWidth: 360)
                        .padding(.bottom, 4)

                    if filtered.isEmpty {
                        emptyState
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 14) {
                            ForEach(filtered) { project in
                                PackageCard(
                                    project: project,
                                    runningCount: procs.runningCount(forProject: project.id)
                                ) {
                                    selection = .project(project.id)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 34)
            .padding(.bottom, 40)
        }
    }

    /// Scripts worth surfacing as one-click suggestions, minus anything already
    /// running (shown above) or whose project has since disappeared from view.
    private var recommendations: [RunStat] {
        let running = Set(procs.runningTasks.map(\.id))
        let visible = Set(store.visibleProjects.map(\.id))
        return history
            .recommendations(excluding: running, limit: maxRecommendations)
            .filter { visible.contains($0.projectID) }
    }

    /// Launch a recommendation and jump to its project so its console is in view.
    private func run(_ stat: RunStat) {
        if let project = store.project(id: stat.projectID) {
            procs.start(project, script: stat.script)
        } else {
            procs.start(stat: stat)
        }
        selection = .project(stat.projectID)
    }

    private var filtered: [NpmProject] {
        guard !query.isEmpty else { return store.visibleProjects }
        let needle = query.lowercased()
        return store.visibleProjects.filter {
            $0.name.lowercased().contains(needle) || $0.path.lowercased().contains(needle)
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Dashboard")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("Every package across your monorepos, ready to launch.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var statRow: some View {
        HStack(spacing: 14) {
            StatCard(label: "Packages", value: "\(store.visibleProjects.count)",
                     symbol: "shippingbox.fill", tint: Theme.accent)
            StatCard(label: "Running", value: "\(procs.runningTasks.count)",
                     symbol: "bolt.fill", tint: Theme.running)
            StatCard(label: "Monorepos", value: "\(store.scanRoots.count)",
                     symbol: "folder.fill", tint: Theme.info)
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
            content()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 32))
                .foregroundStyle(Theme.accent)
            Text(store.projects.isEmpty ? "No packages discovered yet" : "No matches")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            if store.projects.isEmpty {
                Text("Add a monorepo root from the sidebar to scan it for package.json files.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
        .glass(cornerRadius: 16)
    }
}

// MARK: - Cards

private struct StatCard: View {
    let label: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(cornerRadius: 16)
    }
}

private struct PackageCard: View {
    let project: NpmProject
    let runningCount: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: project.isRoot ? "house.fill" : "shippingbox.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(runningCount > 0 ? Theme.running : Theme.accent)
                    Text(project.name)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                    if runningCount > 0 {
                        StatusDot(color: Theme.running, pulsing: true)
                    }
                }

                Text(project.shortPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1).truncationMode(.middle)

                HStack(spacing: 8) {
                    Tag(text: project.effectivePM.displayName, tint: Theme.accent)
                    Tag(text: "\(project.scripts.count) scripts", tint: Theme.info)
                    Spacer()
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(Color.white.opacity(hovering ? 0.07 : 0.035))
                }
                .overlay(shape.strokeBorder(
                    hovering ? Theme.strokeStrong : Theme.stroke, lineWidth: 1))
                .shadow(color: .black.opacity(hovering ? 0.25 : 0), radius: 10, y: 4)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct Tag: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

private struct RecommendationRow: View {
    let stat: RunStat
    let onRun: () -> Void
    let onOpen: () -> Void
    let onDismiss: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.warn)

            Text("\(stat.projectName)  ·  \(stat.script)")
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer()

            if hovering {
                IconButton(symbol: "xmark", help: "Dismiss suggestion", action: onDismiss)
            }
            IconButton(symbol: "arrow.up.right.square", help: "Open package", action: onOpen)
            RunButton(action: onRun)
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .glass(cornerRadius: 11, fill: Color.white.opacity(hovering ? 0.06 : 0.035))
        .onHover { hovering = $0 }
    }
}

/// Compact accented "Run" pill used inside recommendation rows.
private struct RunButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
                Text("Run").font(.system(size: 11.5, weight: .semibold))
            }
            .foregroundStyle(hovering ? Color.black.opacity(0.85) : Theme.accent)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(hovering ? Theme.accent : Theme.accent.opacity(0.14),
                        in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Run script")
    }
}

private struct RunningTaskRow: View {
    @EnvironmentObject var procs: ProcessManager
    let task: RunningTask
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            StatusDot(color: Theme.running, pulsing: true)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(task.projectName)  ·  \(task.script)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                Text(task.pm.commandPreview(script: task.script))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            IconButton(symbol: "arrow.clockwise", help: "Restart") {
                procs.restartByKey(task.id)
            }
            IconButton(symbol: "stop.fill", help: "Stop", tint: Theme.error) {
                procs.stop(task.projectID, script: task.script)
            }
            IconButton(symbol: "arrow.up.right.square", help: "Open package", action: onOpen)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glass(cornerRadius: 13, fill: Color.white.opacity(hovering ? 0.06 : 0.035))
        .onHover { hovering = $0 }
    }
}
