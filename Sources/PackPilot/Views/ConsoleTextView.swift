import SwiftUI
import AppKit

/// The console output rendered as ONE selectable `NSTextView`. SwiftUI's
/// `.textSelection(.enabled)` can't span separate `Text` views, so a stack of
/// per-line `Text`s can't be drag-selected across lines or ⌘A'd. An `NSTextView`
/// owns the whole buffer as a single attributed string, giving native multi-line
/// selection, select-all, and copy for free — while we still drive coloring,
/// ANSI highlight, links, and the line-number gutter from PackPilot's own pipeline.
///
/// New lines are appended incrementally (only the tail is rendered each flush);
/// a font change or task switch triggers a full rebuild.
struct ConsoleTextView: NSViewRepresentable {
    let logs: [LogLine]
    let fontSize: CGFloat
    let autoscroll: Bool
    let accent: Color
    let identity: String          // active task id — change forces a rebuild

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let textView = NSTextView()
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.allowsUndo = false
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.linkTextAttributes = [
            .foregroundColor: NSColor(accent),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        scrollView.documentView = textView
        coordinator.textView = textView
        coordinator.configureFonts(size: fontSize)

        let ruler = LineNumberRuler(scrollView: scrollView, orientation: .verticalRuler)
        ruler.clientView = textView
        ruler.fontSize = fontSize
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true
        coordinator.ruler = ruler

        // Keep the gutter in sync while the user scrolls.
        scrollView.contentView.postsBoundsChangedNotifications = true
        coordinator.boundsObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView, queue: .main
        ) { [weak ruler] _ in ruler?.needsDisplay = true }

        rebuild(coordinator: coordinator)
        scrollToEnd(coordinator)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        guard let textView = coordinator.textView else { return }
        textView.linkTextAttributes?[.foregroundColor] = NSColor(accent)

        let resetNeeded =
            coordinator.identity != identity ||
            coordinator.fontSize != fontSize ||
            logs.count < coordinator.renderedCount ||
            (coordinator.renderedCount > 0 &&
             logs[coordinator.renderedCount - 1].seq != coordinator.lastSeq)

        if resetNeeded {
            coordinator.configureFonts(size: fontSize)
            coordinator.ruler?.fontSize = fontSize
            rebuild(coordinator: coordinator)
            scrollToEnd(coordinator)
            return
        }

        guard logs.count > coordinator.renderedCount else { return }
        append(logs[coordinator.renderedCount...], coordinator: coordinator)
        if autoscroll { scrollToEnd(coordinator) }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        if let token = coordinator.boundsObserver {
            NotificationCenter.default.removeObserver(token)
        }
    }

    // MARK: - Rendering

    private func rebuild(coordinator: Coordinator) {
        guard let storage = coordinator.textView?.textStorage else { return }
        storage.setAttributedString(NSAttributedString())
        coordinator.renderedCount = 0
        coordinator.lastSeq = 0
        coordinator.hasContent = false
        coordinator.identity = identity
        coordinator.fontSize = fontSize
        append(logs[...], coordinator: coordinator)
    }

    private func append(_ lines: ArraySlice<LogLine>, coordinator: Coordinator) {
        guard let storage = coordinator.textView?.textStorage, !lines.isEmpty else { return }
        let batch = NSMutableAttributedString()
        for line in lines {
            if coordinator.hasContent {
                batch.append(NSAttributedString(string: "\n", attributes: [.font: coordinator.font]))
            }
            batch.append(coordinator.nsAttributed(for: line, accent: accent))
            coordinator.hasContent = true
        }
        storage.append(batch)
        coordinator.renderedCount = logs.count
        coordinator.lastSeq = logs.last?.seq ?? coordinator.lastSeq
        coordinator.ruler?.needsDisplay = true
    }

    private func scrollToEnd(_ coordinator: Coordinator) {
        coordinator.textView?.scrollToEndOfDocument(nil)
    }

    // MARK: - Coordinator

    final class Coordinator {
        weak var textView: NSTextView?
        weak var ruler: LineNumberRuler?
        var boundsObserver: NSObjectProtocol?

        var font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)
        var boldFont: NSFont = .monospacedSystemFont(ofSize: 12, weight: .semibold)

        var identity = ""
        var fontSize: CGFloat = 0
        var renderedCount = 0
        var lastSeq = 0
        var hasContent = false

        func configureFonts(size: CGFloat) {
            font = .monospacedSystemFont(ofSize: size, weight: .regular)
            boldFont = .monospacedSystemFont(ofSize: size, weight: .semibold)
        }

        /// Convert one rendered line (SwiftUI `AttributedString` from `ConsoleHighlight`)
        /// into an `NSAttributedString`, defaulting un-colored runs to the line's kind tint.
        @MainActor
        func nsAttributed(for line: LogLine, accent: Color) -> NSAttributedString {
            let swiftAttr = ConsoleHighlight.attributed(line, accent: accent)
            let baseColor = NSColor(line.kind.color)
            let result = NSMutableAttributedString()
            for run in swiftAttr.runs {
                let text = String(swiftAttr[run.range].characters)
                let bold = run.inlinePresentationIntent?.contains(.stronglyEmphasized) ?? false
                var attrs: [NSAttributedString.Key: Any] = [.font: bold ? boldFont : font]
                attrs[.foregroundColor] = run.foregroundColor.map { NSColor($0) } ?? baseColor
                if let link = run.link { attrs[.link] = link }
                result.append(NSAttributedString(string: text, attributes: attrs))
            }
            return result
        }
    }
}

