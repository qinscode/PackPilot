import Foundation

/// Recursively discovers runnable packages and detects their package manager.
enum PackageScanner {
    private static let skipDirs: Set<String> = [
        "node_modules", ".git", "dist", "build", ".next", "out", "coverage",
        ".turbo", ".cache", ".vercel", ".output", "target", ".svelte-kit", "tmp"
    ]

    private static let preferredOrder = [
        "dev", "start", "serve", "develop", "watch",
        "build", "preview", "test", "lint", "typecheck", "check", "format"
    ]

    /// Scan a monorepo root, returning every package.json that has scripts.
    static func scan(root: URL) -> [NpmProject] {
        let group = root.lastPathComponent
        var results: [NpmProject] = []
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey]
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else { return [] }

        for case let url as URL in enumerator {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isDir {
                if skipDirs.contains(url.lastPathComponent) {
                    enumerator.skipDescendants()
                }
                continue
            }
            if url.lastPathComponent == "package.json" {
                if let project = parse(packageJSON: url, group: group, scanRoot: root) {
                    results.append(project)
                }
            }
        }
        return results
    }

    /// Parse a single manually-added package directory.
    static func parseSingle(dir: URL) -> NpmProject? {
        let packageJSON = dir.appendingPathComponent("package.json")
        return parse(packageJSON: packageJSON, group: "Added", scanRoot: nil)
    }

    // MARK: - Parsing

    private static func parse(packageJSON url: URL, group: String, scanRoot: URL?) -> NpmProject? {
        guard let data = try? Data(contentsOf: url),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }

        let dir = url.deletingLastPathComponent()
        let scriptsDict = (object["scripts"] as? [String: String]) ?? [:]
        let isRoot = scanRoot.map { dir.standardizedFileURL == $0.standardizedFileURL } ?? false

        // Skip packages with nothing to run (keeps the monorepo list focused),
        // but always keep the root in case it only defines workspace scripts.
        guard !scriptsDict.isEmpty || isRoot else { return nil }

        let name = (object["name"] as? String) ?? dir.lastPathComponent
        let scripts = orderedScripts(scriptsDict)
        let hint = pmHint(from: object["packageManager"] as? String)
        let detected = hint ?? detectPM(start: dir, stopAt: scanRoot) ?? .npm

        return NpmProject(
            path: dir.path,
            name: name,
            scripts: scripts,
            detectedPM: detected,
            overridePM: nil,
            groupName: group,
            isRoot: isRoot
        )
    }

    private static func orderedScripts(_ dict: [String: String]) -> [ScriptEntry] {
        dict.map { ScriptEntry(name: $0.key, command: $0.value) }
            .sorted { a, b in
                let ia = preferredOrder.firstIndex(of: a.name) ?? Int.max
                let ib = preferredOrder.firstIndex(of: b.name) ?? Int.max
                if ia != ib { return ia < ib }
                return a.name < b.name
            }
    }

    /// Parse a `"packageManager": "pnpm@9.1.0"` field, if present.
    private static func pmHint(from value: String?) -> PackageManagerKind? {
        guard let value else { return nil }
        let name = value.split(separator: "@").first.map(String.init) ?? value
        return PackageManagerKind(rawValue: name.lowercased())
    }

    /// Walk upward from the package directory to find a lockfile.
    private static func detectPM(start: URL, stopAt: URL?) -> PackageManagerKind? {
        let fm = FileManager.default
        var current = start.standardizedFileURL
        let stop = stopAt?.standardizedFileURL
        var hops = 0

        while true {
            for pm in [PackageManagerKind.bun, .pnpm, .yarn, .npm] {
                for lockfile in pm.lockfiles {
                    if fm.fileExists(atPath: current.appendingPathComponent(lockfile).path) {
                        return pm
                    }
                }
            }
            if let stop, current == stop { break }
            let parent = current.deletingLastPathComponent()
            if parent == current { break }                 // reached "/"
            if stop == nil && hops >= 4 { break }           // bound search for manual adds
            current = parent
            hops += 1
        }
        return nil
    }
}
