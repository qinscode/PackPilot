import Foundation

/// Resolves PackPilot's Application Support directory, creating it on first use and
/// migrating the pre-rename `PUI/` folder across once so existing scan roots and
/// settings survive the rename. The move is idempotent: whichever store touches the
/// directory first performs it; the rest find the new folder already in place.
enum AppSupport {
    /// Legacy folder name used before the app was renamed to PackPilot.
    private static let legacyFolderName = "PUI"
    private static let folderName = "PackPilot"

    static func directory() -> URL {
        let support = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let base = support.appendingPathComponent(folderName, isDirectory: true)
        migrateLegacyIfNeeded(into: base, from: support.appendingPathComponent(legacyFolderName, isDirectory: true))
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static func migrateLegacyIfNeeded(into base: URL, from legacy: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacy.path),
              !fm.fileExists(atPath: base.path) else { return }
        try? fm.moveItem(at: legacy, to: base)
    }
}
