import SwiftUI
import Foundation

/// Turns a console line into a styled `AttributedString`:
/// - lines carrying ANSI codes render with their real terminal colors;
/// - plain lines get pattern-based highlighting (log levels, paths, strings, numbers);
/// - URLs are overlaid as tappable links in both cases.
///
/// Results are cached by line `seq` (immutable per line) so a chatty dev-server
/// doesn't rebuild attributes on every coalesced redraw.
enum ConsoleHighlight {
    @MainActor private static let cache = LineCache()

    @MainActor
    static func attributed(_ line: LogLine, accent: Color) -> AttributedString {
        if let hit = cache.value(for: line.seq) { return hit }
        let built = build(line, accent: accent)
        cache.set(built, for: line.seq)
        return built
    }

    @MainActor
    private static func build(_ line: LogLine, accent: Color) -> AttributedString {
        let plain = line.text.isEmpty ? " " : line.text
        var attr = line.ansi.map { ansiAttributed($0) } ?? patternAttributed(plain)
        LinkScanner.applyLinks(to: &attr, in: plain, accent: accent)
        return attr
    }

    // MARK: - ANSI passthrough

    private static func ansiAttributed(_ raw: String) -> AttributedString {
        var attr = AttributedString()
        for segment in ANSI.segments(raw) {
            var run = AttributedString(segment.text)
            if let color = segment.color {
                run.foregroundColor = resolve(color, bold: segment.bold)
            }
            if segment.bold {
                run.inlinePresentationIntent = .stronglyEmphasized
            }
            attr.append(run)
        }
        if attr.characters.isEmpty { attr = AttributedString(" ") }
        return attr
    }

    /// Map an ANSI color to a palette color tuned for the dark glass console.
    private static func resolve(_ color: ANSIColor, bold: Bool) -> Color {
        switch color {
        case .standard(let n):
            // Bold + a base color conventionally means the bright variant.
            return (bold ? Theme.Syntax.ansiBright : Theme.Syntax.ansi)[safe: n] ?? Theme.textPrimary
        case .bright(let n):
            return Theme.Syntax.ansiBright[safe: n] ?? Theme.textPrimary
        case .indexed(let i):
            return resolveIndexed(i)
        case .rgb(let r, let g, let b):
            return Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }
    }

    /// Resolve a 256-color index: 0–15 standard, 16–231 the 6×6×6 cube, 232–255 grayscale.
    private static func resolveIndexed(_ index: Int) -> Color {
        switch index {
        case 0...7:   return Theme.Syntax.ansi[safe: index] ?? Theme.textPrimary
        case 8...15:  return Theme.Syntax.ansiBright[safe: index - 8] ?? Theme.textPrimary
        case 16...231:
            let n = index - 16
            let r = n / 36, g = (n / 6) % 6, b = n % 6
            let level = { (c: Int) in c == 0 ? 0.0 : Double(55 + c * 40) / 255 }
            return Color(.sRGB, red: level(r), green: level(g), blue: level(b))
        default:
            let v = Double(8 + (min(max(index, 232), 255) - 232) * 10) / 255
            return Color(.sRGB, red: v, green: v, blue: v)
        }
    }

    // MARK: - Pattern highlighting (lines without ANSI)

    private struct Rule {
        let regex: NSRegularExpression
        let color: Color
    }

    /// Applied in order; later rules win on overlap. Hence: numbers/timestamps first,
    /// then paths, strings, and log levels last so the strongest signal stays visible.
    private static let rules: [Rule] = {
        func r(_ pattern: String, _ color: Color) -> Rule? {
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            return Rule(regex: re, color: color)
        }
        return [
            r(#"\b\d+(?:\.\d+)?(?:ms|s|kb|mb|gb|%)?\b"#, Theme.Syntax.number),
            r(#"\b\d{1,2}:\d{2}:\d{2}(?:\.\d+)?\b"#, Theme.Syntax.muted),       // timestamps
            r(#"(?:[\w.@\-]+/)+[\w.\-]+\.\w{1,6}(?::\d+(?::\d+)?)?"#, Theme.Syntax.path),
            r(#""[^"]*"|`[^`]*`"#, Theme.Syntax.string),
            r(#"\b(?:error|fatal|fail(?:ed|ure)?)\b|[✖✗✘]"#, Theme.Syntax.level),
            r(#"\b(?:warn(?:ing)?|deprecated)\b"#, Theme.Syntax.warn),
            r(#"\b(?:info|ready|listening|serving)\b"#, Theme.Syntax.info),
            r(#"\b(?:success|succeeded|compiled|done|pass(?:ed)?)\b|[✓✔]"#, Theme.Syntax.success),
            r(#"\b(?:debug|trace|verbose)\b"#, Theme.Syntax.muted),
        ].compactMap { $0 }
    }()

    private static func patternAttributed(_ text: String) -> AttributedString {
        var attr = AttributedString(text)
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        for rule in rules {
            rule.regex.enumerateMatches(in: text, range: full) { match, _, _ in
                guard let nsRange = match?.range,
                      let strRange = Range(nsRange, in: text),
                      let lower = AttributedString.Index(strRange.lowerBound, within: attr),
                      let upper = AttributedString.Index(strRange.upperBound, within: attr)
                else { return }
                attr[lower..<upper].foregroundColor = rule.color
            }
        }
        return attr
    }
}

// MARK: - Cache

/// Small bounded cache of rendered lines, keyed by their monotonic `seq`. NSCache
/// evicts under memory pressure; seqs are never reused, so entries never go stale.
@MainActor
private final class LineCache {
    private final class Box { let value: AttributedString; init(_ v: AttributedString) { value = v } }
    private let store = NSCache<NSNumber, Box>()

    init() { store.countLimit = 4000 }

    func value(for seq: Int) -> AttributedString? { store.object(forKey: NSNumber(value: seq))?.value }
    func set(_ value: AttributedString, for seq: Int) { store.setObject(Box(value), forKey: NSNumber(value: seq)) }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
