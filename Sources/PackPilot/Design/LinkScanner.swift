import SwiftUI
import Foundation

/// Detects URLs in console output: renders them as clickable links inline, and
/// surfaces the most relevant one (a local dev-server address) for one-click open.
enum LinkScanner {
    private static let detector = try? NSDataDetector(
        types: NSTextCheckingResult.CheckingType.link.rawValue
    )

    private static let localHosts: Set<String> = ["localhost", "127.0.0.1", "0.0.0.0", "::1"]

    /// All URLs in a single line (fast-pathed to skip lines that can't contain one).
    static func urls(in text: String) -> [URL] {
        guard text.contains("://") || text.contains("www.") else { return [] }
        guard let detector else { return [] }
        let ns = text as NSString
        var result: [URL] = []
        detector.enumerateMatches(in: text, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            if let url = match?.url { result.append(url) }
        }
        return result
    }

    /// Render a line with its URLs as styled, tappable links.
    static func linkified(_ text: String, base: Color, accent: Color) -> AttributedString {
        var attr = AttributedString(text)
        applyLinks(to: &attr, in: text, accent: accent)
        return attr
    }

    /// Overlay tappable link styling onto an existing attributed line. `plain` must
    /// match `attr`'s characters (the highlighter builds both from the same text),
    /// so detector ranges map cleanly.
    static func applyLinks(to attr: inout AttributedString, in plain: String, accent: Color) {
        guard plain.contains("://") || plain.contains("www."), let detector else { return }
        let ns = plain as NSString
        detector.enumerateMatches(in: plain, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, let url = match.url,
                  let strRange = Range(match.range, in: plain),
                  let lower = AttributedString.Index(strRange.lowerBound, within: attr),
                  let upper = AttributedString.Index(strRange.upperBound, within: attr)
            else { return }
            let range = lower..<upper
            attr[range].link = url
            attr[range].underlineStyle = .single
            attr[range].foregroundColor = accent
        }
    }

    /// The best URL to "open in browser" from a task's output: prefer the most
    /// recent local dev-server address, else the most recent URL of any kind.
    ///
    /// Cached per task and updated incrementally: the toolbar that shows the
    /// "Open" button re-renders on every coalesced log flush, so a full re-scan
    /// here would run `NSDataDetector` over the entire scrollback ~20×/second
    /// during chatty output. Instead only lines newer than the last scan (seqs
    /// are monotonic) are examined.
    @MainActor
    static func preferredURL(in lines: [LogLine], taskID: String) -> URL? {
        guard let newest = lines.last else {
            urlCache[taskID] = nil          // buffer cleared — drop stale URLs
            return nil
        }
        var state = urlCache[taskID] ?? PreferredURLState()
        if newest.seq > state.lastSeq {
            for line in lines where line.seq > state.lastSeq {
                for url in urls(in: line.text) {
                    if localHosts.contains(url.host ?? "") { state.lastLocal = url }
                    state.lastAny = url
                }
            }
            state.lastSeq = newest.seq
            urlCache[taskID] = state
        }
        return state.lastLocal ?? state.lastAny
    }

    /// Incremental scan state for one task's console (see `preferredURL`).
    private struct PreferredURLState {
        var lastSeq = Int.min
        var lastLocal: URL?
        var lastAny: URL?
    }

    @MainActor private static var urlCache: [String: PreferredURLState] = [:]
}
