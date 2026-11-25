import AppKit
import CoreText

/// Everything a shader knows about the playing track, once a frame: position, cover colours, the title/artist/album
/// rows, the lyrics rows and words, and the manifest's texts. Textures that changed come back as pixel buffers.
@MainActor
final class TrackFeed {
    struct Frame {
        var position: Float = 0
        var duration: Float = 0
        var progress: Float = 0
        var playing: Float = 1              // a target: the renderer eases it
        var sinceTrackChange: Float = 0
        var trackSeed: Float = 0.5
        var colors: [SIMD4<Float>] = [CoverAnalysis.none.color0, CoverAnalysis.none.color1, CoverAnalysis.none.color2]
        var textAspect = SIMD4<Float>(0, 0, 0, 0)
        var textReady: Float = 0
        var lyricsReady: Float = 0          // a target: the renderer eases it
        var lyricsTiming: Float = 0
        var lyricIndex: Float = -1
        var lyricCount: Float = 0
        var lyricLines = [SIMD4<Float>](repeating: .zero, count: 4)
        var lyricWords = [SIMD4<Float>](repeating: .zero, count: 96)
        var labelRects = [SIMD4<Float>](repeating: .zero, count: 8)
        var labelSizes = [SIMD4<Float>](repeating: .zero, count: 8)
        var labelChars = [SIMD4<Float>](repeating: .zero, count: 2)
        var logoReady: Float = 0
        var logoAspect: Float = 1
        // Textures that changed this frame.
        var coverPixels: [UInt8]?           // 256 x 256
        var textPixels: [UInt8]?            // 512 x 192
        var lyricsPixels: [UInt8]?          // 2048 x 256
        var labelAtlas: [UInt8]?            // 2048 x 512
        var labelMeta: [Float]?             // 256 x 8
        var logoPixels: [UInt8]?            // 1024 x 128
    }

    static let textSize = (width: 512, rowHeight: 64, rows: 3)
    static let lyricsSize = (width: 2048, rowHeight: 64, rows: 4)
    static let atlasSize = (width: 2048, height: 512)

    static let metaWidth = 256
    static let logoSize = (width: 1024, height: 128)
    static let discSize = 512

    /// A record drawn in code (the app has no disc art of its own): grooves with a sheen, and a matching material map
    /// (red: groove, green: sheen, blue: the label area). BGRA, transparent outside the record.
    static let discPixels: (colour: [UInt8], material: [UInt8]) = {
        let n = discSize
        var c = [UInt8](repeating: 0, count: n * n * 4), m = c
        for y in 0..<n {
            for x in 0..<n {
                let dx = (Float(x) + 0.5) / Float(n) * 2 - 1, dy = (Float(y) + 0.5) / Float(n) * 2 - 1
                let r = (dx * dx + dy * dy).squareRoot()
                guard r <= 1 else { continue }
                let angle = atan2(dy, dx)
                let groove = 0.5 + 0.5 * sin(r * 520)
                let sheen = max(0, cos(angle * 2 - 0.6)) * (0.35 + 0.65 * groove)
                let label: Float = r < 0.36 ? 1 : 0
                let base: Float = label > 0 ? 0.16 : 0.045 + 0.02 * groove + 0.07 * sheen * sheen
                let hole: Float = r < 0.03 ? 0 : 1
                let i = (y * n + x) * 4
                let v = UInt8(min(max(base, 0), 1) * 255)
                c[i] = v; c[i + 1] = v; c[i + 2] = v; c[i + 3] = UInt8(255 * hole)
                m[i] = UInt8(groove * 255); m[i + 1] = UInt8(min(sheen, 1) * 255); m[i + 2] = UInt8(label * 255); m[i + 3] = 255
            }
        }
        return (c, m)
    }()

    private static let keyNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    let nowPlaying = NowPlayingService()
    let lyrics = LyricsService()

    private var usesText = false
    private var usesLyrics = false
    private var usesLogo = false
    private var logoDirty = true
    private var texts: [ShaderManifest.Text] = []

    private var out = Frame()
    private var seenTrackVersion = -1
    private var seenArtworkVersion = -1
    private var trackChangedAt = Date()
    private var textDirty = true
    private var lyricsIndex = Int.min
    private var seenLyricsVersion = -1
    private var labelStrings: [String] = []
    private var labelPixelSizes: [CGSize] = []
    private var labelClock: Float = 1
    private var labelScale: CGFloat = 0

