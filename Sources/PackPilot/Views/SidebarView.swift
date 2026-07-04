import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var procs: ProcessManager
    @Binding var selection: SidebarSelection

    @State private var query = ""
    @State private var collapsed: Set<String> = []

    var body: some View {
        VStack(spacing: 0) {
            brandHeader
                .padding(.top, 30)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

            NavPill(
                title: "Overview",
                symbol: "square.grid.2x2.fill",
                badge: procs.runningTasks.count,
                isSelected: selection == .overview
            ) { selection = .overview }
            .padding(.horizontal, 12)

            SearchField(text: $query, placeholder: "Search packages")
                .padding(.horizontal, 12)
                .padding(.top, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(displayedGroups) { group in
                        groupSection(group)
                    }

                    if store.projects.isEmpty && !store.isScanning {
                        emptyHint
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 14)
            }
            .scrollIndicators(.never)

            Spacer(minLength: 0)
            VStack(spacing: 10) {
                addControls
                Divider().overlay(Theme.stroke).padding(.horizontal, 2)
                NavPill(
                    title: "Settings",
                    symbol: "gearshape.fill",
                    isSelected: selection == .settings
                ) { selection = .settings }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.opacity(0.02))
        .background(.ultraThinMaterial.opacity(0.25))
    }

    // MARK: - Header

    private var brandHeader: some View {
        HStack(spacing: 10) {
            Brand.logoView(side: 32)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text("PackPilot")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            if store.isScanning {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.accent)
            } else {
                IconButton(symbol: "arrow.clockwise", help: "Rescan all roots") {
                    store.reload()
                }
            }
        }
    }

    // MARK: - Groups

    private var displayedGroups: [ProjectGroup] {
        guard !query.isEmpty else { return store.groups }
        let needle = query.lowercased()
        return store.groups.compactMap { group in
            let matches = group.projects.filter {
                $0.name.lowercased().contains(needle) || $0.path.lowercased().contains(needle)
            }
            return matches.isEmpty ? nil : ProjectGroup(name: group.name, projects: matches)
        }
    }

    private func isExpanded(_ group: ProjectGroup) -> Bool {
        !query.isEmpty || !collapsed.contains(group.name)
    }

    @ViewBuilder
    private func groupSection(_ group: ProjectGroup) -> some View {
        GroupHeaderRow(
            name: group.name,
            count: group.projects.count,
            runningCount: group.projects.reduce(0) { $0 + procs.runningCount(forProject: $1.id) },
            isExpanded: isExpanded(group)
        ) {
            toggle(group.name)
        }
        .contextMenu {
            Button("Rescan") { store.reload() }
            if group.name != "Added", let root = matchingRoot(for: group.name) {
                Button("Remove root", role: .destructive) { store.removeScanRoot(root) }
            }
        }

        if isExpanded(group) {
            ForEach(group.projects) { project in
                ProjectSidebarRow(
                    project: project,
                    runningCount: procs.runningCount(forProject: project.id),
                    isSelected: selection == .project(project.id)
                ) {
                    selection = .project(project.id)
                }
                .contextMenu {
                    Button("Reveal in Finder", systemImage: "folder") { SystemUI.reveal(project.path) }
                    Button("Hide", systemImage: "eye.slash") {
                        if selection == .project(project.id) { selection = .overview }
                        store.hide(project)
                    }
                }
            }
            .padding(.bottom, 4)
        }
    }

    private func toggle(_ name: String) {
        if collapsed.contains(name) { collapsed.remove(name) } else { collapsed.insert(name) }
    }

    private func matchingRoot(for groupName: String) -> String? {
        store.scanRoots.first { ($0 as NSString).lastPathComponent == groupName }
    }

    // MARK: - Footer

    private var addControls: some View {
        AddRow(title: "Add folder", symbol: "folder.badge.plus", prominent: true) {
            if let url = SystemUI.pickDirectory(
                message: "Choose a folder — PackPilot scans it for every package.json (single package or whole monorepo)."
            ) {
                store.addScanRoot(url)
            }
        }
    }

    private var emptyHint: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No packages yet")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.textSecondary)
            Text("Add a monorepo root below to discover every package.json inside it.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Rows

private struct NavPill: View {
    let title: String
    let symbol: String
    var badge: Int? = nil
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textSecondary)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                Spacer()
                if let badge, badge > 0 {
                    CountBadge(count: badge, tint: Theme.running)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(pillBackground)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
    }

    @ViewBuilder
    private var pillBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if isSelected {
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(Color.white.opacity(0.10))
            }
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
        } else {
            shape.fill(hovering ? Theme.fillHover : .clear)
        }
    }
}

private struct GroupHeaderRow: View {
    let name: String
    let count: Int
    let runningCount: Int
    let isExpanded: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                Text(name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                if runningCount > 0 {
                    StatusDot(color: Theme.running, pulsing: true)
                }
                Spacer()
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(hovering ? Theme.fillHover : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
        .padding(.top, 6)
    }
}

private struct ProjectSidebarRow: View {
    let project: NpmProject
    let runningCount: Int
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: project.isRoot ? "house.fill" : "shippingbox.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary)
                    .frame(width: 16)
                Text(project.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                Spacer()
                if runningCount > 0 {
                    CountBadge(count: runningCount, tint: Theme.running)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 9)
            .padding(.vertical, 7)
            .background(rowBackground)
            // Outer margin recreates the visual gap while keeping adjacent
            // rows' hover regions touching, so the highlight hands off with
            // no dead zone between items.
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.16), value: hovering)
    }

    @ViewBuilder
    private var rowBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        if isSelected {
            shape.fill(Color.white.opacity(0.10))
                .overlay(shape.strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        } else {
            shape.fill(hovering ? Theme.fillHover : .clear)
        }
    }
}

private struct AddRow: View {
    let title: String
    let symbol: String
    let prominent: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                Spacer()
            }
            .foregroundStyle(prominent
                             ? (hovering ? Theme.textPrimary : Theme.accent)
                             : (hovering ? Theme.textSecondary : Theme.textTertiary))
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background {
                let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                if prominent {
                    shape.fill(hovering ? Theme.accent.opacity(0.16) : Theme.accent.opacity(0.10))
                        .overlay(shape.strokeBorder(Theme.accent.opacity(0.28), lineWidth: 1))
                } else {
                    shape.fill(hovering ? Theme.fillHover : .clear)
                }
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
