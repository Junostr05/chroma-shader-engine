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
    /// False for the examples that come with the app.
    var isEditable = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> EditorContainer {
        // Not NSTextView.scrollableTextView() with an NSRulerView for the line numbers: on macOS 26 a ruler gets a glass
        // banner with a backdrop that greyed out the whole pane (the code, the file tabs). The numbers are drawn by the
        // text view itself instead.
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.contentView.copiesOnScroll = false
        let tv = NSTextView(usingTextLayoutManager: false)
        tv.frame = NSRect(x: 0, y: 0, width: 400, height: 400)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.drawsBackground = true
        tv.backgroundColor = .textBackgroundColor
        scroll.documentView = tv
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isEditable = isEditable
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.font = Coordinator.font
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.textContainer?.lineFragmentPadding = 4
        tv.isHorizontallyResizable = true
        tv.textContainer?.widthTracksTextView = false
        tv.textContainer?.containerSize = NSSize(width: 10_000, height: CGFloat.greatestFiniteMagnitude)
        scroll.hasHorizontalScroller = true
        let gutter = GutterView(frame: .zero)
        gutter.textView = tv
        let container = EditorContainer(scroll: scroll, gutter: gutter)
        scroll.contentView.postsBoundsChangedNotifications = true
        context.coordinator.scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak gutter] _ in
                MainActor.assumeIsolated { gutter?.needsDisplay = true }
            }
        context.coordinator.gutter = gutter
        tv.string = text
        context.coordinator.textView = tv
        context.coordinator.highlight()
        return container
    }

    func updateNSView(_ container: EditorContainer, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        if tv.isEditable != isEditable { tv.isEditable = isEditable }
        if tv.string != text {
            let selection = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(selection.location, (text as NSString).length), length: 0))
            c.highlight()
        }
        c.markError(errorLine)
        c.gutter?.needsDisplay = true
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
        weak var gutter: GutterView?
        var scrollObserver: Any?

        init(_ parent: CodeEditor) { self.parent = parent }

        deinit { if let o = scrollObserver { NotificationCenter.default.removeObserver(o) } }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            parent.text = tv.string
            highlight()
            tv.needsDisplay = true
            gutter?.needsDisplay = true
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

/// The line numbers on the left, the scroll view with the text next to them.
final class EditorContainer: NSView {
    let scroll: NSScrollView
    let gutter: GutterView

    init(scroll: NSScrollView, gutter: GutterView) {
        self.scroll = scroll
        self.gutter = gutter
        super.init(frame: .zero)
        addSubview(scroll)
        addSubview(gutter)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        gutter.frame = NSRect(x: 0, y: 0, width: GutterView.width, height: bounds.height)
        scroll.frame = NSRect(x: GutterView.width, y: 0, width: max(bounds.width - GutterView.width, 0), height: bounds.height)
    }
}

/// The line numbers: a plain view over the left edge of the scroll view. (Not an NSRulerView: on macOS 26 a ruler gets a
/// glass banner whose backdrop greyed out the whole pane, the code and the file tabs.)
final class GutterView: NSView {
    weak var textView: NSTextView?
    static let width: CGFloat = 40
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.blended(withFraction: 0.08, of: .labelColor)?.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
        guard let tv = textView, let lm = tv.layoutManager, let container = tv.textContainer else { return }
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
            label.draw(at: NSPoint(x: self.bounds.width - label.size().width - 7, y: y + 1))
            number += 1
        }
    }
}
