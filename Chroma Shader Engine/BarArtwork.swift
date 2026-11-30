import AppKit
import Metal

/// The pictures around a tab bar shader that are not the shader's: the app page behind the bar, and the glyphs, text
/// and cover on the glass. Drawn with CoreGraphics into textures, so recordings and snapshots show them too.
@MainActor
enum BarArtwork {
    /// How much further the mock page scrolls than the screen is high (points).
    static let scrollRange: CGFloat = 900

    /// A texture filled by `draw`, which works in points with the origin at the top left.
    static func texture(_ device: MTLDevice, size: CGSize, scale: CGFloat, reusing old: MTLTexture? = nil, draw: () -> Void) -> MTLTexture? {
        let w = max(Int((size.width * scale).rounded()), 1), h = max(Int((size.height * scale).rounded()), 1)
        guard let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: scale, y: -scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        let kept = old.flatMap { $0.width == w && $0.height == h ? $0 : nil }
        guard let data = context.data, let t = kept ?? device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: data, bytesPerRow: w * 4)
        return t
    }

    private static func serif(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard let d = base.fontDescriptor.withDesign(.serif) else { return base }
        return NSFont(descriptor: d, size: size) ?? base
    }

    private static func text(_ s: String, in rect: CGRect, font: NSFont, colour: NSColor) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        (s as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                             attributes: [.font: font, .foregroundColor: colour, .paragraphStyle: style])
    }

    private static func symbol(_ name: String, in rect: CGRect, points: CGFloat, colour: NSColor, weight: NSFont.Weight = .medium) {
        let config = NSImage.SymbolConfiguration(pointSize: points, weight: weight).applying(.init(paletteColors: [colour]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else { return }
        let size = image.size
        image.draw(in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height),
                   from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// A mock music app page: covers and titles, so the glass has something to bend.
    static func page(screen: CGSize) {
        NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1).setFill()
        CGRect(x: 0, y: 0, width: screen.width, height: screen.height + scrollRange).fill()
        text("Good evening", in: CGRect(x: 18, y: 66, width: screen.width - 36, height: 40), font: serif(28, .bold), colour: .white)
        let palette: [(CGFloat, CGFloat)] = [(0.70, 0.55), (0.13, 0.45), (0.55, 0.65), (0.00, 0.75), (0.32, 0.55), (0.86, 0.60), (0.08, 0.80), (0.60, 0.30)]
        let titles = [("Favourites", "Playlist"), ("We Can't Dance", "Album · Genesis"), ("Late Drive", "Playlist"), ("Daily Mix", "Made for you"),
                      ("New Wave", "Playlist"), ("Soft Static", "Album"), ("Morning", "Playlist"), ("Archive", "Playlist")]
        let side = (screen.width - 18 * 2 - 14 * 2) / 3
        var y: CGFloat = 122
        var i = 0
        while y < screen.height + scrollRange - side {
            for column in 0..<3 {
                let r = CGRect(x: 18 + CGFloat(column) * (side + 14), y: y, width: side, height: side)
                let (hue, sat) = palette[i % palette.count]
                let path = NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10)
                NSGradient(starting: NSColor(hue: hue, saturation: sat, brightness: 0.95, alpha: 1),
                           ending: NSColor(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: sat, brightness: 0.35, alpha: 1))?
                    .draw(in: path, angle: CGFloat((i * 57) % 360))
                NSColor.white.withAlphaComponent(0.55).setFill()
                NSBezierPath(ovalIn: r.insetBy(dx: side * (0.22 + CGFloat(i % 3) * 0.06), dy: side * (0.22 + CGFloat(i % 3) * 0.06))).fill()
                let (title, sub) = titles[i % titles.count]
                text(title, in: CGRect(x: r.minX, y: r.maxY + 8, width: side, height: 20), font: serif(15, .semibold), colour: .white)
                text(sub, in: CGRect(x: r.minX, y: r.maxY + 28, width: side, height: 18), font: serif(13, .regular), colour: NSColor(white: 0.6, alpha: 1))
                i += 1
            }
            y += side + 62
        }
    }

    private static let green = NSColor(srgbRed: 0.61, green: 0.80, blue: 0.27, alpha: 1)

    private static func library(in rect: CGRect, colour: NSColor) {
        let path = NSBezierPath()
        let x = rect.midX - 10, top = rect.midY - 10, bottom = rect.midY + 10
        for offset in [CGFloat(0), 6] {
            path.move(to: CGPoint(x: x + offset, y: top))
            path.line(to: CGPoint(x: x + offset, y: bottom))
        }
        path.move(to: CGPoint(x: x + 12, y: top))
        path.line(to: CGPoint(x: x + 15, y: top))
        path.line(to: CGPoint(x: x + 20, y: top + 4))
        path.line(to: CGPoint(x: x + 20, y: bottom))
        path.line(to: CGPoint(x: x + 12, y: bottom))
        path.close()
        path.lineWidth = 2.2
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        colour.setStroke()
        path.stroke()
    }

    /// The icons, text and cover, in canvas points.
    static func glyphs(_ s: BarSnapshot, title: String, artist: String, cover: CGImage?) {
        func local(_ r: CGRect) -> CGRect { r.offsetBy(dx: -s.canvas.minX, dy: -s.canvas.minY) }
        func alpha(_ id: Int) -> CGFloat { CGFloat(s.states[id].x) }
        func white(_ id: Int, _ a: CGFloat = 1) -> NSColor { NSColor.white.withAlphaComponent(a * alpha(id)) }
        func rect(_ id: Int) -> CGRect? { s.rects[id].map(local) }
        func press(_ r: CGRect, _ id: Int) -> CGRect {
            let k = CGFloat(s.states[id].y) * 0.08
            return r.insetBy(dx: r.width * k, dy: r.height * k)
        }

        if let r = rect(BarElement.cover), let context = NSGraphicsContext.current?.cgContext {
            context.saveGState()
            context.setAlpha(alpha(BarElement.cover))
            NSBezierPath(ovalIn: r).addClip()
            if let cover {
                NSImage(cgImage: cover, size: r.size).draw(in: r, from: .zero, operation: .sourceOver, fraction: alpha(BarElement.cover),
                                                           respectFlipped: true, hints: nil)
            } else {
                NSColor(white: 0.22, alpha: 1).setFill()
                r.fill()
            }
            context.restoreGState()
        }
        if let r = rect(BarElement.title) { text(title, in: r, font: serif(15, .bold), colour: white(BarElement.title)) }
        if let r = rect(BarElement.artist) { text(artist, in: r, font: serif(13, .regular), colour: white(BarElement.artist, 0.62)) }
        if let r = rect(BarElement.progress) {
            white(BarElement.progress, 0.25).setFill()
            NSBezierPath(roundedRect: r, xRadius: 1, yRadius: 1).fill()
            white(BarElement.progress, 0.9).setFill()
            NSBezierPath(roundedRect: CGRect(x: r.minX, y: r.minY, width: r.width * CGFloat(s.states[BarElement.progress].z), height: r.height),
                         xRadius: 1, yRadius: 1).fill()
        }
        let on = { (id: Int) -> Bool in s.states[id].z > 0 }
        let buttons: [(Int, String, CGFloat)] = [
            (BarElement.play, on(BarElement.play) ? "pause.fill" : "play.fill", 19),
            (BarElement.like, on(BarElement.like) ? "heart.fill" : "heart", 18),
            (BarElement.devices, "airplay.audio", 18), (BarElement.next, "forward.fill", 16), (BarElement.previous, "backward.fill", 16),
            (BarElement.shuffle, "shuffle", 16), (BarElement.repeatMode, s.states[BarElement.repeatMode].z >= 1 ? "repeat.1" : "repeat", 16),
            (BarElement.lyrics, "quote.bubble", 16), (BarElement.queue, "list.bullet", 16), (BarElement.info, "info.circle", 17),
        ]
        for (id, name, size) in buttons {
            guard let r = rect(id) else { continue }
            let tinted = (id == BarElement.like || id == BarElement.shuffle || id == BarElement.repeatMode) && on(id)
            symbol(name, in: press(r, id), points: size, colour: tinted ? green.withAlphaComponent(alpha(id)) : white(id))
        }
        let tabs = ["house.fill", "magnifyingglass", ""]          // the library's three books are drawn
        for (i, name) in tabs.enumerated() {
            let id = BarElement.tab + i
            guard let r = rect(id) else { continue }
            let lit = s.states[id].z > 0.5
            let colour = lit ? green.withAlphaComponent(alpha(id)) : white(id)
            if name.isEmpty { library(in: press(r, id), colour: colour) }
            else { symbol(name, in: press(r, id), points: 23, colour: colour, weight: .semibold) }
        }
    }
}
