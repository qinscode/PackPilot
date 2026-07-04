import SwiftUI
import AppKit

// MARK: - Color hex helper

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    /// Pack the sRGB components into a `0xRRGGBB` integer for persistence.
    func toHexRGB() -> UInt32 {
        let ns = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let r = UInt32((min(max(ns.redComponent, 0), 1) * 255).rounded())
        let g = UInt32((min(max(ns.greenComponent, 0), 1) * 255).rounded())
        let b = UInt32((min(max(ns.blueComponent, 0), 1) * 255).rounded())
        return (r << 16) | (g << 8) | b
    }

    /// A color that resolves per the view's effective appearance at draw time, so
    /// a single token adapts to light/dark without threading `colorScheme` through
    /// every view. Backed by a dynamic `NSColor` provider.
    static func dynamic(light: Color, dark: Color) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(dark) : NSColor(light)
        })
    }
}

// MARK: - Design tokens

enum Theme {
    // Text — dark values keep the original look; light values are dark ink on the
    // light glass. Resolved per effective appearance (see `Color.dynamic`).
    static let textPrimary = Color.dynamic(light: .black.opacity(0.88), dark: .white.opacity(0.95))
    static let textSecondary = Color.dynamic(light: .black.opacity(0.55), dark: .white.opacity(0.62))
    static let textTertiary = Color.dynamic(light: .black.opacity(0.40), dark: .white.opacity(0.38))

    // Brand / accent (light green, matching the {…} logo). In light mode the green
    // is pushed darker and more saturated so text, icons and thin borders read on a
    // bright surface (a pale mint just disappears there).
    static let accent = Color.dynamic(light: Color(hex: 0x0F7A38), dark: Color(hex: 0x86E3A6))
    static let accentStrong = Color.dynamic(light: Color(hex: 0x0A6630), dark: Color(hex: 0x55CB89))

    // Semantic status colors
    static let running = Color.dynamic(light: Color(hex: 0x1F9E5E), dark: Color(hex: 0x7DEAB0))
    static let idle = Color(hex: 0x8B92A0)
    static let error = Color.dynamic(light: Color(hex: 0xE23D5B), dark: Color(hex: 0xFB7185))
    static let info = Color.dynamic(light: Color(hex: 0x4C63D8), dark: Color(hex: 0xA8B4FF))
    static let warn = Color.dynamic(light: Color(hex: 0xC98A12), dark: Color(hex: 0xFBD074))

    // Surfaces — white overlays on dark, black overlays on light.
    static let stroke = Color.dynamic(light: .black.opacity(0.12), dark: .white.opacity(0.10))
    static let strokeStrong = Color.dynamic(light: .black.opacity(0.18), dark: .white.opacity(0.18))
    static let fillSubtle = Color.dynamic(light: .black.opacity(0.045), dark: .white.opacity(0.04))
    static let fillHover = Color.dynamic(light: .black.opacity(0.075), dark: .white.opacity(0.07))
    static let fillSelected = Color.dynamic(light: .black.opacity(0.11), dark: .white.opacity(0.12))

    // Radii / spacing
    static let radius: CGFloat = 14
    static let radiusSmall: CGFloat = 10

    /// Console syntax-highlight palette. Pattern-based tints for lines without ANSI
    /// (log levels, paths, strings, numbers), plus the 8 ANSI colors tuned to read
    /// on the dark translucent console rather than raw VGA values.
    enum Syntax {
        static let level = error                 // ERROR / FATAL
        static let warn = Theme.warn             // WARN
        static let info = Color(hex: 0x9DC7FF)   // INFO / READY
        static let success = Color(hex: 0x86E5B0)// SUCCESS / DONE / ✓
        static let muted = Color.white.opacity(0.34) // DEBUG / TRACE / timestamps
        static let string = Color(hex: 0xF3C49A) // "quoted" / 'quoted'
        static let number = Color(hex: 0xC9A6F0) // 200ms, 1.4mb, 42%
        static let path = Color(hex: 0x8FE3D0)   // src/app.ts:12

