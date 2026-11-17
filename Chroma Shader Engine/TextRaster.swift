import AppKit
import CoreText

/// White text drawn into pixel buffers for the shaders: rows for the title, artist and album, the lyrics rows and
/// the manifest's texts. Buffers are BGRA, premultiplied, row 0 at the top, so every channel holds the coverage.
nonisolated enum TextRaster {
    static func weight(_ name: String) -> NSFont.Weight {
        switch name {
        case "ultralight", "100": .ultraLight
        case "thin", "200": .thin
        case "light", "300": .light
        case "medium", "500": .medium
        case "semibold", "600": .semibold
        case "bold", "700": .bold
        case "heavy", "800": .heavy
        case "black", "900": .black
        default: .regular
        }
    }

    /// One of the contract's font names: system, system-rounded, system-serif, system-mono, or a family.
    static func font(_ name: String, size: CGFloat, weight w: String) -> CTFont {
        let wt = weight(w)
        let base = NSFont.systemFont(ofSize: size, weight: wt)
        func designed(_ d: NSFontDescriptor.SystemDesign) -> NSFont {
            base.fontDescriptor.withDesign(d).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        }
        switch name {
        case "system": return base
        case "system-rounded": return designed(.rounded)
        case "system-serif": return designed(.serif)
        case "system-mono": return NSFont.monospacedSystemFont(ofSize: size, weight: wt)
        default:
            let d = NSFontDescriptor(fontAttributes: [
                .family: name,
                .traits: [NSFontDescriptor.TraitKey.weight: wt.rawValue],
            ])
            if let f = NSFont(descriptor: d, size: size), f.familyName?.lowercased() == name.lowercased() { return f }
            return base      // the family is not installed
        }
    }

    final class Canvas {
        let width: Int
        let height: Int
        private var buffer: [UInt8]
        private let context: CGContext

        init?(width: Int, height: Int) {
            self.width = width
            self.height = height
            buffer = [UInt8](repeating: 0, count: width * height * 4)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = buffer.withUnsafeMutableBytes { raw in
                CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            }
            guard let ctx else { return nil }
            context = ctx
            ctx.setShouldSmoothFonts(false)
            ctx.setShouldAntialias(true)
            ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        }

        /// Draws `line` with its left edge at x, centred vertically in the band of `rowHeight` pixels whose top is at topY.
        func draw(_ line: CTLine, x: CGFloat, topY: CGFloat, rowHeight: CGFloat) {
            var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
            CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
            let bandBottom = CGFloat(height) - topY - rowHeight
            let baseline = bandBottom + (rowHeight - (ascent + descent)) / 2 + descent
            context.textPosition = CGPoint(x: x, y: baseline)
            CTLineDraw(line, context)
        }

        var pixels: [UInt8] { buffer }
    }

    /// A line of text, cut with "…" when wider than `maxWidth` pixels. Returns the line and its width.
    static func line(_ text: String, font: CTFont, maxWidth: CGFloat) -> (line: CTLine, width: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
        ]
        var line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        var width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        if width > maxWidth {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attrs))
            if let cut = CTLineCreateTruncatedLine(line, Double(maxWidth), .end, ellipsis) {
                line = cut
                width = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
            }
        }
        return (line, min(width, maxWidth))
    }

    struct Rows {
        var pixels: [UInt8]
        var widths: [CGFloat]
        var lines: [CTLine?]
    }

    /// `strings` stacked in bands of `rowHeight` pixels, each as wide as it needs (at most `width`).
    static func rows(_ strings: [String], font: CTFont, rowHeight: Int, width: Int) -> Rows? {
        guard let canvas = Canvas(width: width, height: rowHeight * strings.count) else { return nil }
        var widths: [CGFloat] = [], lines: [CTLine?] = []
        for (i, s) in strings.enumerated() {
            if s.isEmpty { widths.append(0); lines.append(nil); continue }
            let l = line(s, font: font, maxWidth: CGFloat(width) - 2)
            canvas.draw(l.line, x: 1, topY: CGFloat(i * rowHeight), rowHeight: CGFloat(rowHeight))
            widths.append(l.width + 2); lines.append(l.line)
        }
        return Rows(pixels: canvas.pixels, widths: widths, lines: lines)
    }

    /// Words of `text` with where each one starts and ends along `line`, in pixels (a cut line drops what is cut off).
    static func words(of text: String, in line: CTLine, width: CGFloat) -> [(range: Range<Int>, from: CGFloat, to: CGFloat)] {
        var out: [(Range<Int>, CGFloat, CGFloat)] = []
        let utf16 = Array(text.utf16)
        var i = 0
        while i < utf16.count {
            while i < utf16.count, utf16[i] == 0x20 { i += 1 }
            let start = i
            while i < utf16.count, utf16[i] != 0x20 { i += 1 }
            if i > start {
                let from = CTLineGetOffsetForStringIndex(line, start, nil)
                let to = CTLineGetOffsetForStringIndex(line, i, nil)
                if from < width { out.append((start..<i, from, min(to, width))) }
            }
        }
        return out
    }
}
