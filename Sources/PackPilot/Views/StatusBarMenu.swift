import SwiftUI
import AppKit

/// The menu-bar popover content. Lists running scripts with quick stop / restart
/// / open-link actions, styled to match the rest of the app.
struct StatusBarMenu: View {
    @EnvironmentObject private var procs: ProcessManager
    @EnvironmentObject private var console: ConsoleController
    let openApp: () -> Void
    let quit: () -> Void

    private var running: [RunningTask] { procs.runningTasks }

    var body: some View {
        VStack(spacing: 0) {
            header
            HairlineDivider()

            if running.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(spacing: 7) {
                        ForEach(running) { task in
                            StatusRunRow(task: task, openApp: openApp)
                        }
                    }
                    .padding(11)
                }
                .frame(maxHeight: 320)
            }

            HairlineDivider()
            footer
        }
        .frame(width: 320)
        // No background/clip/border here: the native NSMenu supplies the frosted
        // glass, rounded corners and drop shadow, and the hosting view opts into
        // its vibrancy (see StatusBarController.MenuItemHostingView) so this
        // content fuses into that glass rather than sitting on an opaque panel.
        // Appearance follows the app Theme preference (no forced colorScheme).
    }

    // MARK: - Pieces

    private var header: some View {
        ZStack {
            // Title centered across the full header width, independent of the
            // logo/chip widths on either side.
            Text("PackPilot")
                .font(.system(size: 15, weight: .bold))
                .tracking(-0.2)
                .foregroundStyle(Theme.textPrimary)

            HStack(spacing: 11) {
                // The logo art already carries its own rounded dark square — let it
                // stand as a single clean tile with a soft lift shadow, rather than
                // double-framing it inside another tinted well.
                Brand.logoView(side: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.22), radius: 3, y: 1)

                Spacer(minLength: 8)

                // Status pinned right so the header reads as a balanced lockup:
                // brand mark left, centered title, live state right.
                StatusChip(runningCount: running.count)
            }
        }
        .padding(.horizontal, 15)
        .padding(.top, 13)
        .padding(.bottom, 12)
    }

    private var emptyState: some View {
        VStack(spacing: 13) {
            SleepingMedallion()
            VStack(spacing: 4) {
                Text("Nothing running")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                Text("Launch a script from the app\nto control it from here.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.top, 26)
        .padding(.bottom, 28)
    }

    private var footer: some View {
        HStack(spacing: 9) {
            FooterButton(icon: "macwindow", title: "Open PackPilot",
                         style: .primary, action: openApp)
                .frame(maxWidth: .infinity)
            FooterButton(icon: "power", title: "Quit",
                         style: .destructive, action: quit)
        }
        .padding(11)
    }
}

// MARK: - Header status chip

/// Right-aligned state tag for the header. Neutral "Idle" when nothing runs; a
/// green, live-dotted "N running" when scripts are active.
private struct StatusChip: View {
    let runningCount: Int

    private var isRunning: Bool { runningCount > 0 }
    private var tint: Color { isRunning ? Theme.running : Theme.idle }

    var body: some View {
        HStack(spacing: 5) {
            StatusDot(color: tint, pulsing: isRunning)
            Text(isRunning ? "\(runningCount) running" : "Idle")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isRunning ? Theme.running : Theme.textSecondary)
        }
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 5)
        .background(
            Capsule().fill(isRunning ? Theme.running.opacity(0.13) : Theme.fillSubtle)
        )
        .overlay(
            Capsule().strokeBorder(isRunning ? Theme.running.opacity(0.28) : Theme.stroke, lineWidth: 1)
        )
    }
}

// MARK: - Divider

/// A hairline that fades at both ends, softer than a flat rule against the glass.
private struct HairlineDivider: View {
    var body: some View {
        LinearGradient(
            colors: [.clear, Theme.stroke, Theme.stroke, .clear],
            startPoint: .leading, endPoint: .trailing
        )
        .frame(height: 1)
    }
}

// MARK: - Empty-state medallion

