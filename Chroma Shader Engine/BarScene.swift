import CoreGraphics
import Foundation
import QuartzCore
import Observation
import simd

/// The tab bar's element ids (C3 of the contract).
nonisolated enum BarElement {
    static let capsule = 0, cover = 1, title = 2, artist = 3, progress = 4, play = 5, previous = 6, next = 7
    static let like = 8, lyrics = 9, queue = 10, devices = 11, shuffle = 12, repeatMode = 13, info = 14
    static let island = 16, tab = 22, lit = 28, bubble = 29, lens = 30
}

/// A button the mini player capsule can show.
nonisolated enum BarButton: String, CaseIterable, Identifiable {
    case play, like, devices, next, previous, shuffle, repeatMode, lyrics, queue, info

    var id: String { rawValue }

    var element: Int {
        switch self {
        case .play: BarElement.play
        case .like: BarElement.like
        case .devices: BarElement.devices
        case .next: BarElement.next
        case .previous: BarElement.previous
        case .shuffle: BarElement.shuffle
        case .repeatMode: BarElement.repeatMode
        case .lyrics: BarElement.lyrics
        case .queue: BarElement.queue
        case .info: BarElement.info
        }
    }

    @MainActor var name: String {
        switch self {
        case .play: tr("Play / Pause", "Wiedergabe / Pause")
        case .like: tr("Like", "Gefällt mir")
        case .devices: tr("Devices", "Geräte")
        case .next: tr("Next", "Weiter")
        case .previous: tr("Previous", "Zurück")
        case .shuffle: tr("Shuffle", "Zufall")
        case .repeatMode: tr("Repeat", "Wiederholen")
        case .lyrics: tr("Lyrics", "Songtext")
        case .queue: tr("Queue", "Warteschlange")
        case .info: tr("Info", "Info")
        }
    }
}

/// A damped spring, the way the bar's pieces move.
nonisolated struct Spring {
    var value: Double
    var target: Double
    private var velocity = 0.0
    var response: Double
    var damping: Double

    init(_ value: Double, response: Double = 0.4, damping: Double = 0.8) {
        self.value = value
        target = value
        self.response = response
        self.damping = damping
    }

    mutating func step(_ dt: Double) {
        let omega = 2 * Double.pi / response
        // Small steps keep it stable at any frame rate.
        let n = max(Int((dt / 0.004).rounded(.up)), 1)
        let h = dt / Double(n)
        for _ in 0..<n {
            velocity += (-omega * omega * (value - target) - 2 * damping * omega * velocity) * h
            value += velocity * h
        }
        if abs(value - target) < 0.0005 && abs(velocity) < 0.005 { value = target; velocity = 0 }
    }

    var settled: Bool { value == target }
}

/// One piece of glass, in screen points (top left origin).
nonisolated struct GlassPiece: Equatable {
    var rect: CGRect
    var radius: CGFloat
    var alpha: CGFloat = 1
    /// 0 a plain piece, 1 the selection bubble, 2 the press lens.
    var kind: Int = 0
}

/// Everything about the bar for one drawn frame.
nonisolated struct BarSnapshot {
    /// The canvas in screen points, top left origin.
    var canvas = CGRect.zero
    var screen = CGSize.zero
    var scroll: CGFloat = 0
    /// Screen rects (top left origin) of the elements that exist, by id, with radius and visibility.
    var rects: [Int: CGRect] = [:]
    var radii = [Float](repeating: 0, count: 32)
    var states = [SIMD4<Float>](repeating: .zero, count: 32)
    var glass: [GlassPiece] = []
    var contracted: Float = 0
    var handOff: Float = 0
    var shown: Float = 1
    var barRect = SIMD4<Float>.zero                    // canvas points, bottom left origin
    var tab = SIMD4<Float>(-1, 0, 10000, 0)
    var press = SIMD4<Float>(-1, 10000, 0, 0)
    var morph = SIMD4<Float>(0, 10000, 0, 0)
    var info = SIMD4<Float>(0, 0, -1, 0)
    var trackInfo = SIMD4<Float>(10000, 0, 0, 0)
    var touch = TouchFrame()
    var overflow: Float = 24
    /// Whether anything is still moving (an idle bar keeps drawing until it is at rest).
    var moving = false
}

