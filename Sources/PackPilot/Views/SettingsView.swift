import SwiftUI

/// In-app preferences, styled to match the rest of the app rather than the
/// default macOS settings window. Each control is bound to `SettingsStore`,
/// which persists on change.
struct SettingsView: View {
    @EnvironmentObject var settings: SettingsStore
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                header

                section("Console", "How live script output looks and behaves.",
                        icon: "terminal", tint: Theme.info) {
                    SettingsCard {
                        ToggleRow(
                            icon: "arrow.down.to.line",
                            title: "Auto-scroll by default",
                            subtitle: "Open consoles already following the latest line.",
                            isOn: $settings.autoscrollByDefault
                        )
                        rowDivider
                        ToggleRow(
                            icon: "eraser",
                            title: "Clear console on restart",
                            subtitle: "Wipe earlier output whenever a script restarts.",
                            isOn: $settings.clearConsoleOnRestart
                        )
                        rowDivider
                        StepperRow(
                            icon: "textformat.size",
                            title: "Font size",
                            subtitle: "Point size of the monospaced log text.",
                            value: $settings.consoleFontSize,
                            range: 9...18, step: 1,
                            display: { "\(Int($0)) pt" }
                        )
                        rowDivider
                        StepperRow(
                            icon: "list.bullet.rectangle",
                            title: "Scrollback limit",
                            subtitle: "Lines kept per script before the oldest are trimmed.",
                            value: Binding(
                                get: { Double(settings.maxLogLines) },
                                set: { settings.maxLogLines = Int($0) }
                            ),
                            range: 500...20000, step: 500,
                            display: { "\(Int($0)) lines" }
                        )
                    }
                }

                section("Processes", "What happens when scripts stop or the app quits.",
                        icon: "powerplug.fill", tint: Theme.warn) {
                    SettingsCard {
                        ToggleRow(
                            icon: "stop.circle",
                            title: "Stop all processes on quit",
                            subtitle: "Kill every running script when PackPilot quits. Off leaves dev servers running in the background.",
                            isOn: $settings.terminateProcessesOnQuit
                        )
                        rowDivider
                        StepperRow(
                            icon: "stopwatch",
                            title: "Stop grace period",
                            subtitle: "Seconds to wait after Stop before force-killing the process tree.",
                            value: $settings.stopGraceSeconds,
                            range: 1...30, step: 1,
                            display: { "\(Int($0)) s" }
                        )
                        rowDivider
                        ToggleRow(
                            icon: "power",
                            title: "Confirm before quitting",
                            subtitle: "Ask for confirmation while scripts are still running.",
                            isOn: $settings.confirmQuitWithRunningTasks
                        )
                    }
                }

                section("Appearance", "Theme, window background tint, glow, and transparency.",
                        icon: "paintbrush.fill", tint: Theme.accent) {
                    SettingsCard {
                        AppearanceRow(selection: $settings.appearance)
                        rowDivider
                        SliderRow(
                            icon: "circle.lefthalf.filled",
                            title: "Background opacity",
                            subtitle: "Lower lets more of the desktop blur show through.",
                            value: $settings.backgroundOpacity,
                            range: 0...0.9,
                            display: { "\(Int(($0 * 100).rounded()))%" }
                        )
                        ForEach(settings.glows.indices, id: \.self) { index in
                            rowDivider
                            GlowRow(index: index)
                        }
                    }
                }

                section("Menu bar & Dock", "Where PackPilot appears outside its window.",
                        icon: "menubar.rectangle", tint: Theme.info) {
                    SettingsCard {
                        ToggleRow(
                            icon: "dock.rectangle",
                            title: "Show Dock icon",
                            subtitle: "Off keeps PackPilot menu-bar-only, hiding it from the Dock and app switcher.",
                            isOn: $settings.showDockIcon
                        )
                        rowDivider
                        ToggleRow(
                            icon: "menubar.arrow.up.rectangle",
                            title: "Show menu bar icon",
                            subtitle: "The honeycomb icon in the system menu bar for quick access and status.",
                            isOn: $settings.showStatusBarIcon
                        )
                        rowDivider
                        ToggleRow(
                            icon: "powersleep",
                            title: "Run in background",
                            subtitle: "Closing the window hides PackPilot instead of quitting, so scripts keep running. Reopen from the Dock or menu bar icon.",
                            isOn: $settings.runInBackground
                        )
                    }
                }