    /// Called when a shader is loaded: what it uses decides what is worked out.
    func configure(manifest: ShaderManifest) {
        usesText = manifest.uses.contains("text")
        usesLogo = manifest.uses.contains("logo")
        logoDirty = true
        usesLyrics = manifest.uses.contains("lyrics")
        texts = manifest.uses.contains("texts") ? manifest.texts : []
        textDirty = true
        lyricsIndex = Int.min
        seenLyricsVersion = -1
        labelStrings = []
        labelScale = 0
        labelClock = 1
        out.textReady = 0
        out.textAspect = .zero
        out.lyricsReady = 0
        out.lyricLines = [SIMD4<Float>](repeating: .zero, count: 4)
        out.lyricWords = [SIMD4<Float>](repeating: .zero, count: 96)
        out.labelRects = [SIMD4<Float>](repeating: .zero, count: 8)
        out.labelSizes = [SIMD4<Float>](repeating: .zero, count: 8)
        out.labelChars = [SIMD4<Float>](repeating: .zero, count: 2)
        if usesLyrics { startLyrics() } else { lyrics.load(for: nil) }
    }

    private func startLyrics() {
        lyrics.load(for: nowPlaying.track, fake: nowPlaying.isFake ? NowPlayingService.fakeLyrics : nil)
    }

    func update(deltaTime dt: Float, heard: AudioFeatures, pixelsPerPoint: CGFloat, resolution: CGSize) -> Frame {
        nowPlaying.start()
        out.coverPixels = nil; out.textPixels = nil; out.lyricsPixels = nil; out.labelAtlas = nil; out.labelMeta = nil; out.logoPixels = nil

        if nowPlaying.trackVersion != seenTrackVersion {
            seenTrackVersion = nowPlaying.trackVersion
            trackChangedAt = Date()
            out.trackSeed = nowPlaying.track.map { Self.seed($0.id) } ?? 0.5
            textDirty = true
            logoDirty = true
            lyricsIndex = Int.min
            if usesLyrics { startLyrics() }
        }
        if nowPlaying.artworkVersion != seenArtworkVersion {
            seenArtworkVersion = nowPlaying.artworkVersion
            let analysis = nowPlaying.artwork.flatMap { CoverAnalysis(image: $0) }
            out.colors = [(analysis ?? .none).color0, (analysis ?? .none).color1, (analysis ?? .none).color2]
            out.coverPixels = analysis?.pixels ?? Self.greyCover
        }

        let position = nowPlaying.currentPosition()
        let duration = nowPlaying.track?.duration ?? 0
        out.position = Float(position)
        out.duration = Float(duration)
        out.progress = duration > 0 ? Float(min(position / duration, 1)) : 0
        out.playing = nowPlaying.track == nil ? 1 : (nowPlaying.playing ? 1 : 0)
        out.sinceTrackChange = Float(Date().timeIntervalSince(trackChangedAt))

        if usesText && textDirty { renderTextRows() }
        if usesLogo && logoDirty { renderLogo() }
        if usesLyrics { updateLyrics(position: position, duration: duration) }
        if !texts.isEmpty {
            labelClock += dt
            updateLabels(heard: heard, position: position, duration: duration, scale: pixelsPerPoint, resolution: resolution)
        }
        return out
    }

    private static func seed(_ id: String) -> Float {
        var h: UInt32 = 2166136261
        for b in id.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
        return Float(h) / Float(UInt32.max)
    }

    static let greyCover: [UInt8] = {
        var px = [UInt8](repeating: 255, count: CoverAnalysis.size * CoverAnalysis.size * 4)
        for i in stride(from: 0, to: px.count, by: 4) { px[i] = 46; px[i + 1] = 40; px[i + 2] = 40 }   // BGRA of (40, 40, 46)
        return px
    }()

    // MARK: title, artist, album

    private func renderTextRows() {
        textDirty = false
        let t = nowPlaying.track
        let font = TextRaster.font("system", size: 40, weight: "semibold")
        guard let rows = TextRaster.rows([t?.title ?? "", t?.artist ?? "", t?.album ?? ""], font: font,
                                         rowHeight: Self.textSize.rowHeight, width: Self.textSize.width) else { return }
        out.textPixels = rows.pixels
        let h = CGFloat(Self.textSize.rowHeight)
        out.textAspect = SIMD4(Float(rows.widths[0] / h), Float(rows.widths[1] / h), Float(rows.widths[2] / h), 0)
        out.textReady = t == nil ? 0 : 1
    }


    // MARK: logo

    /// No logo source exists, so the artist's name stands in for it: white letters on a transparent strip.
    private func renderLogo() {
        logoDirty = false
        let artist = nowPlaying.track?.artist ?? ""
        let font = TextRaster.font("system", size: 84, weight: "bold")
        guard !artist.isEmpty,
              let rows = TextRaster.rows([artist], font: font, rowHeight: Self.logoSize.height, width: Self.logoSize.width) else {
            out.logoReady = 0
            out.logoPixels = [UInt8](repeating: 0, count: Self.logoSize.width * Self.logoSize.height * 4)
            return
        }
        out.logoPixels = rows.pixels
        out.logoAspect = Float(max(rows.widths[0], 1) / CGFloat(Self.logoSize.height))
        out.logoReady = 1
    }

