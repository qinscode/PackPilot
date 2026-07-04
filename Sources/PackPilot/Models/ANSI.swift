import Foundation

/// Pure ANSI/SGR handling: strip escape codes for plain text, or tokenize a line
/// into styled segments. Colors are kept as raw data (`ANSIColor`) so this stays
/// UI-free — the Design layer maps them to actual palette colors.
enum ANSI {
    static let esc: Character = "\u{1B}"

    static func contains(_ string: String) -> Bool {
        string.contains(esc)
    }

    /// Remove every escape sequence, leaving only the printable text.
    static func strip(_ string: String) -> String {
        guard string.contains(esc) else { return string }
        var output = ""
        let chars = Array(string)
        var i = 0
        while i < chars.count {
            if chars[i] == esc {
                i = skipEscape(chars, after: i)
            } else {
                output.append(chars[i])
                i += 1
            }
        }
        return output
    }

    /// A run of text that shares one foreground style.
    struct Segment: Sendable, Equatable {
        let text: String
        let color: ANSIColor?   // nil → inherit the console's base color
        let bold: Bool
    }

    /// Split a line carrying SGR codes into styled segments. Only foreground color
    /// and bold are tracked (the 95% case for build/dev-server output); background
    /// and other attributes are consumed but ignored so they never render as text.
    static func segments(_ string: String) -> [Segment] {
        let chars = Array(string)
        var segments: [Segment] = []
        var buffer = ""
        var color: ANSIColor?
        var bold = false

        func flush() {
            guard !buffer.isEmpty else { return }
            segments.append(Segment(text: buffer, color: color, bold: bold))
            buffer.removeAll(keepingCapacity: true)
        }

        var i = 0
        while i < chars.count {
            guard chars[i] == esc else {
                buffer.append(chars[i])
                i += 1
                continue
            }
            // An escape sequence ends the current run before applying new state.
            if let params = sgrParams(chars, at: i) {
                flush()
                apply(params, color: &color, bold: &bold)
            }
            i = skipEscape(chars, after: i)
        }
        flush()
        return segments
    }

    // MARK: - Escape parsing

    /// Index just past the escape sequence starting at `start` (which points at ESC).
    private static func skipEscape(_ chars: [Character], after start: Int) -> Int {
        var i = start + 1
        guard i < chars.count else { return i }
        if chars[i] == "[" {                       // CSI: ESC [ … final-byte
            i += 1
            while i < chars.count && !("@"..."~").contains(chars[i]) { i += 1 }
            if i < chars.count { i += 1 }
        } else {                                   // other two-char escapes
            i += 1
        }
        return i
    }

    /// If the sequence at `start` is an SGR (`ESC [ … m`), return its numeric params.
    private static func sgrParams(_ chars: [Character], at start: Int) -> [Int]? {
        var i = start + 1
        guard i < chars.count, chars[i] == "[" else { return nil }
        i += 1
        var body = ""
        while i < chars.count && !("@"..."~").contains(chars[i]) {
            body.append(chars[i])
            i += 1
        }
        guard i < chars.count, chars[i] == "m" else { return nil }
        if body.isEmpty { return [0] }             // bare ESC[m == reset
        return body.split(separator: ";", omittingEmptySubsequences: false)
            .map { Int($0) ?? 0 }
    }

    private static func apply(_ params: [Int], color: inout ANSIColor?, bold: inout Bool) {
        var i = 0
        while i < params.count {
            let code = params[i]
            switch code {
            case 0:               color = nil; bold = false
            case 1:               bold = true
            case 22:              bold = false
            case 30...37:         color = .standard(code - 30)
            case 90...97:         color = .bright(code - 90)
            case 39:              color = nil
            case 38:
                // Extended foreground: 38;5;n (indexed) or 38;2;r;g;b (truecolor).
                if i + 2 < params.count && params[i + 1] == 5 {
                    color = .indexed(params[i + 2]); i += 2
                } else if i + 4 < params.count && params[i + 1] == 2 {
                    color = .rgb(clampByte(params[i + 2]), clampByte(params[i + 3]), clampByte(params[i + 4]))
                    i += 4
                }
            default:              break             // backgrounds (40-49, 48), italics, etc.
            }
            i += 1
        }
    }

    private static func clampByte(_ value: Int) -> UInt8 {
        UInt8(min(max(value, 0), 255))
    }
}

/// A foreground color expressed in ANSI terms; resolved to a real color in Design.
enum ANSIColor: Sendable, Equatable {
    case standard(Int)          // 0–7  (black, red, green, yellow, blue, magenta, cyan, white)
    case bright(Int)            // 0–7  bright variants
    case indexed(Int)           // 256-color palette index
    case rgb(UInt8, UInt8, UInt8)
}