/// The tab bar mock-up: where its pieces are, how they move, and what the pointer does to them.
@MainActor @Observable
final class BarScene {
    static let tabCount = 3

    // What the inspector sets.
    var capsuleShown = true { didSet { wake() } }
    var buttons: Set<BarButton> = [.devices, .like, .play] { didSet { wake() } }
    var progressShown = false { didSet { wake() } }
    var contractedTarget = false { didSet { if contractedTarget != oldValue { morphChanged = true; wake() } } }
    var shrinkOnScroll = true { didSet { wake() } }
    var slidAway = false { didSet { wake() } }
    var handOff = 0.0 { didSet { wake() } }
    var reduceMotion = false { didSet { wake() } }
    var hiddenLayers: Set<BarLayer> = [] { didSet { wake() } }

    // What happens by use.
    private(set) var litTab = 0
    var liked = false
    var shuffleOn = false
    var repeatMode = 0.0

    /// Until when something the user did keeps an idle bar drawing.
    @ObservationIgnored private(set) var wakeUntil = 0.0
    func wake() { wakeUntil = CACurrentMediaTime() + 3 }

    @ObservationIgnored let touches = TouchTracker()
    @ObservationIgnored weak var nowPlaying: NowPlayingService?
    @ObservationIgnored var overflow = 24
    @ObservationIgnored private(set) var scroll: CGFloat = 0
    @ObservationIgnored private var contraction = Spring(0, response: 0.45, damping: 0.82)
    @ObservationIgnored private var bubble = Spring(0, response: 0.35, damping: 0.74)
    @ObservationIgnored private var slide = Spring(1, response: 0.4, damping: 0.9)
    @ObservationIgnored private var lens = Spring(0, response: 0.22, damping: 0.9)
    @ObservationIgnored private var lensX = 0.0
    @ObservationIgnored private var pressed = [Float](repeating: 0, count: 32)
    @ObservationIgnored private var lastPress = [Double](repeating: -10000, count: 32)
    @ObservationIgnored private var morphChanged = false
    @ObservationIgnored private var morphTime = -10000.0
    @ObservationIgnored private var morphCount: Float = 0
    @ObservationIgnored private var tabFrom: Float = -1
    @ObservationIgnored private var tabTime = -10000.0
    @ObservationIgnored private var tabCountChanges: Float = 0
    @ObservationIgnored private var pressElement: Float = -1
    @ObservationIgnored private var pressTime = -10000.0
    @ObservationIgnored private var pressCount: Float = 0
    @ObservationIgnored private var wasPlaying: Bool?
    @ObservationIgnored private var playFlipTime = -10000.0
    @ObservationIgnored private var playFlips: Float = 0
    @ObservationIgnored private var mouseSlot: Int?
    @ObservationIgnored private var downPoint = CGPoint.zero
    /// The last frame's pieces, for hit testing.
    @ObservationIgnored private(set) var last = BarSnapshot()

    private var hasTrack: Bool { true }          // the mock always has a track: the inspector hides the capsule instead
    private var isPlaying: Bool { nowPlaying?.track == nil ? true : (nowPlaying?.playing ?? true) }

    /// Frame 0 again (a new shader): counters count from the shader's load.
    func resetCounters() {
        tabCountChanges = 0; tabFrom = -1; tabTime = -10000
        pressCount = 0; pressElement = -1; pressTime = -10000
        morphCount = 0; morphTime = -10000
        playFlips = 0; playFlipTime = -10000; wasPlaying = nil
        lastPress = [Double](repeating: -10000, count: 32)
    }

    // MARK: geometry