    // MARK: lyrics


    private func updateLyrics(position: Double, duration: Double) {
        let lines = lyrics.lines
        var idx = -1
        for (i, l) in lines.enumerated() where l.start <= position { idx = i }
        if idx != lyricsIndex || lyrics.version != seenLyricsVersion {
            lyricsIndex = idx
            seenLyricsVersion = lyrics.version
            rebuildLyricRows(lines: lines, index: idx, duration: duration)
        }
        out.lyricIndex = Float(idx)
        out.lyricCount = Float(lines.count)
        out.lyricsReady = lines.isEmpty ? 0 : 1
        out.lyricsTiming = lines.isEmpty ? 0 : 1
    }

    /// The four rows: the line before the current one, the current line, the next, the one after it.
    private func rebuildLyricRows(lines: [LyricLine], index: Int, duration: Double) {
        let size = Self.lyricsSize
        let picks = [index - 1, index, index + 1, index + 2]
        let strings = picks.map { lines.indices.contains($0) ? lines[$0].text : "" }
        guard let rows = TextRaster.rows(strings, font: TextRaster.font("system", size: 40, weight: "semibold"),
                                         rowHeight: size.rowHeight, width: size.width) else { return }
        out.lyricsPixels = rows.pixels
        out.lyricLines = [SIMD4<Float>](repeating: .zero, count: 4)
        out.lyricWords = [SIMD4<Float>](repeating: .zero, count: 96)
        let h = CGFloat(size.rowHeight)
        for r in 0..<4 {
            guard lines.indices.contains(picks[r]) else { continue }
            let start = lines[picks[r]].start
            var end = picks[r] + 1 < lines.count ? lines[picks[r] + 1].start : start + 6
            if duration > 0 { end = min(end, max(duration, start + 0.5)) }
            end = max(end, start + 0.1)
            var words: [(Range<Int>, CGFloat, CGFloat)] = []
            if let line = rows.lines[r] { words = TextRaster.words(of: strings[r], in: line, width: rows.widths[r]) }
            let kept = Array(words.prefix(24))
            out.lyricLines[r] = SIMD4(Float(start), Float(end), Float(rows.widths[r] / h), Float(kept.count))
            // Only the lines are timed by the source, so the words' times are spread over the line by their length.
            let total = Double(max(strings[r].utf16.count, 1))
            let span = (end - start) * 0.95
            for (i, w) in kept.enumerated() {
                let t0 = start + span * Double(w.0.lowerBound) / total
                let t1 = start + span * Double(w.0.upperBound) / total
                out.lyricWords[r * 24 + i] = SIMD4(Float(w.1 / h), Float(w.2 / h), Float(t0), Float(t1))
            }
        }
    }

    // MARK: the manifest's texts

    private func updateLabels(heard: AudioFeatures, position: Double, duration: Double, scale: CGFloat, resolution: CGSize) {
        if labelClock >= 0.1 || labelStrings.count != texts.count || scale != labelScale {
            labelClock = 0
            let strings = texts.map { resolve($0.template, heard: heard, position: position, duration: duration) }
            if strings != labelStrings || scale != labelScale { renderLabels(strings, scale: scale) }
        }
        for i in 0..<min(texts.count, 8) where i < labelPixelSizes.count {
            let s = labelPixelSizes[i]
            guard s.width > 0, resolution.width > 0, resolution.height > 0 else { continue }
            out.labelSizes[i] = SIMD4(Float(s.width / resolution.width), Float(s.height / resolution.height),
                                      Float(s.width / s.height), 1)
        }
    }

