import CoreGraphics
import Foundation
import Observation
import simd

/// What the player and the device tell the shader this frame.
struct PlayerFrame {
    var focus = SIMD2<Float>(0.5, 0.5)
    var focusRadius: Float = 0.7
    var rects = [SIMD4<Float>](repeating: .zero, count: Element.count)
    var states = [SIMD4<Float>](repeating: .zero, count: Element.count)
    var safeArea = SIMD4<Float>.zero          // top, right, bottom, left, in uv
    var isTablet: Float = 0
    var aspectRatio: Float = 1
    var landscape: Float = 0
    var pixelsPerPoint: Float = 2
    var tilt = SIMD2<Float>.zero
    var touch = TouchFrame()
}

/// The player mockup: the device it pretends to be, where its elements are, what the fingers did and what the
/// buttons do. The shader sees it through `frameData`; the overlay draws from `layout()`.
@MainActor @Observable
final class PlayerModel {
    var profile = DeviceProfile.all[0]
    var landscape = false
    /// Simulated phone tilt, -1...1: x > 0 the right side went down, y > 0 the top went down.
    var tilt = CGPoint.zero
    var shuffleOn = false
    var repeatMode = 0.0                 // 0 off, 0.5 the list, 1 the track
    var liked = false
    var lyricsShown = false
    var dragging = false
    var dragFraction = 0.0

    @ObservationIgnored let touches = TouchTracker()
    @ObservationIgnored weak var nowPlaying: NowPlayingService?
    @ObservationIgnored private var pressed = [Float](repeating: 0, count: Element.count)
    @ObservationIgnored private var onEased = [Float](repeating: 0, count: Element.count)
    @ObservationIgnored private var lastPress = [Double](repeating: -10000, count: Element.count)
    @ObservationIgnored private var mouseSlots: [Int] = []

    var pointsSize: CGSize { profile.size(landscape: landscape) }
    var insets: Insets { profile.insets(landscape: landscape) }
    var aspect: CGFloat { pointsSize.width / pointsSize.height }

    private var isPlaying: Bool { nowPlaying?.track == nil ? true : (nowPlaying?.playing ?? true) }

    private var shownProgress: Double {
        if dragging { return dragFraction }
        guard let np = nowPlaying, let d = np.track?.duration, d > 0 else { return 0 }
        return min(np.currentPosition() / d, 1)
    }

    func layout() -> PlayerLayout {
        PlayerLayout.compute(size: pointsSize, insets: insets, playing: isPlaying, progress: shownProgress)
    }

    /// How pressed an element looks (0...1), for the overlay.
    func pressedAmount(_ id: Int) -> Float { pressed[id] }

    // MARK: pointer (the mouse is a finger; Option adds a second one, mirrored through the centre)

    private func uvPoint(_ uv: SIMD2<Float>) -> CGPoint {
        CGPoint(x: CGFloat(uv.x) * pointsSize.width, y: CGFloat(1 - uv.y) * pointsSize.height)
    }

    /// The smallest element under the finger, -1 for empty space. Small buttons catch a 44-point touch.
    func element(at uv: SIMD2<Float>) -> Int {
        let p = uvPoint(uv)
        var best = -1
        var bestArea = CGFloat.infinity
        for (id, rect) in layout().rects {
            var hit = rect
            if id == Element.progress {
                hit = rect.insetBy(dx: 0, dy: -13)
            } else if ![Element.cover, Element.controls, Element.title, Element.artist, Element.context].contains(id) {
                hit = rect.insetBy(dx: min(0, (rect.width - 44) / 2), dy: min(0, (rect.height - 44) / 2))
            }
            if hit.contains(p), rect.width * rect.height < bestArea {
                best = id
                bestArea = rect.width * rect.height
            }
        }
        return best
    }

    func pointerDown(_ uv: SIMD2<Float>, mirrored: Bool, now: Double) {
        mouseSlots = []
        touches.pointsPerUV = SIMD2(Float(pointsSize.width), Float(pointsSize.height))
        var positions = [uv]
        if mirrored { positions.append(SIMD2(1 - uv.x, 1 - uv.y)) }
        for pos in positions {
            let el = element(at: pos)
            if let slot = touches.down(at: pos, element: el, now: now) {
                mouseSlots.append(slot)
                if el >= 0 { lastPress[el] = now }
                if el == Element.progress || el == Element.knob { beginDrag(pos) }
            }
        }
    }

