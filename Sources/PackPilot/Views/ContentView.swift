import SwiftUI

enum SidebarSelection: Hashable {
    case overview
    case settings
    case project(String)
}

struct ContentView: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var procs: ProcessManager
    @State private var selection: SidebarSelection = .overview

    var body: some View {
        ZStack {
            VisualEffectView(material: .hudWindow, blending: .behindWindow)
                .ignoresSafeArea()
            AppBackground()

            HStack(spacing: 0) {
                SidebarView(selection: $selection)
                    .frame(width: 286)

                DetailContainer(selection: $selection)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 1000, minHeight: 660)
        .background(WindowConfigurator())
        // Appearance is driven at the WindowGroup level from the Theme preference;
        // no hardcoded scheme here (it would fight System mode and force dark).
        .tint(Theme.accent)
    }
}

private struct DetailContainer: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var procs: ProcessManager
    @Binding var selection: SidebarSelection

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if !procs.tasks.isEmpty {
                LogConsoleView()
            }
        }
        .background {
            ZStack {
                // Thinned material so more of the desktop blur shows through.
                shape.fill(.ultraThinMaterial).opacity(0.45)
                // A thin tint over the blur — white in light mode, black in dark —
                // so the panel keeps its translucency (desktop shows through) while
                // reading white, not the muddy grey the old flat black overlay gave.
                shape.fill(Color.dynamic(light: .white.opacity(0.05), dark: .black.opacity(0.16)))
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.22), radius: 12, x: 0, y: 4)
        .padding(.leading, 10)
        .padding(.vertical, 10)
        .padding(.trailing, 10)
    }

    @ViewBuilder
    private var content: some View {
        switch selection {
        case .overview:
            OverviewView(selection: $selection)
        case .settings:
            SettingsView()
        case .project(let id):
            if let project = store.project(id: id) {
                ProjectDetailView(project: project)
                    .id(project.id)
            } else {
                MissingProjectView()
            }
        }
    }
}

private struct MissingProjectView: View {
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .font(.system(size: 30))
                .foregroundStyle(Theme.textTertiary)
            Text("Package not found")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
            Text("It may have moved or been removed. Try rescanning.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