        /// ANSI base colors (codes 30–37), warm-muted for the glass console.
        static let ansi: [Color] = [
            Color(hex: 0x6B7280), // black  → grey (pure black is invisible here)
            Color(hex: 0xFB7185), // red
            Color(hex: 0x7DEAB0), // green
            Color(hex: 0xFBD074), // yellow
            Color(hex: 0xA8B4FF), // blue
            Color(hex: 0xE9A6E0), // magenta
            Color(hex: 0x7FE0D8), // cyan
            Color(hex: 0xE7E3EA), // white
        ]

        /// ANSI bright colors (codes 90–97).
        static let ansiBright: [Color] = [
            Color(hex: 0x9AA3B2), // bright black (grey)
            Color(hex: 0xFF93A4), // bright red
            Color(hex: 0x9DF2C4), // bright green
            Color(hex: 0xFFE08F), // bright yellow
            Color(hex: 0xC2CBFF), // bright blue
            Color(hex: 0xF6C0EF), // bright magenta
            Color(hex: 0xA0EFE8), // bright cyan
            Color(hex: 0xFFFFFF), // bright white
        ]
    }
}

extension AppearanceMode {
    /// SwiftUI equivalent for `.preferredColorScheme` — the reliable way to force a
    /// WindowGroup's appearance (NSApp.appearance alone doesn't re-resolve SwiftUI
    /// content). `nil` follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

// MARK: - Glass surface modifier

struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = Theme.radius
    var fill: Color = Theme.fillSubtle
    var strokeColor: Color = Theme.stroke
    var material: Material? = .ultraThinMaterial

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return content
            .background {
                ZStack {
                    if let material { shape.fill(material) }
                    shape.fill(fill)
                }
            }
            .overlay(shape.strokeBorder(strokeColor, lineWidth: 1))
            .clipShape(shape)
    }
}

extension View {
    func glass(cornerRadius: CGFloat = Theme.radius,
               fill: Color = Theme.fillSubtle,
               stroke: Color = Theme.stroke,
               material: Material? = .ultraThinMaterial) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, fill: fill, strokeColor: stroke, material: material))
    }
}

// MARK: - Ambient background

struct AppBackground: View {
    @EnvironmentObject private var settings: SettingsStore

    private struct GlowGeometry {
        let center: UnitPoint
        let endRadius: CGFloat
        let alpha: Double
    }

    /// Fixed position/size/intensity per glow; only the tint and visibility are
    /// user-configurable (see `SettingsStore.glows`).
    private let geometry: [GlowGeometry] = [
        GlowGeometry(center: .topLeading, endRadius: 560, alpha: 0.50),
        GlowGeometry(center: .bottomLeading, endRadius: 600, alpha: 0.45),
        GlowGeometry(center: UnitPoint(x: 0.08, y: 0.5), endRadius: 480, alpha: 0.34),
    ]

    var body: some View {
        ZStack {
            // Translucent base so the behind-window blur (desktop) shows through.
            // Near-black in dark mode; a soft off-white in light mode.
            Color.dynamic(light: Color(hex: 0xFCFDFB), dark: Color(hex: 0x0A0F0C))
                .opacity(settings.backgroundOpacity)
                .ignoresSafeArea()

            ForEach(geometry.indices, id: \.self) { index in
                if index < settings.glows.count, settings.glows[index].enabled {
                    RadialGradient(
                        colors: [Color(hex: settings.glows[index].colorHex).opacity(geometry[index].alpha), .clear],
                        center: geometry[index].center, startRadius: 8, endRadius: geometry[index].endRadius
                    )
                    .ignoresSafeArea()
                }
            }

            LinearGradient(
                colors: [.clear, Color.dynamic(light: .black.opacity(0.015), dark: .black.opacity(0.30))],
                startPoint: .top, endPoint: .bottom
            ).ignoresSafeArea()
        }
    }
}