// MARK: - Line-number gutter

/// Draws one right-aligned line number per logical line (wrapped continuations are
/// skipped), tracking scroll so numbers stay parallel with their text.
final class LineNumberRuler: NSRulerView {
    var fontSize: CGFloat = 12 { didSet { needsDisplay = true } }

    override init(scrollView: NSScrollView?, orientation: NSRulerView.Orientation) {
        super.init(scrollView: scrollView, orientation: orientation)
        ruleThickness = 44
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var numberAttributes: [NSAttributedString.Key: Any] {
        [
            .font: NSFont.monospacedSystemFont(ofSize: max(fontSize - 2, 9), weight: .regular),
            .foregroundColor: NSColor(Theme.textTertiary).withAlphaComponent(0.45),
        ]
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView = clientView as? NSTextView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }

        let content = textView.string as NSString
        let inset = textView.textContainerInset.height
        let relativeY = convert(NSPoint.zero, from: textView).y
        let attrs = numberAttributes

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        let firstVisibleCharIndex = layoutManager.characterIndexForGlyph(at: visibleGlyphRange.location)

        var lineNumber = 1
        if firstVisibleCharIndex > 0 {
            content.enumerateSubstrings(
                in: NSRange(location: 0, length: firstVisibleCharIndex),
                options: [.byLines, .substringNotRequired]
            ) { _, _, _, _ in lineNumber += 1 }
        }

        // Walk visible line fragments. Numbering only the FIRST fragment of each
        // logical line skips wrapped continuations. We advance by the fragment's own
        // glyph range and bail if it ever fails to move forward — a zero-length range
        // (e.g. the empty fragment past the last char) must never spin the main thread.
        let maxGlyph = NSMaxRange(visibleGlyphRange)
        var glyphIndex = visibleGlyphRange.location
        while glyphIndex < maxGlyph {
            var fragmentRange = NSRange(location: 0, length: 0)
            let fragmentRect = layoutManager.lineFragmentRect(
                forGlyphAt: glyphIndex, effectiveRange: &fragmentRange, withoutAdditionalLayout: true
            )

            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            let lineCharRange = content.lineRange(for: NSRange(location: charIndex, length: 0))
            if charIndex == lineCharRange.location {
                draw(lineNumber, atY: fragmentRect.minY + relativeY + inset, attrs: attrs)
                lineNumber += 1
            }

            let next = NSMaxRange(fragmentRange)
            if next <= glyphIndex { break }
            glyphIndex = next
        }
    }

    private func draw(_ number: Int, atY y: CGFloat, attrs: [NSAttributedString.Key: Any]) {
        let label = "\(number)" as NSString
        let size = label.size(withAttributes: attrs)
        let x = ruleThickness - size.width - 8
        label.draw(at: NSPoint(x: x, y: y), withAttributes: attrs)
    }
}
