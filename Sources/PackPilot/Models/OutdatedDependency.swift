import Foundation

/// Severity of an available update, derived from a semver diff.
enum UpdateKind: Int, Sendable {
    case patch = 0
    case minor = 1
    case major = 2
    case unknown = 3

    init(from current: String, to latest: String) {
        guard let c = Self.parts(current), let l = Self.parts(latest) else {
            self = .unknown
            return
        }
        if l.0 != c.0 { self = .major }
        else if l.1 != c.1 { self = .minor }
        else if l.2 != c.2 { self = .patch }
        else { self = .unknown }
    }

    var label: String {
        switch self {
        case .patch: return "PATCH"
        case .minor: return "MINOR"
        case .major: return "MAJOR"
        case .unknown: return "—"
        }
    }

    /// (major, minor, patch) extracted from a version string, tolerating range
    /// prefixes (^ ~ >=) and pre-release suffixes (2.0.0-beta.1).
    private static func parts(_ raw: String) -> (Int, Int, Int)? {
        var string = Substring(raw)
        while let first = string.first, !first.isNumber { string = string.dropFirst() }
        let comps = string.split(separator: ".")
        guard !comps.isEmpty else { return nil }
        func intPrefix(_ sub: Substring) -> Int { Int(sub.prefix { $0.isNumber }) ?? 0 }
        let major = intPrefix(comps[0])
        let minor = comps.count > 1 ? intPrefix(comps[1]) : 0
        let patch = comps.count > 2 ? intPrefix(comps[2]) : 0
        return (major, minor, patch)
    }
}

/// A dependency that has a newer version available.
struct OutdatedDependency: Identifiable, Sendable {
    var id: String { name }
    let name: String
    let current: String
    let wanted: String
    let latest: String
    let kind: UpdateKind
    let isDev: Bool
}
