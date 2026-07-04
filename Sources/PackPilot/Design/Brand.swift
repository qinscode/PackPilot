import SwiftUI
import AppKit

/// The app's brand mark (`{…}`), loaded once from the module bundle. Used for the
/// sidebar header, the menu-bar item, and the Dock icon under `swift run` (the
/// packaged `.app` gets its icon from `AppIcon.icns`).
enum Brand {
    /// Full-colour logo with transparent corners. Falls back to an empty image so a
    /// missing resource never crashes the UI.
    static let logo: NSImage = {
        guard let url = Bundle.module.url(forResource: "AppLogo", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        return image
    }()

    /// Monochrome `{…}` glyph for the menu bar. Marked as a template so macOS tints
    /// it (black in a light bar, white in a dark bar) to match the other menu-bar
    /// items — unlike the full-colour `logo`, which carries its own dark square.
    static func menuBarIcon(height: CGFloat) -> NSImage {
        guard let url = Bundle.module.url(forResource: "MenuBarIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else {
            return NSImage(size: NSSize(width: 1, height: 1))
        }
        let aspect = image.size.width / max(image.size.height, 1)
        let sized = image.copy() as! NSImage
        sized.size = NSSize(width: height * aspect, height: height)
        sized.isTemplate = true
        return sized
    }

    /// SwiftUI-ready logo sized to `side`, keeping the rounded-square artwork crisp.
    static func logoView(side: CGFloat) -> some View {
        Image(nsImage: logo)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: side, height: side)
    }
}
