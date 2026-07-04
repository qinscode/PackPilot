import Foundation

/// A single runnable script entry from a package.json `scripts` block.
struct ScriptEntry: Identifiable, Hashable, Sendable {
    var id: String { name }
    let name: String
    let command: String
}

/// A discovered package (a directory containing a package.json with scripts).
struct NpmProject: Identifiable, Hashable, Sendable {
    var id: String { path }

    let path: String          // absolute directory path
    let name: String          // package.json "name", or directory name
    let scripts: [ScriptEntry]
    let detectedPM: PackageManagerKind
    var overridePM: PackageManagerKind?
    let groupName: String     // monorepo root folder name, or "Added"
    let isRoot: Bool          // true when this is the scanned root's own package.json

    var effectivePM: PackageManagerKind { overridePM ?? detectedPM }

    /// Home-abbreviated absolute path for display.
    var displayPath: String {
        let home = NSHomeDirectory()
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    /// Short path used in sidebar rows: the last one or two components.
    var shortPath: String {
        let parts = (path as NSString).pathComponents
        return parts.suffix(2).joined(separator: "/")
    }
}
