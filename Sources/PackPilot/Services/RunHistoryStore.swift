import Foundation
import SwiftUI

/// Records how each script gets used — launch counts and run durations — and
/// turns that history into Dashboard recommendations. Mirrors the other stores'
/// storage approach (a JSON file in Application Support), mutated on the main
/// actor and observed by the overview.
///
/// `ProcessManager` feeds it two events per run: `recordStart` when the user
/// launches a script, `recordEnd` when that run exits with its measured length.
@MainActor
final class RunHistoryStore: ObservableObject {
    static let shared = RunHistoryStore()

    /// Usage stats keyed by ProcessManager key ("<projectPath>::<script>").
    @Published private(set) var stats: [String: RunStat] = [:]

    private let configURL: URL = AppSupport.directory().appendingPathComponent("run-history.json")

    init() { load() }

    // MARK: - Recording

    /// Note a fresh launch: bump the count and remember the current identity so a
    /// recommendation stays runnable even after a rescan.
    func recordStart(projectID: String, projectName: String, path: String,
                     script: String, pm: PackageManagerKind, at now: Date = Date()) {
        let key = ProcessManager.key(projectID, script)
        if var stat = stats[key] {
            stat.projectName = projectName
            stat.path = path
            stat.pmRaw = pm.rawValue
            stat.runCount += 1
            stat.lastRunAt = now
            stats[key] = stat
        } else {
            stats[key] = RunStat(
                key: key, projectID: projectID, projectName: projectName,
                path: path, script: script, pmRaw: pm.rawValue,
                runCount: 1, completedRuns: 0, totalDuration: 0,
                maxDuration: 0, lastRunAt: now
            )
        }
        persist()
    }

    /// Fold in a finished run's wall-clock duration (ignored if negative/unknown).
    func recordEnd(key: String, duration: TimeInterval) {
        guard var stat = stats[key], duration >= 0 else { return }
        stat.completedRuns += 1
        stat.totalDuration += duration
        stat.maxDuration = max(stat.maxDuration, duration)
        stats[key] = stat
        persist()
    }

    // MARK: - Queries

    /// Top scripts worth surfacing, best first, skipping anything already listed
    /// under "Running now" (`excluding`) so the two sections never duplicate.
    func recommendations(excluding runningKeys: Set<String>, limit: Int) -> [RunStat] {
        stats.values
            .filter { $0.isRecommendable && !runningKeys.contains($0.key) }
            .sorted {
                $0.recommendationScore != $1.recommendationScore
                    ? $0.recommendationScore > $1.recommendationScore
                    : $0.lastRunAt > $1.lastRunAt
            }
            .prefix(limit)
            .map { $0 }
    }

    /// Forget a single script's history (used by the "dismiss" affordance).
    func forget(_ key: String) {
        guard stats[key] != nil else { return }
        stats[key] = nil
        persist()
    }

    func clearAll() {
        guard !stats.isEmpty else { return }
        stats.removeAll()
        persist()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: configURL),
              let saved = try? JSONDecoder().decode([RunStat].self, from: data)
        else { return }
        stats = Dictionary(uniqueKeysWithValues: saved.map { ($0.key, $0) })
    }

    private func persist() {
        // stored as an array so the file stays diff-friendly and order-stable
        let sorted = stats.values.sorted { $0.key < $1.key }
        if let data = try? JSONEncoder().encode(sorted) {
            try? data.write(to: configURL, options: .atomic)
        }
    }
}
