import SwiftUI

struct DependenciesView: View {
    let project: NpmProject

    @State private var deps: [OutdatedDependency] = []
    @State private var loading = true
    @State private var errorMessage: String?
    @State private var filter = ""
    @State private var selected: Set<String> = []
    @State private var session: CommandSession?
    @State private var loadedOnce = false

    var body: some View {
        VStack(spacing: 0) {
            controlBar
                .padding(.horizontal, 28)
                .padding(.vertical, 14)
            Divider().overlay(Theme.stroke)
            content
        }
        .task { await loadIfNeeded() }
        .sheet(isPresented: Binding(get: { session != nil }, set: { if !$0 { session = nil } })) {
            if let session {
                UpdateSheet(session: session) {
                    self.session = nil
                    Task { await reload() }
                }
            }
        }
    }

    private var filtered: [OutdatedDependency] {
        guard !filter.isEmpty else { return deps }
        let needle = filter.lowercased()
        return deps.filter { $0.name.lowercased().contains(needle) }
    }

    // MARK: - Control bar

    private var controlBar: some View {
        HStack(spacing: 12) {
            SearchField(text: $filter, placeholder: "Filter dependencies")
                .frame(maxWidth: 300)

            if !deps.isEmpty {
                SeverityLegend(deps: deps)
            }

            Spacer()

            if !deps.isEmpty {
                Button(action: { runUpdate(updateTargets) }) {
                    Text(updateButtonTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x0D0910))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.running, in: Capsule())
                }
                .buttonStyle(.plain)
            }

            if loading {
                ProgressView().controlSize(.small).tint(Theme.accent)
            } else {
                IconButton(symbol: "arrow.clockwise", help: "Re-check") {
                    Task { await reload() }
                }
            }
        }
    }

    private var updateTargets: [String] {
        selected.isEmpty ? deps.map(\.name) : Array(selected)
    }

    private var updateButtonTitle: String {
        selected.isEmpty ? "Update All (\(deps.count))" : "Update Selected (\(selected.count))"
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if loading {
            centered {
                ProgressView().controlSize(.large).tint(Theme.accent)
                Text("Checking for updates…")
                    .font(.system(size: 13)).foregroundStyle(Theme.textSecondary)
            }
        } else if let errorMessage {
            centered {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 28)).foregroundStyle(Theme.warn)
                Text("Couldn't check \(project.effectivePM.displayName)")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.textSecondary)
                Text(errorMessage)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }
        } else if deps.isEmpty {
            centered {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 30)).foregroundStyle(Theme.running)
                Text("Everything is up to date")
                    .font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.textPrimary)
                Text("No outdated dependencies in \(project.name).")
                    .font(.system(size: 12.5)).foregroundStyle(Theme.textTertiary)
            }
        } else {
            tableHeader
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(filtered) { dep in
                        DependencyRow(
                            dep: dep,
                            isSelected: selected.contains(dep.id),
                            onToggle: { toggle(dep.id) },
                            onUpdate: { runUpdate([dep.name]) }
                        )
                        Divider().overlay(Theme.stroke.opacity(0.5))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    private var tableHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: allSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(allSelected ? Theme.accent : Theme.textTertiary)
                .frame(width: 18)
                .onTapGesture(perform: toggleAll)
            columnLabel("Package", width: nil)
            columnLabel("Installed", width: 96, align: .trailing)
            Spacer().frame(width: 18)
            columnLabel("Latest", width: 96, align: .leading)
            columnLabel("Update", width: 76, align: .center)
            columnLabel("Action", width: 84, align: .trailing)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 9)
        .background(Color.white.opacity(0.03))
    }

    private func columnLabel(_ text: String, width: CGFloat?, align: Alignment = .leading) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(Theme.textTertiary)
            .frame(width: width, alignment: align)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: align)
    }

    private var allSelected: Bool { !deps.isEmpty && selected.count == deps.count }

    @ViewBuilder
    private func centered<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 10) { content() }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func toggleAll() {
        selected = allSelected ? [] : Set(deps.map(\.id))
    }

    private func runUpdate(_ pkgs: [String]) {
        guard !pkgs.isEmpty else { return }
        let command = pkgs.count == 1
            ? project.effectivePM.updateOneCommand(pkgs[0])
            : project.effectivePM.updateManyCommand(pkgs)
        let title = pkgs.count == 1 ? "Updating \(pkgs[0])" : "Updating \(pkgs.count) packages"
        let newSession = CommandSession(title: title, subtitle: project.name)
        session = newSession
        newSession.start(path: project.path, command: command)
    }

    private func loadIfNeeded() async {
        guard !loadedOnce else { return }
        // Reuse a prior result if we've checked this project before, so reopening
        // the tab is instant instead of re-running the ~3s outdated check.
        if let hit = DependencyChecker.cached(for: project.path) {
            apply(hit)
            loading = false
            loadedOnce = true
            return
        }
        await reload()
    }

    /// `force` re-runs the network check; the re-check button and post-update
    /// refresh pass `true`, the initial load relies on the cache.
    private func reload(force: Bool = true) async {
        loading = true
        errorMessage = nil
        let result = await DependencyChecker.checkCached(
            path: project.path, pm: project.effectivePM, force: force
        )
        apply(result)
        loading = false
        loadedOnce = true
    }

    private func apply(_ result: DependencyCheckResult) {
        switch result {
        case .success(let found):
            deps = found
            selected = selected.intersection(Set(found.map { $0.id }))
        case .failure(let message):
            errorMessage = message
            deps = []
        }
    }
}