    func pointerDragged(_ uv: SIMD2<Float>, now: Double) {
        for (i, slot) in mouseSlots.enumerated() {
            let pos = i == 0 ? uv : SIMD2(1 - uv.x, 1 - uv.y)
            touches.move(slot: slot, to: pos, now: now)
        }
        if dragging { updateDrag(uv) }
    }

    func pointerUp(_ uv: SIMD2<Float>, now: Double) {
        for (i, slot) in mouseSlots.enumerated() {
            let pos = i == 0 ? uv : SIMD2(1 - uv.x, 1 - uv.y)
            let r = touches.up(slot: slot, at: pos, now: now)
            if i == 0, r.isTap, r.element >= 0 { handleTap(r.element) }
        }
        mouseSlots = []
        if dragging {
            dragging = false
            if let d = nowPlaying?.track?.duration, d > 0 { nowPlaying?.seek(to: dragFraction * d) }
        }
    }

    private func beginDrag(_ uv: SIMD2<Float>) {
        dragging = true
        updateDrag(uv)
    }

    private func updateDrag(_ uv: SIMD2<Float>) {
        guard let track = layout().rects[Element.progress] else { return }
        dragFraction = Double(min(max((uvPoint(uv).x - track.minX) / track.width, 0), 1))
    }

    private func handleTap(_ element: Int) {
        switch element {
        case Element.play: nowPlaying?.playPause()
        case Element.next: nowPlaying?.nextTrack()
        case Element.previous: nowPlaying?.previousTrack()
        case Element.shuffle: shuffleOn.toggle()
        case Element.repeatMode: repeatMode = repeatMode == 0 ? 0.5 : (repeatMode == 0.5 ? 1 : 0)
        case Element.like: liked.toggle()
        case Element.lyrics: lyricsShown.toggle()
        default: break
        }
    }

    // MARK: per frame

    private func onTarget(_ id: Int, progress: Double) -> Float {
        switch id {
        case Element.cover, Element.play: return isPlaying ? 1 : 0
        case Element.progress: return Float(progress)
        case Element.knob: return dragging ? 1 : 0
        case Element.shuffle: return shuffleOn ? 1 : 0
        case Element.repeatMode: return Float(repeatMode)
        case Element.like: return liked ? 1 : 0
        case Element.lyrics: return lyricsShown ? 1 : 0
        default: return 0
        }
    }

    func frameData(now: Double, deltaTime dt: Float) -> PlayerFrame {
        var f = PlayerFrame()
        let size = pointsSize
        let w = Float(size.width), h = Float(size.height)
        touches.pointsPerUV = SIMD2(w, h)
        let layout = layout()
        let progress = shownProgress

        var down = Set<Int>()
        for s in touches.slots where s.isDown && s.element >= 0 { down.insert(s.element) }
        for id in 0..<Element.count {
            let target: Float = down.contains(id) ? 1 : 0
            pressed[id] += (target - pressed[id]) * (1 - exp(-dt / (target > pressed[id] ? 0.017 : 0.083)))
            let on = onTarget(id, progress: progress)
            onEased[id] = id == Element.progress ? on : onEased[id] + (on - onEased[id]) * (1 - exp(-dt / 0.05))
            guard let r = layout.rects[id] else { continue }
            f.rects[id] = SIMD4(Float(r.minX) / w, 1 - Float(r.maxY) / h, Float(r.width) / w, Float(r.height) / h)
            let since = lastPress[id] < -9000 ? 10000 : Float(now - lastPress[id])
            f.states[id] = SIMD4(1, pressed[id], onEased[id], since)
        }
        let cover = layout.coverFull
        f.focus = SIMD2(Float(cover.midX) / w, 1 - Float(cover.midY) / h)
        f.focusRadius = Float(cover.width) / min(w, h)

        let i = insets
        f.safeArea = SIMD4(Float(i.top) / h, Float(i.right) / w, Float(i.bottom) / h, Float(i.left) / w)
        f.isTablet = profile.isTablet ? 1 : 0
        f.aspectRatio = w / h
        f.landscape = landscape ? 1 : 0
        f.tilt = SIMD2(Float(tilt.x), Float(tilt.y))
        f.touch = touches.frame(now: now, deltaTime: dt)
        return f
    }
}
