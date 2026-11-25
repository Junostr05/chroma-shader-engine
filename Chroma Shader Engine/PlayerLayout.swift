import CoreGraphics

/// The ids of the player's elements (CHROMA_ELEMENT_* in the shaders).
enum Element {
    static let cover = 0, title = 1, artist = 2, context = 3, close = 4, more = 5, progress = 6, knob = 7
    static let elapsed = 8, remaining = 9, play = 10, previous = 11, next = 12, shuffle = 13, repeatMode = 14
    static let like = 15, lyrics = 16, queue = 17, devices = 18, share = 19, controls = 20, lyricsCard = 21
    static let count = 32
}

/// Where the player puts its elements, in points with the origin at the top left. An element that is
/// not in `rects` is not there.
struct PlayerLayout {
    var rects: [Int: CGRect] = [:]
    /// The cover's square at its full (playing) size, which `focus` and `focusRadius` follow.
    var coverFull = CGRect.zero

    static func compute(size: CGSize, insets: Insets, playing: Bool, progress: Double) -> PlayerLayout {
        let w = size.width, h = size.height
        let landscape = w > h
        let side: CGFloat = w >= 600 ? 40 : 24
        var l = PlayerLayout()

        l.rects[Element.close] = CGRect(x: 16 + insets.left, y: insets.top + 4, width: 44, height: 44)
        l.rects[Element.more] = CGRect(x: w - 16 - insets.right - 44, y: insets.top + 4, width: 44, height: 44)

        // The column that holds the title, the progress and the buttons. It is laid out from the bottom up (portrait) or
        // centred against the cover (landscape), with the gaps growing on taller screens, so it fits an iPhone and an iPad.
        let u = min(max(h / 874, 1), 1.35)
        var x0 = insets.left + side
        var colW = w - insets.left - insets.right - 2 * side
        var titleY: CGFloat
        var rowY = h - insets.bottom - 56
        if landscape {
            let avail = h - insets.top - insets.bottom - 40
            let coverSide = min(avail - 24, w * 0.40)
            l.coverFull = CGRect(x: x0, y: insets.top + 20 + (avail - coverSide) / 2, width: coverSide, height: coverSide)
            x0 = x0 + coverSide + 40
            colW = w - insets.right - side - x0
            // Title down to the buttons, as one block, centred on the cover.
            titleY = l.coverFull.midY - (158 * u + 36) / 2
            rowY = min(rowY, l.coverFull.maxY + 30)
            l.rects[Element.context] = CGRect(x: x0, y: insets.top + 14, width: colW, height: 24)
        } else {
            titleY = rowY - 228 * u
            let top = insets.top + 64
            let free = max(titleY - 28 - top, 0)
            let coverSide = min(colW, free)
            l.coverFull = CGRect(x: (w - coverSide) / 2, y: top + (free - coverSide) / 2, width: coverSide, height: coverSide)
            l.rects[Element.context] = CGRect(x: 72 + insets.left, y: insets.top + 14,
                                             width: w - 144 - insets.left - insets.right, height: 24)
        }
        // While paused the app shows the cover at 0.84 of its size about its centre.
        let s: CGFloat = playing ? 1 : 0.84
        l.rects[Element.cover] = CGRect(x: l.coverFull.midX - l.coverFull.width * s / 2,
                                        y: l.coverFull.midY - l.coverFull.height * s / 2,
                                        width: l.coverFull.width * s, height: l.coverFull.height * s)

        l.rects[Element.title] = CGRect(x: x0, y: titleY, width: colW - 52, height: 30)
        l.rects[Element.artist] = CGRect(x: x0, y: titleY + 32, width: colW - 52, height: 22)
        l.rects[Element.like] = CGRect(x: x0 + colW - 44, y: titleY + 4, width: 44, height: 44)

        let progressY = titleY + 84 * u
        l.rects[Element.progress] = CGRect(x: x0, y: progressY, width: colW, height: 6)
        let frac = CGFloat(min(max(progress, 0), 1))
        l.rects[Element.knob] = CGRect(x: x0 + colW * frac - 8, y: progressY + 3 - 8, width: 16, height: 16)
        l.rects[Element.elapsed] = CGRect(x: x0, y: progressY + 16, width: 52, height: 16)
        l.rects[Element.remaining] = CGRect(x: x0 + colW - 52, y: progressY + 16, width: 52, height: 16)

        let cx = x0 + colW / 2
        let cy = progressY + 74 * u
        let outer = min(156, colW / 2 - 22)
        l.rects[Element.play] = CGRect(x: cx - 36, y: cy - 36, width: 72, height: 72)
        l.rects[Element.previous] = CGRect(x: cx - outer * 0.52 - 24, y: cy - 24, width: 48, height: 48)
        l.rects[Element.next] = CGRect(x: cx + outer * 0.52 - 24, y: cy - 24, width: 48, height: 48)
        l.rects[Element.shuffle] = CGRect(x: cx - outer - 22, y: cy - 22, width: 44, height: 44)
        l.rects[Element.repeatMode] = CGRect(x: cx + outer - 22, y: cy - 22, width: 44, height: 44)
        l.rects[Element.controls] = CGRect(x: cx - outer - 22, y: cy - 44, width: 2 * (outer + 22), height: 88)

        let step = (colW - 44) / 3
        l.rects[Element.devices] = CGRect(x: x0, y: rowY, width: 44, height: 44)
        l.rects[Element.lyrics] = CGRect(x: x0 + step, y: rowY, width: 44, height: 44)
        l.rects[Element.queue] = CGRect(x: x0 + 2 * step, y: rowY, width: 44, height: 44)
        l.rects[Element.share] = CGRect(x: x0 + 3 * step, y: rowY, width: 44, height: 44)
        return l
    }
}
