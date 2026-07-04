import Foundation

/// Outcome of an outdated check: a parsed list, or a human-readable message.
enum DependencyCheckResult: Sendable {
    case success([OutdatedDependency])
    case failure(String)
}

/// Runs the package manager's "outdated" report and parses it into a uniform
/// list, tolerating the differing JSON shapes of npm/pnpm vs yarn.
enum DependencyChecker {

    /// Last result per project path. The underlying `<pm> outdated` call is a
    /// ~3s network round-trip, so we cache it: reopening the Dependencies tab
    /// (which re-creates the view and re-runs its `.task`) hits the cache
    /// instead of re-paying that cost. An explicit re-check passes `force`.
    @MainActor private static var cache: [String: DependencyCheckResult] = [:]

    @MainActor static func cached(for path: String) -> DependencyCheckResult? { cache[path] }

    /// Cached entry point used by the UI. `force` bypasses (and refreshes) the cache.
    @MainActor
    static func checkCached(path: String, pm: PackageManagerKind, force: Bool) async -> DependencyCheckResult {
        if !force, let hit = cache[path] { return hit }
        let result = await check(path: path, pm: pm)
        cache[path] = result
        return result
    }

    static func check(path: String, pm: PackageManagerKind) async -> DependencyCheckResult {
        let (_, raw) = await runShell(path: path, command: pm.outdatedCommand)
        let output = ANSI.strip(raw)

        if let deps = parseObject(output) { return .success(sorted(deps)) }
        if pm == .yarn, let deps = parseYarn(output) { return .success(sorted(deps)) }

        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .success([]) }   // nothing outdated

        let tail = trimmed.split(separator: "\n").suffix(4).joined(separator: "\n")
        return .failure(tail.isEmpty ? "Could not read outdated information." : tail)
    }

    // MARK: - Parsing

    /// npm (`--json`) and pnpm (`--format json`) both emit one object keyed by
    /// package name.
    private static func parseObject(_ output: String) -> [OutdatedDependency]? {
        guard let start = output.firstIndex(of: "{") else { return nil }
        let json = String(output[start...])
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return nil }

        var result: [OutdatedDependency] = []
        for (name, value) in object {
            guard let entry = value as? [String: Any] else { continue }
            let latest = (entry["latest"] as? String) ?? ""
            guard !latest.isEmpty else { continue }
            let current = (entry["current"] as? String) ?? ""
            let wanted = (entry["wanted"] as? String) ?? latest
            let depType = (entry["dependencyType"] as? String) ?? (entry["type"] as? String) ?? ""
            let isDev = depType.lowercased().contains("dev")
            result.append(OutdatedDependency(
                name: name, current: current, wanted: wanted, latest: latest,
                kind: UpdateKind(from: current.isEmpty ? wanted : current, to: latest),
                isDev: isDev
            ))
        }
        return result
    }

    /// yarn classic emits newline-delimited JSON; the "table" record holds rows.
    private static func parseYarn(_ output: String) -> [OutdatedDependency]? {
        var rows: [OutdatedDependency] = []
        var sawTable = false
        for line in output.split(separator: "\n") {
            guard let data = line.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  (object["type"] as? String) == "table",
                  let dataObject = object["data"] as? [String: Any],
                  let head = dataObject["head"] as? [String],
                  let body = dataObject["body"] as? [[String]]
            else { continue }

            sawTable = true
            let iName = head.firstIndex(of: "Package") ?? 0
            let iCurrent = head.firstIndex(of: "Current") ?? 1
            let iLatest = head.firstIndex(of: "Latest") ?? 3
            let iType = head.firstIndex(of: "Package Type")

            for row in body where row.count > max(iName, iCurrent, iLatest) {
                let isDev = iType.map { row.count > $0 && row[$0].lowercased().contains("dev") } ?? false
                rows.append(OutdatedDependency(
                    name: row[iName], current: row[iCurrent], wanted: row[iCurrent], latest: row[iLatest],
                    kind: UpdateKind(from: row[iCurrent], to: row[iLatest]), isDev: isDev
                ))
            }
        }
        return sawTable ? rows : nil
    }

    private static func sorted(_ deps: [OutdatedDependency]) -> [OutdatedDependency] {
        deps.sorted { a, b in
            a.kind.rawValue != b.kind.rawValue ? a.kind.rawValue > b.kind.rawValue : a.name < b.name
        }
    }

    // MARK: - Shell

    private static func runShell(path: String, command: String) async -> (Int32, String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-lc", "cd \(path.shellQuoted) && \(command)"]
                process.environment = ShellEnvironment.shared.runEnvironment()
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: (127, "launch failed: \(error.localizedDescription)"))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}
