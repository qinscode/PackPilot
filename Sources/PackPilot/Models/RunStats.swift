import Foundation

/// Aggregate usage stats for one launchable script, keyed by the `ProcessManager`
/// key (`"<projectPath>::<script>"`). This is what drives the Dashboard's
/// "Recommended" section: scripts you launch often, or that tend to run for a
/// long time, bubble up as one-click suggestions.
///
/// Enough of the originating project is denormalised here (name, path, manager)
/// so a recommendation can be rendered — and matched back to a live project —
/// without the history store depending on `ProjectStore`.
struct RunStat: Codable, Identifiable, Sendable {
    let key: String            // ProcessManager key: "<projectPath>::<script>"
    let projectID: String      // == project path
    var projectName: String
    var path: String
    var script: String
    var pmRaw: String          // PackageManagerKind.rawValue

    var runCount: Int          // times the user launched it
    var completedRuns: Int     // launches that have since ended (measured duration)
    var totalDuration: Double  // accumulated wall-clock seconds across completed runs
    var maxDuration: Double    // longest single completed run, seconds
    var lastRunAt: Date

    var id: String { key }

    var pm: PackageManagerKind { PackageManagerKind(rawValue: pmRaw) ?? .npm }

    /// Mean length of a completed run, in seconds (0 until the first one ends).
    var averageDuration: Double {
        completedRuns > 0 ? totalDuration / Double(completedRuns) : 0
    }
}

// MARK: - Recommendation scoring

extension RunStat {
    /// A script earns a spot in the recommendations when the user has leaned on
    /// it: launched it repeatedly, or run it long enough that a quick relaunch
    /// saves real friction. Tunables live here so the rule stays in one place.
    enum Recommend {
        /// Launch count at or above which frequency alone qualifies a script.
        static let frequentRuns = 3
        /// Average run length (seconds) at or above which duration alone qualifies.
        static let longRunSeconds: Double = 60
    }

    var isFrequent: Bool { runCount >= Recommend.frequentRuns }
    var isLongRunning: Bool { averageDuration >= Recommend.longRunSeconds || maxDuration >= Recommend.longRunSeconds }

    /// Whether this script is worth surfacing as a recommendation at all.
    var isRecommendable: Bool { isFrequent || isLongRunning }

    /// Ranking score — higher sorts first. Frequency and typical duration each
    /// contribute on a log scale so one very chatty or one very long-lived script
    /// can't completely crowd everything else out.
    var recommendationScore: Double {
        let frequency = log2(Double(max(runCount, 1)) + 1)
        let duration = log2(max(averageDuration, 1) + 1) / 4
        return frequency + duration
    }
}