    private func renderLabels(_ strings: [String], scale: CGFloat) {
        labelStrings = strings
        labelScale = scale
        let atlas = Self.atlasSize
        guard let canvas = TextRaster.Canvas(width: atlas.width, height: atlas.height) else { return }
        var meta = [Float](repeating: 0, count: Self.metaWidth * 8)
        var rects = [SIMD4<Float>](repeating: .zero, count: 8)
        var chars = [Float](repeating: 0, count: 8)
        labelPixelSizes = [CGSize](repeating: .zero, count: texts.count)
        var x = 0, y = 0, shelf = 0
        for (i, text) in texts.enumerated().prefix(8) {
            let font = TextRaster.font(text.font, size: CGFloat(text.size) * scale, weight: text.weight)
            let maxWidth = min(CGFloat(text.maxWidth ?? 2000) * scale, CGFloat(atlas.width - 4))
            let shown = Self.fit(strings[i], font: font, maxWidth: maxWidth)
            guard !shown.isEmpty else { continue }
            let l = TextRaster.line(shown, font: font, maxWidth: .greatestFiniteMagnitude)
            var ascent: CGFloat = 0, descent: CGFloat = 0
            CTLineGetTypographicBounds(l.line, &ascent, &descent, nil)
            let w = Int(ceil(l.width)) + 2, h = Int(ceil(ascent + descent)) + 2
            if x + w > atlas.width { x = 0; y += shelf; shelf = 0 }
            guard w <= atlas.width, y + h <= atlas.height else { continue }
            canvas.draw(l.line, x: CGFloat(x) + 1, topY: CGFloat(y), rowHeight: CGFloat(h))
            rects[i] = SIMD4(Float(x) / Float(atlas.width), Float(y) / Float(atlas.height),
                             Float(w) / Float(atlas.width), Float(h) / Float(atlas.height))
            labelPixelSizes[i] = CGSize(width: CGFloat(w), height: CGFloat(h))
            // Where each character ends, across the text's width.
            var n = 0
            var utf16 = 0
            for ch in shown.prefix(Self.metaWidth) {
                utf16 += String(ch).utf16.count
                let end = CTLineGetOffsetForStringIndex(l.line, utf16, nil)
                meta[i * Self.metaWidth + n] = Float(min(max((end + 1) / CGFloat(w), 0), 1))
                n += 1
            }
            chars[i] = Float(shown.count)
            shelf = max(shelf, h)
            x += w
        }
        out.labelRects = rects
        out.labelChars = [SIMD4(chars[0], chars[1], chars[2], chars[3]), SIMD4(chars[4], chars[5], chars[6], chars[7])]
        out.labelAtlas = canvas.pixels
        out.labelMeta = meta
    }

    /// `text` cut with "…" (counting as one character) until it fits.
    private static func fit(_ text: String, font: CTFont, maxWidth: CGFloat) -> String {
        let capped = text.count > 255 ? String(text.prefix(254)) + "…" : text
        func width(_ s: String) -> CGFloat { TextRaster.line(s, font: font, maxWidth: .greatestFiniteMagnitude).width }
        if width(capped) <= maxWidth { return capped }
        var lo = 0, hi = capped.count
        while lo < hi {                      // the most characters that fit with the ellipsis
            let mid = (lo + hi + 1) / 2
            if width(String(capped.prefix(mid)) + "…") <= maxWidth { lo = mid } else { hi = mid - 1 }
        }
        return String(capped.prefix(lo)) + "…"
    }

    private func resolve(_ template: String, heard: AudioFeatures, position: Double, duration: Double) -> String {
        let chars = Array(template)
        var result = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "{", i + 1 < chars.count, chars[i + 1] == "{" { result.append("{"); i += 2; continue }
            if c == "}", i + 1 < chars.count, chars[i + 1] == "}" { result.append("}"); i += 2; continue }
            if c == "{", let close = chars[(i + 1)...].firstIndex(of: "}") {
                result += value(String(chars[(i + 1)..<close]), heard: heard, position: position, duration: duration)
                i = close + 1
                continue
            }
            result.append(c)
            i += 1
        }
        return result
    }

    private func value(_ name: String, heard: AudioFeatures, position: Double, duration: Double) -> String {
        let t = nowPlaying.track
        switch name {
        case "title": return t?.title ?? ""
        case "artist": return t?.artist ?? ""
        case "album": return t?.album ?? ""
        case "context": return ""
        case "elapsed": return Self.clock(position)
        case "remaining": return duration > 0 ? "-" + Self.clock(max(duration - position, 0)) : ""
        case "duration": return duration > 0 ? Self.clock(duration) : ""
        case "progress": return duration > 0 ? String(Int((position / duration * 100).rounded())) : "0"
        case "bpm": return heard.bpm > 0 ? String(Int(heard.bpm.rounded())) : ""
        case "key":
            guard let top = heard.key.max(), top > 0.01, let i = heard.key.firstIndex(of: top) else { return "" }
            return Self.keyNames[i]
        case "lyricLine", "nextLyricLine":
            let lines = lyrics.lines
            let idx = lines.lastIndex { $0.start <= position } ?? -1
            let pick = name == "lyricLine" ? idx : idx + 1
            return lines.indices.contains(pick) ? lines[pick].text : ""
        case "time": return Date().formatted(date: .omitted, time: .shortened)
        case "date": return Date().formatted(date: .abbreviated, time: .omitted)
        default: return ""
        }
    }

    private static func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}