// MARK: - Severity legend

private struct SeverityLegend: View {
    let deps: [OutdatedDependency]

    var body: some View {
        HStack(spacing: 6) {
            chip(.major, deps.filter { $0.kind == .major }.count)
            chip(.minor, deps.filter { $0.kind == .minor }.count)
            chip(.patch, deps.filter { $0.kind == .patch }.count)
        }
    }

    @ViewBuilder
    private func chip(_ kind: UpdateKind, _ count: Int) -> some View {
        if count > 0 {
            HStack(spacing: 4) {
                Circle().fill(kind.color).frame(width: 7, height: 7)
                Text("\(count)").font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }
}

// MARK: - Row

private struct DependencyRow: View {
    let dep: OutdatedDependency
    let isSelected: Bool
    let onToggle: () -> Void
    let onUpdate: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 14))
                .foregroundStyle(isSelected ? Theme.accent : Theme.textTertiary)
                .frame(width: 18)
                .contentShape(Rectangle())
                .onTapGesture(perform: onToggle)

            HStack(spacing: 7) {
                Text(dep.name)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1).truncationMode(.middle)
                if dep.isDev {
                    Text("dev").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.info)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(Theme.info.opacity(0.14), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(dep.current.isEmpty ? "—" : dep.current)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 96, alignment: .trailing)

            Image(systemName: "arrow.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
                .frame(width: 18)

            Text(dep.latest)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.running)
                .frame(width: 96, alignment: .leading)

            UpdateBadge(kind: dep.kind)
                .frame(width: 76, alignment: .center)

            Button(action: onUpdate) {
                Text("Update")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(hovering ? Color(hex: 0x0D0910) : Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background {
                        let shape = Capsule()
                        if hovering { shape.fill(Theme.accent) }
                        else { shape.fill(Theme.accent.opacity(0.14)).overlay(shape.strokeBorder(Theme.accent.opacity(0.3), lineWidth: 1)) }
                    }
            }
            .buttonStyle(.plain)
            .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 11)
        .background(hovering ? Theme.fillHover : .clear)
        .onHover { hovering = $0 }
    }
}

private struct UpdateBadge: View {
    let kind: UpdateKind

    var body: some View {
        Text(kind.label)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(kind.color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(kind.color.opacity(0.16), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

extension UpdateKind {
    var color: Color {
        switch self {
        case .patch: return Theme.running
        case .minor: return Theme.warn
        case .major: return Theme.error
        case .unknown: return Theme.idle
        }
    }
}

// MARK: - Update sheet

private struct UpdateSheet: View {
    @ObservedObject var session: CommandSession
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                StatePill(state: session.state)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(session.subtitle)
                        .font(.system(size: 11)).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            Divider().overlay(Theme.stroke)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1.5) {
                        ForEach(session.lines) { line in
                            Text(ConsoleHighlight.attributed(line, accent: Theme.accent))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(line.kind.color)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.seq)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(14)
                }
                .onChange(of: session.lines.count) { _, _ in
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
            .background(Color.black.opacity(0.25))

            Divider().overlay(Theme.stroke)
            HStack {
                if session.isRunning {
                    ProgressView().controlSize(.small).tint(Theme.accent)
                    Text("Working…")
                        .font(.system(size: 11.5)).foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if session.isRunning {
                    Button("Cancel") { session.cancel() }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.error)
                } else {
                    Button("Done", action: onClose)
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.running)
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
        }
        .frame(width: 580, height: 440)
        .background(.ultraThinMaterial)
        .background(Color(hex: 0x14101A))
    }
}
