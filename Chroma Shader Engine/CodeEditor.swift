import SwiftUI
import AppKit

enum CodeLanguage { case wgsl, json }

/// A small code editor: monospaced text with line numbers, colours for WGSL and JSON, and a marked error line.
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var language: CodeLanguage
    /// 1-based line to mark as the error, 0 for none.
    var errorLine: Int
    /// Where to put the cursor, once.
    var jump: (line: Int, column: Int)?
    var onJumpHandled: () -> Void
    var onEdit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let tv = scroll.documentView as? NSTextView else { return scroll }
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.font = Coordinator.font
        tv.textContainerInset = NSSize(width: 44, height: 8)     // clear of the 40-point line-number margin
        tv.textContainer?.lineFragmentPadding = 4
        tv.isHorizontallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: 10_000, height: CGFloat.greatestFiniteMagnitude)
        scroll.hasHorizontalScroller = true
        scroll.rulersVisible = true
        scroll.hasVerticalRuler = true
        scroll.verticalRulerView = LineNumberRuler(scrollView: scroll, textView: tv)
        scroll.tile()
        tv.string = text
        context.coordinator.textView = tv
        context.coordinator.highlight()
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        if tv.string != text {
            let selection = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            c.highlight()
        }
        c.markError(errorLine)
        if let jump {
            c.moveCursor(line: jump.line, column: jump.column)
            DispatchQueue.main.async { onJumpHandled() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        var parent: CodeEditor
        weak var textView: NSTextView?

        init(_ parent: CodeEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            highlight()
            tv.enclosingScrollView?.verticalRulerView?.needsDisplay = true
            parent.onEdit()
        }

        func moveCursor(line: Int, column: Int) {
            guard let tv = textView else { return }
            let ns = tv.string as NSString
            var location = 0
            var current = 1
            while current < line, location < ns.length {
                let r = ns.lineRange(for: NSRange(location: location, length: 0))
                location = NSMaxRange(r)
                current += 1
            }
            let lineRange = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
            let target = min(lineRange.location + max(column - 1, 0), NSMaxRange(lineRange))
            tv.window?.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: target, length: 0))
            tv.scrollRangeToVisible(lineRange)
        }

        /// Tints the whole line of the error.
        func markError(_ line: Int) {
            guard let tv = textView, let lm = tv.layoutManager else { return }
            let ns = tv.string as NSString
            let all = NSRange(location: 0, length: ns.length)
            lm.removeTemporaryAttribute(.backgroundColor, forCharacterRange: all)
            guard line > 0 else { return }
            var location = 0
            var current = 1
            while current < line, location < ns.length {
                location = NSMaxRange(ns.lineRange(for: NSRange(location: location, length: 0)))
                current += 1
            }
            guard location <= ns.length else { return }
            let range = ns.lineRange(for: NSRange(location: min(location, max(ns.length - 1, 0)), length: 0))
            lm.addTemporaryAttribute(.backgroundColor, value: NSColor.systemRed.withAlphaComponent(0.28), forCharacterRange: range)
        }

        // MARK: colours

        private static let wgsl: [(NSRegularExpression, NSColor)] = {
            func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
            return [
                (re(#"\b\d+(\.\d*)?([eE][+-]?\d+)?[fiuh]?\b"#), .systemOrange),
                (re(#"\b(f32|i32|u32|f16|bool|vec[234][fiuh]?|mat[234]x[234][fh]?|array|sampler|texture_2d|atomic|ptr)\b"#), .systemTeal),
                (re(#"\b(fn|let|var|const|struct|return|if|else|for|while|loop|break|continue|continuing|switch|case|default|discard|true|false|alias|override|private)\b"#), .systemPink),
                (re(#"\b(chroma\w*|CHROMA_\w+|frame|params|labels)\b"#), .systemPurple),
                (re(#"@\w+"#), .systemBrown),
                (re(#"//[^\n]*"#), .secondaryLabelColor),
                (re(#"/\*[\s\S]*?\*/"#), .secondaryLabelColor),
            ]
        }()

        private static let json: [(NSRegularExpression, NSColor)] = {
            func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
            return [
                (re(#"-?\b\d+(\.\d+)?([eE][+-]?\d+)?\b"#), .systemOrange),
                (re(#"\b(true|false|null)\b"#), .systemPink),
                (re(#""(\\.|[^"\\])*""#), .systemGreen),
                (re(#""(\\.|[^"\\])*"(?=\s*:)"#), .systemBlue),
            ]
        }()

        func highlight() {
            guard let tv = textView, let storage = tv.textStorage else { return }
            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.setAttributes([.font: Self.font, .foregroundColor: NSColor.labelColor], range: full)
            for (re, color) in parent.language == .wgsl ? Self.wgsl : Self.json {
                re.enumerateMatches(in: storage.string, range: full) { m, _, _ in
                    if let r = m?.range { storage.addAttribute(.foregroundColor, value: color, range: r) }
                }
            }
            storage.endEditing()
        }
    }
}

/// Line numbers in the margin.
final class LineNumberRuler: NSRulerView {
    private weak var textView: NSTextView?

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
    }

    required init(coder: NSCoder) { fatalError("not used") }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let container = tv.textContainer else { return }
        NSColor.textBackgroundColor.withAlphaComponent(0.6).setFill()
        rect.fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]
        let text = tv.string as NSString
        let glyphs = lm.glyphRange(forBoundingRect: tv.visibleRect, in: container)
        let firstChar = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil).location
        var number = 1
        var i = 0
        while i < firstChar { if text.character(at: i) == 10 { number += 1 }; i += 1 }
        lm.enumerateLineFragments(forGlyphRange: glyphs) { frag, _, _, range, _ in
            let chars = lm.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            guard chars.location == 0 || text.character(at: chars.location - 1) == 10 else { return }
            let y = self.convert(NSPoint(x: 0, y: frag.minY + tv.textContainerOrigin.y), from: tv).y
            let label = NSAttributedString(string: "\(number)", attributes: attrs)
            label.draw(at: NSPoint(x: self.ruleThickness - label.size().width - 6, y: y + 1))
            number += 1
        }
    }
}
