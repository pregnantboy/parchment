import AppKit
import ParchmentCore
import QuartzCore

/// What the text view draws for a document's annotations, in current text coordinates.
struct AnnotationMarks: Equatable {
    struct Placeholder: Equatable {
        var location: Int
        var intent: String
    }

    /// Words with an open comment.
    var comments: [NSRange] = []
    /// The comment or suggestion selected in the panel.
    var selected: NSRange?
    /// Words with a pending suggestion (an empty range is a proposed insertion).
    var suggestions: [NSRange] = []
    /// Where Claude will write next.
    var placeholders: [Placeholder] = []
}

extension ParchmentTextView {
    /// Behind the text: a highlighter under commented words.
    func drawAnnotationHighlights(in dirtyRect: NSRect) {
        let marks = annotationMarks
        guard !marks.comments.isEmpty || marks.selected != nil else { return }
        Palette.commentHighlight.setFill()
        for range in marks.comments {
            for rect in glyphRects(for: range) where rect.intersects(dirtyRect) {
                NSBezierPath(roundedRect: rect.insetBy(dx: -1, dy: 1), xRadius: 2, yRadius: 2).fill()
            }
        }
        if let selected = marks.selected {
            Palette.commentHighlightSelected.setFill()
            for rect in glyphRects(for: selected) where rect.intersects(dirtyRect) {
                NSBezierPath(roundedRect: rect.insetBy(dx: -1, dy: 1), xRadius: 2, yRadius: 2).fill()
            }
        }
    }

    /// Over the text: a dashed vermilion underline under words with a suggestion, a small caret
    /// where a suggestion inserts text, and placeholders on the blank lines Claude will fill.
    func drawAnnotationOverlays(in dirtyRect: NSRect) {
        let marks = annotationMarks
        for range in marks.suggestions {
            if range.length == 0 {
                guard let caret = caretRect(at: range.location), caret.insetBy(dx: -6, dy: -6).intersects(dirtyRect) else { continue }
                let path = NSBezierPath()
                path.move(to: NSPoint(x: caret.midX - 4, y: caret.maxY + 1))
                path.line(to: NSPoint(x: caret.midX, y: caret.maxY - 4))
                path.line(to: NSPoint(x: caret.midX + 4, y: caret.maxY + 1))
                path.lineWidth = 1.5
                Palette.accent.setStroke()
                path.stroke()
                continue
            }
            for rect in glyphRects(for: range) where rect.insetBy(dx: 0, dy: -3).intersects(dirtyRect) {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: rect.minX, y: rect.maxY - 1))
                path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - 1))
                path.lineWidth = 1.5
                path.setLineDash([3, 2], count: 2, phase: 0)
                Palette.accent.setStroke()
                path.stroke()
            }
        }
        drawPlaceholders(in: dirtyRect)
    }

    /// A faded italic line saying what Claude is about to write there, breathing gently while
    /// Claude works. Drawn only while its line is still blank.
    private func drawPlaceholders(in dirtyRect: NSRect) {
        guard !annotationMarks.placeholders.isEmpty else { return }
        let font = FontBook.shared.text(size: metrics.fontSize, italic: true)
        let breathing = agentPresence?.isWorking == true && !reducesMotion
        let alpha = breathing ? 0.45 + 0.25 * (0.5 + 0.5 * sin(2 * .pi * CACurrentMediaTime() / 2.4)) : 0.6
        for placeholder in annotationMarks.placeholders {
            guard let line = placeholderLineRect(at: placeholder.location), line.intersects(dirtyRect) else { continue }
            let label = NSAttributedString(string: "\u{25CC}  " + placeholder.intent, attributes: [
                .font: font,
                .foregroundColor: Palette.muted.withAlphaComponent(alpha)
            ])
            let height = label.size().height
            label.draw(at: NSPoint(x: textContainerOrigin.x + CGFloat(effectiveGutter), y: line.midY - height / 2))
        }
    }

    /// The rect of the blank line at `location`, or `nil` when the line has text on it.
    private func placeholderLineRect(at location: Int) -> NSRect? {
        guard let storage = textStorage else { return nil }
        let text = storage.mutableString
        let clamped = min(max(0, location), text.length)
        let line = text.lineRange(for: NSRange(location: clamped, length: 0))
        let content = text.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
        guard content.isEmpty, var rect = lineRect(forCharacterAt: clamped) else { return nil }
        rect.size.width = max(rect.width, 600)
        return rect
    }

    func invalidatePlaceholders() {
        for placeholder in annotationMarks.placeholders {
            if let rect = lineRect(forCharacterAt: placeholder.location) {
                setNeedsDisplay(rect.insetBy(dx: 0, dy: -4))
            }
        }
    }
}