                section("Hidden packages",
                        "Packages hidden from the sidebar via right-click. Unhide to bring them back.",
                        icon: "eye.slash.fill", tint: Theme.idle) {
                    SettingsCard {
                        if store.hiddenProjects.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.textTertiary)
                                Text("Nothing hidden.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(Theme.textTertiary)
                                Spacer()
                            }
                            .padding(.vertical, 16)
                        } else {
                            ForEach(Array(store.hiddenProjects.enumerated()), id: \.element.id) { index, project in
                                if index > 0 { rowDivider }
                                HiddenPackageRow(project: project) { store.unhide(project.path) }
                            }
                        }
                    }
                }

                footer
            }
            .padding(.horizontal, 32)
            .padding(.top, 34)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentMargins(.all, EdgeInsets(top: 16, leading: 0, bottom: 16, trailing: 8),
                        for: .scrollIndicators)
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Settings")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.textPrimary)
            Text("Tune how PackPilot runs your scripts and shows their output.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private var footer: some View {
        HStack(spacing: 9) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
            Text("Changes are saved automatically.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
            Spacer()
            ResetButton { settings.resetToDefaults() }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func section<Content: View>(
        _ title: String, _ subtitle: String, icon: String, tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 30, height: 30)
                    .background(tint.opacity(0.14),
                                in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            content()
        }
    }

    private var rowDivider: some View {
        Divider().overlay(Theme.stroke).padding(.leading, 44)
    }
}

// MARK: - Card & rows

private struct SettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 16)
            .glass(cornerRadius: 16)
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}

/// Shared leading-icon + title/subtitle + trailing-control layout for one row.
private struct SettingRowLayout<Trailing: View>: View {
    let icon: String
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.vertical, 13)
    }
}

private struct ToggleRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        SettingRowLayout(icon: icon, title: title, subtitle: subtitle) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Theme.accent)
        }
    }
}

private struct AppearanceRow: View {
    @Binding var selection: AppearanceMode

    var body: some View {
        SettingRowLayout(
            icon: "circle.righthalf.filled",
            title: "Theme",
            subtitle: "Follow the system, or force light/dark for windows and the menu-bar popover."
        ) {
            Picker("", selection: $selection) {
                ForEach(AppearanceMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}

private struct StepperRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let display: (Double) -> String

    var body: some View {
        SettingRowLayout(icon: icon, title: title, subtitle: subtitle) {
            HStack(spacing: 10) {
                Text(display(value))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .frame(minWidth: 78, alignment: .trailing)
                Stepper("", value: $value, in: range, step: step)
                    .labelsHidden()
            }
        }
    }
}

private struct SliderRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let display: (Double) -> String

    var body: some View {
        SettingRowLayout(icon: icon, title: title, subtitle: subtitle) {
            HStack(spacing: 12) {
                Slider(value: $value, in: range)
                    .frame(width: 128)
                    .tint(Theme.accent)
                Text(display(value))
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
    }
}

private struct GlowRow: View {
    @EnvironmentObject var settings: SettingsStore
    let index: Int

    private static let names = ["Top-left glow", "Bottom-left glow", "Side glow"]
    private static let blurbs = [
        "Warm highlight in the upper-left corner.",
        "Cool highlight in the lower-left corner.",
        "Accent highlight along the left edge.",
    ]

    var body: some View {
        SettingRowLayout(
            icon: "sparkles",
            title: index < Self.names.count ? Self.names[index] : "Glow \(index + 1)",
            subtitle: index < Self.blurbs.count ? Self.blurbs[index] : ""
        ) {
            HStack(spacing: 12) {
                ColorPicker("", selection: colorBinding, supportsOpacity: false)
                    .labelsHidden()
                    .disabled(!settings.glows[index].enabled)
                    .opacity(settings.glows[index].enabled ? 1 : 0.35)
                Toggle("", isOn: $settings.glows[index].enabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Theme.accent)
            }
        }
    }

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Color(hex: settings.glows[index].colorHex) },
            set: { settings.glows[index].colorHex = $0.toHexRGB() }
        )
    }
}

private struct HiddenPackageRow: View {
    let project: NpmProject
    let onUnhide: () -> Void
    @State private var hovering = false

    var body: some View {
        SettingRowLayout(
            icon: project.isRoot ? "house.fill" : "shippingbox.fill",
            title: project.name,
            subtitle: project.displayPath
        ) {
            Button(action: onUnhide) {
                HStack(spacing: 5) {
                    Image(systemName: "eye").font(.system(size: 11, weight: .semibold))
                    Text("Unhide").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(hovering ? Theme.textPrimary : Theme.accent)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background {
                    let shape = Capsule()
                    shape.fill(hovering ? Theme.accent.opacity(0.16) : Theme.accent.opacity(0.10))
                        .overlay(shape.strokeBorder(Theme.accent.opacity(0.28), lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
        }
    }
}

private struct ResetButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .semibold))
                Text("Reset to defaults")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundStyle(hovering ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background {
                let shape = Capsule()
                shape.fill(hovering ? Theme.fillHover : Theme.fillSubtle)
                    .overlay(shape.strokeBorder(Theme.stroke, lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
