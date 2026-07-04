import Foundation
import SwiftUI

/// A sidebar grouping: one monorepo root (or the "Added" bucket).
struct ProjectGroup: Identifiable {
    var id: String { name }
    let name: String
    let projects: [NpmProject]
}

private struct PersistedConfig: Codable {
    var scanRoots: [String] = []
    var manualPaths: [String] = []
    var overrides: [String: String] = [:]   // projectPath -> PackageManagerKind.rawValue
    var hiddenPaths: [String]? = nil          // added later; optional so older files decode
}

/// Holds discovered packages, the configured monorepo roots, and per-package
/// manager overrides. Persists to Application Support and rescans on change.
@MainActor
final class ProjectStore: ObservableObject {
    static let shared = ProjectStore()

    @Published private(set) var projects: [NpmProject] = []
    @Published private(set) var isScanning = false
    @Published private(set) var scanRoots: [String] = []
    @Published private(set) var manualPaths: [String] = []
    @Published private(set) var hiddenPaths: Set<String> = []

    private var overrides: [String: String] = [:]

    private let configURL: URL = AppSupport.directory().appendingPathComponent("config.json")

    init() {
        load()
        reload()
    }

    // MARK: - Queries

    func project(id: String) -> NpmProject? {
        projects.first { $0.id == id }
    }

    /// Projects the user hasn't hidden.
    var visibleProjects: [NpmProject] {
        projects.filter { !hiddenPaths.contains($0.path) }
    }

    /// Currently-discovered projects that are hidden (shown in Settings).
    var hiddenProjects: [NpmProject] {
        projects.filter { hiddenPaths.contains($0.path) }
    }

    func isHidden(_ path: String) -> Bool { hiddenPaths.contains(path) }

    /// Visible packages grouped by monorepo root, preserving first-seen order.
    var groups: [ProjectGroup] {
        var order: [String] = []
        var buckets: [String: [NpmProject]] = [:]
        for project in visibleProjects {
            if buckets[project.groupName] == nil { order.append(project.groupName) }
            buckets[project.groupName, default: []].append(project)
        }
        return order.map { ProjectGroup(name: $0, projects: buckets[$0] ?? []) }
    }

    // MARK: - Mutations

    func addScanRoot(_ url: URL) {
        let path = url.path
        guard !scanRoots.contains(path) else { return }
        scanRoots.append(path)
        persist()
        reload()
    }

    func addManual(_ url: URL) {
        let path = url.path
        guard !manualPaths.contains(path) else { return }
        manualPaths.append(path)
        persist()
        reload()
    }

    func removeScanRoot(_ path: String) {
        scanRoots.removeAll { $0 == path }
        persist()
        reload()
    }

    func removeManual(_ path: String) {
        manualPaths.removeAll { $0 == path }
        persist()
        reload()
    }

    func hide(_ project: NpmProject) {
        hiddenPaths.insert(project.path)
        persist()
    }

    func unhide(_ path: String) {
        hiddenPaths.remove(path)
        persist()
    }

    func setOverride(_ project: NpmProject, pm: PackageManagerKind?) {
        overrides[project.id] = pm?.rawValue
        if let index = projects.firstIndex(where: { $0.id == project.id }) {
            projects[index].overridePM = pm
        }
        persist()
    }

    // MARK: - Scanning

    func reload() {
        isScanning = true
        let roots = scanRoots
        let manuals = manualPaths
        let currentOverrides = overrides

        Task.detached(priority: .userInitiated) {
            var found: [NpmProject] = []
            for root in roots {
                found += PackageScanner.scan(root: URL(fileURLWithPath: root))
            }
            for manual in manuals {
                if let project = PackageScanner.parseSingle(dir: URL(fileURLWithPath: manual)) {
                    found.append(project)
                }
            }

            var seen = Set<String>()
            var unique: [NpmProject] = []
            for project in found where !seen.contains(project.path) {
                seen.insert(project.path)
                var copy = project
                if let raw = currentOverrides[project.id],
                   let pm = PackageManagerKind(rawValue: raw) {
                    copy.overridePM = pm
                }
                unique.append(copy)
            }

            let result = unique
            await MainActor.run {
                self.projects = result
                self.isScanning = false
            }
        }
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: configURL),
              let config = try? JSONDecoder().decode(PersistedConfig.self, from: data)
        else { return }
        scanRoots = config.scanRoots
        manualPaths = config.manualPaths
        overrides = config.overrides
        hiddenPaths = Set(config.hiddenPaths ?? [])
    }

    private func persist() {
        let config = PersistedConfig(
            scanRoots: scanRoots, manualPaths: manualPaths,
            overrides: overrides, hiddenPaths: Array(hiddenPaths)
        )
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }
}