/// A layered, softly-glowing "asleep" mark for the empty state — concentric rings
/// with a gently breathing halo so the resting state still feels alive.
private struct SleepingMedallion: View {
    @State private var breathe = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.accent.opacity(0.10))
                .frame(width: 62, height: 62)
                .scaleEffect(breathe ? 1.06 : 0.94)
                .opacity(breathe ? 0.7 : 1)
            Circle()
                .fill(Theme.fillSubtle)
                .frame(width: 46, height: 46)
                .overlay(Circle().strokeBorder(Theme.stroke, lineWidth: 1))
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) {
                breathe = true
            }
        }
    }
}

// MARK: - Rows

private struct StatusRunRow: View {
    @EnvironmentObject private var procs: ProcessManager
    @EnvironmentObject private var console: ConsoleController
    let task: RunningTask
    let openApp: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(color: Theme.running, pulsing: true)
            VStack(alignment: .leading, spacing: 2) {
                Text(task.script)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(task.projectName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let url = LinkScanner.preferredURL(in: task.logs, taskID: task.id) {
                MenuIconButton(symbol: "safari.fill", help: "Open in browser", tint: Theme.accent) {
                    NSWorkspace.shared.open(url)
                }
            }
            MenuIconButton(symbol: "arrow.clockwise", help: "Restart") {
                procs.restartByKey(task.id)
            }
            MenuIconButton(symbol: "stop.fill", help: "Stop", tint: Theme.error) {
                procs.stop(task.projectID, script: task.script)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(hovering ? Theme.fillHover : Theme.fillSubtle)
        )
        .overlay(alignment: .leading) {
            // A subtle running accent bar that brightens on hover.
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Theme.running.opacity(hovering ? 0.9 : 0.55))
                .frame(width: 3, height: hovering ? 26 : 20)
                .padding(.leading, 3)
                .animation(.easeOut(duration: 0.18), value: hovering)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(hovering ? Theme.strokeStrong : Theme.stroke, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            console.focus(task.id)
            openApp()
        }
        .onHover { hovering = $0 }
    }
}

// MARK: - Footer button

private struct FooterButton: View {
    enum Style { case primary, destructive }

    let icon: String
    let title: String
    var style: Style = .primary
    let action: () -> Void
    @State private var hovering = false

    private var tint: Color {
        switch style {
        case .primary: return Theme.accent
        case .destructive: return Theme.error
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 11.5, weight: .semibold))
            Text(title).font(.system(size: 12, weight: .semibold))
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
        .frame(maxWidth: style == .primary ? .infinity : nil)
        .background {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            shape.fill(fill)
                .overlay(shape.strokeBorder(border, lineWidth: 1))
        }
        // A tap gesture instead of Button: NSMenu tracking swallows SwiftUI
        // Button's mouseUp, so clicks in the popover can silently no-op.
        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .onTapGesture { action() }
        .onHover { hovering = $0 }
    }

    private var foreground: Color {
        switch style {
        case .primary:
            return Theme.accent
        case .destructive:
            return hovering ? Theme.error : Theme.textSecondary
        }
    }

    private var fill: Color {
        switch style {
        case .primary:
            return Theme.accent.opacity(hovering ? 0.20 : 0.13)
        case .destructive:
            return hovering ? Theme.error.opacity(0.13) : Theme.fillSubtle
        }
    }

    private var border: Color {
        switch style {
        case .primary:
            return Theme.accent.opacity(hovering ? 0.45 : 0.30)
        case .destructive:
            return hovering ? Theme.error.opacity(0.35) : Theme.stroke
        }
    }
}

/// Popup-local icon button using a tap gesture (reliable inside NSMenu tracking,
/// unlike the shared `IconButton`, which wraps a SwiftUI `Button`).
private struct MenuIconButton: View {
    let symbol: String
    var help: String = ""
    var tint: Color = Theme.textSecondary
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(hovering ? Theme.textPrimary : tint)
            .frame(width: 28, height: 28)
            .background(hovering ? Theme.fillHover : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { hovering = $0 }
            .help(help)
    }
}
