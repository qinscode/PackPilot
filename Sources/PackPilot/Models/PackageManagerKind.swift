import Foundation

/// A supported JavaScript package manager. The launch command differs per
/// manager, and each is detected from its lockfile (which in a monorepo often
/// lives at the workspace root, not next to the package).
enum PackageManagerKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case npm
    case yarn
    case pnpm
    case bun

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .npm: return "npm"
        case .yarn: return "Yarn"
        case .pnpm: return "pnpm"
        case .bun: return "Bun"
        }
    }

    /// Lockfiles that identify this manager, checked from the package directory
    /// upward to the monorepo root.
    var lockfiles: [String] {
        switch self {
        case .npm: return ["package-lock.json", "npm-shrinkwrap.json"]
        case .yarn: return ["yarn.lock"]
        case .pnpm: return ["pnpm-lock.yaml"]
        case .bun: return ["bun.lockb", "bun.lock"]
        }
    }

    /// The exact shell command used to run a script with this manager.
    func commandPreview(script: String) -> String {
        switch self {
        case .npm: return "npm run \(script)"
        case .pnpm: return "pnpm run \(script)"
        case .yarn: return "yarn \(script)"
        case .bun: return "bun run \(script)"
        }
    }

    /// Command that emits the outdated-dependency report as JSON.
    var outdatedCommand: String {
        switch self {
        case .npm: return "npm outdated --json --long"
        case .pnpm: return "pnpm outdated --format json"
        case .yarn: return "yarn outdated --json"
        case .bun: return "bun outdated"
        }
    }

    /// Upgrade a single dependency to its latest version (may cross majors).
    func updateOneCommand(_ pkg: String) -> String {
        switch self {
        case .npm: return "npm install \(pkg)@latest"
        case .pnpm: return "pnpm up --latest \(pkg)"
        case .yarn: return "yarn upgrade \(pkg) --latest"
        case .bun: return "bun add \(pkg)@latest"
        }
    }

    /// Upgrade many dependencies (or all, when `pkgs` is empty) to latest.
    func updateManyCommand(_ pkgs: [String]) -> String {
        let list = pkgs.joined(separator: " ")
        switch self {
        case .npm:
            let specs = pkgs.map { "\($0)@latest" }.joined(separator: " ")
            return pkgs.isEmpty ? "npm update" : "npm install \(specs)"
        case .pnpm:
            return pkgs.isEmpty ? "pnpm up --latest" : "pnpm up --latest \(list)"
        case .yarn:
            return pkgs.isEmpty ? "yarn upgrade --latest" : "yarn upgrade --latest \(list)"
        case .bun:
            return pkgs.isEmpty ? "bun update --latest" : "bun add \(pkgs.map { "\($0)@latest" }.joined(separator: " "))"
        }
    }
}