    private struct Pieces {
        var capsule: CGRect
        var island0: CGRect
        var island1: CGRect
        var tabs: [CGRect]
        /// How visible each tab is (the unlit ones of island 0 go away as it contracts).
        var tabAlpha: [CGFloat]
    }

    private static let side: CGFloat = 21, islandHeight: CGFloat = 62, capsuleHeight: CGFloat = 48, gap: CGFloat = 8

    private func pieces(screen: CGSize, landscape: Bool, bottom: CGFloat, left: CGFloat, right: CGFloat, contracted c: CGFloat) -> Pieces {
        let side = Self.side, ih = Self.islandHeight, ch = Self.capsuleHeight, gap = Self.gap
        let x0 = max(side, left), x1 = screen.width - max(side, right)
        let islandY = screen.height - max(bottom, 0) - ih
        let island1 = CGRect(x: x1 - ih, y: islandY, width: ih, height: ih)
        let fullWidth = x1 - x0 - ih - gap
        func tabsIn(_ island: CGRect) -> [CGRect] {
            let w = (island.width - 9) / 2
            return [CGRect(x: island.minX + 4.5, y: island.minY + 4, width: w, height: ih - 8),
                    CGRect(x: island.minX + 4.5 + w, y: island.minY + 4, width: w, height: ih - 8)]
        }
        let circleTab = CGRect(x: island1.minX + 4, y: island1.minY + 4, width: ih - 8, height: ih - 8)

        if landscape {
            // One row: island 0, the capsule, island 1.
            let island0 = CGRect(x: x0, y: islandY, width: 200, height: ih)
            let capsule = CGRect(x: island0.maxX + gap, y: islandY + (ih - ch) / 2, width: island1.minX - island0.maxX - 2 * gap, height: ch)
            return Pieces(capsule: capsule, island0: island0, island1: island1, tabs: tabsIn(island0) + [circleTab], tabAlpha: [1, 1, 1])
        }

        func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
            CGRect(x: a.minX + (b.minX - a.minX) * t, y: a.minY + (b.minY - a.minY) * t,
                   width: a.width + (b.width - a.width) * t, height: a.height + (b.height - a.height) * t)
        }
        // Expanded: the capsule above the islands. Contracted: island 0 shrinks to a circle with the lit tab (an
        // estimate: no picture of it) and the capsule moves down between the two circles.
        let open0 = CGRect(x: x0, y: islandY, width: fullWidth, height: ih)
        let small0 = CGRect(x: x0, y: islandY, width: ih, height: ih)
        let openCapsule = CGRect(x: x0, y: islandY - gap - ch, width: x1 - x0, height: ch)
        let smallCapsule = CGRect(x: x0 + ih + gap, y: islandY + (ih - ch) / 2, width: x1 - x0 - 2 * (ih + gap), height: ch)
        let island0 = mix(open0, small0, c)
        let keep = litTab < 2 ? litTab : 0
        let smallTab = CGRect(x: small0.minX + 4, y: small0.minY + 4, width: ih - 8, height: ih - 8)
        var tabs = tabsIn(open0)
        var alpha: [CGFloat] = [1, 1, 1]
        for i in 0..<2 {
            if i == keep {
                tabs[i] = mix(tabs[i], smallTab, c)
            } else {
                alpha[i] = max(0, 1 - c * 1.6)
                tabs[i] = mix(tabs[i], smallTab, c)
            }
        }
        return Pieces(capsule: mix(openCapsule, smallCapsule, c), island0: island0, island1: island1, tabs: tabs + [circleTab], tabAlpha: alpha)
    }

    /// The canvas: the host's full width from the highest piece of both layouts (minus `overflow`) to the screen's edge.
    private func canvas(screen: CGSize, landscape: Bool, bottom: CGFloat) -> CGRect {
        let islandTop = screen.height - bottom - Self.islandHeight
        let top = (capsuleShown && !landscape ? islandTop - Self.gap - Self.capsuleHeight : islandTop) - CGFloat(overflow)
        return CGRect(x: 0, y: top, width: screen.width, height: screen.height - top)
    }

    /// The capsule's own parts, right to left; parts without room are dropped.
    private func capsuleParts(_ capsule: CGRect) -> [Int: CGRect] {
        var parts: [Int: CGRect] = [:]
        let cover = CGRect(x: capsule.minX + 4.5, y: capsule.midY - 19.5, width: 39, height: 39)
        parts[BarElement.cover] = cover
        let order: [BarButton] = [.play, .like, .devices, .next, .previous, .shuffle, .repeatMode, .lyrics, .queue, .info]
        var centre = capsule.maxX - 23.4
        var textRight = capsule.maxX - 12
        for button in order where buttons.contains(button) {
            let rect = CGRect(x: centre - 17, y: capsule.midY - 17, width: 34, height: 34)
            guard rect.minX - (capsule.minX + 54) >= 70 else { break }
            parts[button.element] = rect
            textRight = rect.minX - 4
            centre -= 36.3
        }
        let textX = capsule.minX + 54
        let textWidth = max(textRight - textX, 0)
        if textWidth > 20 {
            parts[BarElement.title] = CGRect(x: textX, y: capsule.minY + 6, width: textWidth, height: 19)
            parts[BarElement.artist] = CGRect(x: textX, y: capsule.minY + 25, width: textWidth, height: 16)
            if progressShown {
                parts[BarElement.progress] = CGRect(x: textX, y: capsule.maxY - 5, width: textWidth, height: 2)
            }
        }
        return parts
    }

    private func radius(_ id: Int, _ rect: CGRect) -> CGFloat {
        switch id {
        case BarElement.progress: 1
        case BarElement.title, BarElement.artist: 4
        default: min(rect.width, rect.height) / 2
        }
    }

    // MARK: pointer

    /// The smallest element under a point that a finger can press.
    func element(at p: CGPoint) -> Int {
        var best = -1
        var area = CGFloat.infinity
        for (id, rect) in last.rects where ![BarElement.lit, BarElement.bubble, BarElement.lens].contains(id) {
            if rect.contains(p), rect.width * rect.height < area, last.states[id].x > 0.5 {
                best = id
                area = rect.width * rect.height
            }
        }
        return best
    }

    private func uv(_ p: CGPoint) -> SIMD2<Float> {
        let c = last.canvas
        guard c.width > 0, c.height > 0 else { return .zero }
        return SIMD2(Float((p.x - c.minX) / c.width), Float((c.maxY - p.y) / c.height))
    }

    private func tabElement(_ id: Int) -> Int? {
        (BarElement.tab..<BarElement.tab + Self.tabCount).contains(id) ? id - BarElement.tab : nil
    }

    func pointerDown(_ p: CGPoint, now: Double) {
        wake()
        downPoint = p
        guard last.canvas.contains(p) else { mouseSlot = nil; return }
        touches.pointsPerUV = SIMD2(Float(last.canvas.width), Float(last.canvas.height))
        let el = element(at: p)
        mouseSlot = touches.down(at: uv(p), element: el, now: now)
        guard el >= 0 else { return }
        lastPress[el] = now
        pressElement = Float(el); pressTime = now; pressCount += 1
        if tabElement(el) != nil || el == BarElement.island || el == BarElement.island + 1 {
            lens.target = 1
            lensX = Double(p.x)
        }
    }

    func pointerDragged(_ p: CGPoint, now: Double) {
        if let slot = mouseSlot { touches.move(slot: slot, to: uv(p), now: now) }
        if lens.target > 0 { lensX = Double(p.x) }
    }

    func pointerUp(_ p: CGPoint, now: Double) {
        wake()
        let wasScrubbing = lens.target > 0
        lens.target = 0
        guard let slot = mouseSlot else { return }
        mouseSlot = nil
        let result = touches.up(slot: slot, at: uv(p), now: now)
        // A tap picks, and so does lifting after a scrub along the tabs.
        if wasScrubbing {
            if let tab = tabElement(element(at: p)) { select(tab, now: now) }
        } else if result.isTap {
            tap(result.element, now: now)
        }
    }

    func scroll(by delta: CGFloat) {
        wake()
        let before = scroll
        scroll = min(max(scroll + delta, 0), 900)
        if shrinkOnScroll, scroll != before {
            if delta > 2 { contractedTarget = true } else if delta < -2 { contractedTarget = false }
        }
    }

    func select(_ tab: Int, now: Double) {
        guard tab != litTab, (0..<Self.tabCount).contains(tab) else { return }
        tabFrom = Float(litTab)
        litTab = tab
        tabTime = now
        tabCountChanges += 1
    }

    private func tap(_ element: Int, now: Double) {
        if let tab = tabElement(element) {
            // A tap on the contracted circle opens the bar again.
            if contractedTarget && tab == litTab { contractedTarget = false } else { select(tab, now: now) }
            return
        }
        switch element {
        case BarElement.play: nowPlaying?.playPause()
        case BarElement.next: nowPlaying?.nextTrack()
        case BarElement.previous: nowPlaying?.previousTrack()
        case BarElement.like: liked.toggle()
        case BarElement.shuffle: shuffleOn.toggle()
        case BarElement.repeatMode: repeatMode = repeatMode == 0 ? 0.5 : (repeatMode == 0.5 ? 1 : 0)
        default: break
        }
    }

    // MARK: per frame

    func step(profile: DeviceProfile, landscape: Bool, deltaTime dt: Float, now: Double, progress: Double) -> BarSnapshot {
        // The bar is a phone's: an iPad shows none, so the first phone stands in.
        let device = profile.isTablet ? DeviceProfile.all[0] : profile
        let screen = device.size(landscape: landscape)
        let insets = device.insets(landscape: landscape)
        let step = Double(dt)

        let playing = isPlaying
        if let was = wasPlaying, was != playing { playFlipTime = now; playFlips += 1 }
        wasPlaying = playing
        if morphChanged { morphChanged = false; morphTime = now; morphCount += 1 }

        contraction.target = contractedTarget && !landscape ? 1 : 0
        slide.target = slidAway ? 0 : 1
        let onlyTwo = litTab < 2
        bubble.target = Double(litTab)
        if reduceMotion {
            contraction.value = contraction.target
            slide.value = slide.target
            bubble.value = bubble.target
        } else {
            contraction.step(step)
            slide.step(step)
            bubble.step(step)
        }
        lens.step(step)

        let c = CGFloat(min(max(contraction.value, 0), 1))
        let bottom = landscape ? max(insets.bottom, 8) : Self.side
        var p = pieces(screen: screen, landscape: landscape, bottom: bottom, left: insets.left, right: insets.right, contracted: c)
        var s = BarSnapshot()
        s.screen = screen
        s.scroll = scroll
        s.overflow = Float(overflow)
        s.canvas = canvas(screen: screen, landscape: landscape, bottom: bottom)

        // Slid away, everything moves down together and fades.
        let shown = CGFloat(min(max(slide.value, 0), 1))
        let drop = (1 - shown) * (s.canvas.height + 10)
        func moved(_ r: CGRect) -> CGRect { r.offsetBy(dx: 0, dy: drop) }
        p.capsule = moved(p.capsule); p.island0 = moved(p.island0); p.island1 = moved(p.island1); p.tabs = p.tabs.map(moved)

        let open = CGFloat(min(max(handOff, 0), 1))

        func add(_ id: Int, _ rect: CGRect, visible: CGFloat, on: Float, radius r: CGFloat? = nil) {
            let down = touches.slots.contains { $0.isDown && $0.element == id }
            let target: Float = down ? 1 : 0
            pressed[id] += (target - pressed[id]) * (1 - exp(-dt / (target > pressed[id] ? 0.017 : 0.083)))
            guard visible > 0.01 else { return }
            s.rects[id] = rect
            s.radii[id] = Float(r ?? radius(id, rect))
            let since = lastPress[id] < -9000 ? 10000 : Float(now - lastPress[id])
            s.states[id] = SIMD4(Float(visible), pressed[id], on, since)
        }

        let capsuleVisible: CGFloat = capsuleShown ? shown : 0
        let parts = capsuleParts(p.capsule)
        if capsuleShown {
            // While the player opens from the capsule its elements are not on screen as themselves.
            let visible: CGFloat = open > 0.001 ? 0 : capsuleVisible
            add(BarElement.capsule, p.capsule, visible: visible, on: playing ? 1 : 0)
            for (id, rect) in parts {
                let on: Float
                switch id {
                case BarElement.play: on = playing ? 1 : 0
                case BarElement.like: on = liked ? 1 : 0
                case BarElement.shuffle: on = shuffleOn ? 1 : 0
                case BarElement.repeatMode: on = Float(repeatMode)
                case BarElement.progress: on = Float(progress)
                default: on = 0
                }
                add(id, rect, visible: visible, on: on)
            }
        }
        add(BarElement.island, p.island0, visible: shown, on: litTab < 2 ? 1 : 0)
        add(BarElement.island + 1, p.island1, visible: shown, on: litTab == 2 ? 1 : 0)
        let kept = onlyTwo ? litTab : 0
        for i in 0..<Self.tabCount {
            let alpha = p.tabAlpha[i] * (i < 2 && c > 0.99 && i != kept ? 0 : 1)
            add(BarElement.tab + i, p.tabs[i], visible: alpha * shown, on: i == litTab ? 1 : 0)
        }

        // The bubble springs between tabs; the lit tab's box is where it is going.
        let b = min(max(bubble.value, -0.1), Double(Self.tabCount - 1) + 0.1)
        let lower = Int(max(0, min(Double(Self.tabCount - 1), b.rounded(.down))))
        let upper = min(lower + 1, Self.tabCount - 1)
        let f = CGFloat(b - Double(lower))
        let a = p.tabs[lower], z = p.tabs[upper]
        let bubbleRect = CGRect(x: a.minX + (z.minX - a.minX) * f, y: a.minY + (z.minY - a.minY) * f,
                                width: a.width + (z.width - a.width) * f, height: a.height + (z.height - a.height) * f)
        add(BarElement.lit, p.tabs[litTab], visible: shown, on: 1)
        add(BarElement.bubble, bubbleRect, visible: shown, on: 0)

        let lensAmount = CGFloat(min(max(lens.value, 0), 1))
        var lensRect = CGRect.zero
        if lensAmount > 0.01 {
            let island = lensX > Double(p.island1.minX) ? p.island1 : p.island0
            let width = min(p.tabs[0].width, island.width) * (1 + 0.12 * lensAmount)
            let height = (Self.islandHeight - 8) * (1 + 0.22 * lensAmount)
            let x = min(max(CGFloat(lensX), island.minX + width / 2 - 6), max(island.maxX - width / 2 + 6, island.minX + width / 2 - 6))
            lensRect = CGRect(x: x - width / 2, y: island.midY - height / 2, width: width, height: height)
            add(BarElement.lens, lensRect, visible: lensAmount, on: 0)
        }

        // Glass, back to front.
        if capsuleShown {
            if open > 0.001 {
                // The player opening over the bar: the capsule grows to the whole screen.
                let full = CGRect(origin: .zero, size: screen)
                let r = CGRect(x: p.capsule.minX * (1 - open), y: p.capsule.minY * (1 - open),
                               width: p.capsule.width + (full.width - p.capsule.width) * open,
                               height: p.capsule.height + (full.height - p.capsule.height) * open)
                s.glass.append(GlassPiece(rect: r, radius: Self.capsuleHeight / 2 + 30 * open, alpha: capsuleVisible))
            } else {
                s.glass.append(GlassPiece(rect: p.capsule, radius: Self.capsuleHeight / 2, alpha: capsuleVisible))
            }
        }
        s.glass.append(GlassPiece(rect: p.island0, radius: Self.islandHeight / 2, alpha: shown))
        s.glass.append(GlassPiece(rect: p.island1, radius: Self.islandHeight / 2, alpha: shown))
        s.glass.append(GlassPiece(rect: bubbleRect, radius: bubbleRect.height / 2, alpha: shown * (1 - lensAmount), kind: 1))
        if lensAmount > 0.01 { s.glass.append(GlassPiece(rect: lensRect, radius: lensRect.height / 2, alpha: lensAmount, kind: 2)) }

        // The fields of the bar block.
        s.contracted = Float(c)
        s.handOff = Float(open)
        s.shown = Float(shown)
        var box = CGRect.null
        for piece in s.glass where piece.kind == 0 && piece.alpha > 0.01 { box = box.union(piece.rect) }
        if !box.isNull {
            s.barRect = SIMD4(Float(box.minX - s.canvas.minX), Float(s.canvas.maxY - box.maxY), Float(box.width), Float(box.height))
        }
        s.tab = SIMD4(tabFrom, Float(litTab), tabTime < -9000 ? 10000 : Float(now - tabTime), tabCountChanges)
        s.press = SIMD4(pressElement, pressTime < -9000 ? 10000 : Float(now - pressTime), pressCount,
                        touches.slots.contains { $0.isDown } ? 1 : 0)
        s.morph = SIMD4(Float(contraction.target), morphTime < -9000 ? 10000 : Float(now - morphTime), morphCount, 0)
        s.info = SIMD4(Float(Self.tabCount), 2, Float(litTab), hasTrack ? 1 : 0)
        s.trackInfo = SIMD4(playFlipTime < -9000 ? 10000 : Float(now - playFlipTime), playFlips, liked ? 1 : 0, 0)
        touches.pointsPerUV = SIMD2(Float(s.canvas.width), Float(s.canvas.height))
        s.touch = touches.frame(now: now, deltaTime: dt)
        s.moving = !contraction.settled || !slide.settled || !bubble.settled || !lens.settled
        last = s
        return s
    }

    /// The snapshot as the fields shaders share with the player: element rects in the canvas' uv, focus, safe area.
    func playerFrame(_ s: BarSnapshot, profile: DeviceProfile, landscape: Bool, tilt: CGPoint) -> PlayerFrame {
        var f = PlayerFrame()
        let c = s.canvas
        let w = Float(c.width), h = Float(c.height)
        guard w > 0, h > 0 else { return f }
        func uvRect(_ r: CGRect) -> SIMD4<Float> {
            SIMD4(Float(r.minX - c.minX) / w, Float(c.maxY - r.maxY) / h, Float(r.width) / w, Float(r.height) / h)
        }
        for (id, r) in s.rects { f.rects[id] = uvRect(r); f.states[id] = s.states[id] }
        let focus = s.rects[BarElement.capsule] ?? s.rects[BarElement.lit]
        if let focus {
            let u = uvRect(focus)
            f.focus = SIMD2(u.x + u.z / 2, u.y + u.w / 2)
        } else {
            f.focus = SIMD2(0.5, 0.5)
        }
        f.focusRadius = s.rects[BarElement.capsule].map { Float($0.height / 2) / (min(w, h) / 2) } ?? 0.3
        let device = profile.isTablet ? DeviceProfile.all[0] : profile
        let insets = device.insets(landscape: landscape)
        f.safeArea = SIMD4(0, Float(insets.right) / w, Float(insets.bottom) / h, Float(insets.left) / w)
        f.aspectRatio = w / h
        f.landscape = landscape ? 1 : 0
        f.tilt = SIMD2(Float(tilt.x), Float(tilt.y))
        f.touch = s.touch
        return f
    }
}
