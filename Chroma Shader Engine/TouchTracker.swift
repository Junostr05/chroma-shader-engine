import Foundation
import CoreGraphics
import simd

/// What the shaders see of the fingers (frame.touches and friends).
struct TouchFrame {
    var touches = [SIMD4<Float>](repeating: .zero, count: 4)       // x, y in uv, phase, id
    var touchTimes = [SIMD4<Float>](repeating: .zero, count: 4)    // s since down, s since up, velocity x, y
    var tap = SIMD4<Float>(0, 0, 10000, 0)
    var touchCount: Float = 0
    var touchDown: Float = 0
    var sinceTouch: Float = 10000
    var pinch: Float = 1
    var tapCount: Float = 0
    var downCount: Float = 0
    var upCount: Float = 0
    var newTaps: Float = 0
    var newDowns: Float = 0
    var newUps: Float = 0
    var tapElement: Int32 = -1
    var downElement: Int32 = -1
    var touchElements = SIMD4<Int32>(-1, -1, -1, -1)
}

/// Up to four fingers (the mouse is one; Option adds a mirrored second), kept the way the contract describes.
@MainActor
final class TouchTracker {
    struct Slot {
        var id = 0
        var isDown = false
        var phase = 0                 // 0 none, 1 down and still, 2 moved, 3 released
        var pos = SIMD2<Float>.zero   // uv, y up
        var downTime = 0.0
        var upTime = 0.0
        var velocity = SIMD2<Float>.zero
        var element = -1
        var downPoint = CGPoint.zero  // points
        var moved = false
        var lastMove = 0.0
    }

    private(set) var slots = [Slot](repeating: Slot(), count: 4)
    /// The drawn area in points, to measure a tap in points.
    var pointsPerUV = SIMD2<Float>(1, 1)

    private var nextID = 1
    private var tapCount = 0, downCount = 0, upCount = 0
    private var pendingTaps = 0, pendingDowns = 0, pendingUps = 0
    private var lastTap: (pos: SIMD2<Float>, time: Double, point: CGPoint, streak: Int)?
    private var tapElement: Int32 = -1
    private var downElement: Int32 = -1
    private var lastEvent: Double?
    private var pinchBase: Float?
    private var touchDownEase: Float = 0

    var downSlots: [Int] { slots.indices.filter { slots[$0].isDown } }

    private func point(_ uv: SIMD2<Float>) -> CGPoint {
        CGPoint(x: CGFloat(uv.x * pointsPerUV.x), y: CGFloat((1 - uv.y) * pointsPerUV.y))
    }

    /// A finger went down. Returns its slot, or nil when all four are in use.
    func down(at uv: SIMD2<Float>, element: Int, now: Double) -> Int? {
        let free = slots.indices.first { !slots[$0].isDown && slots[$0].phase == 0 }
            ?? slots.indices.filter { !slots[$0].isDown }.min { slots[$0].upTime < slots[$1].upTime }
        guard let i = free else { return nil }
        slots[i] = Slot(id: nextID, isDown: true, phase: 1, pos: uv, downTime: now, upTime: 0, velocity: .zero,
                        element: element, downPoint: point(uv), moved: false, lastMove: now)
        nextID += 1
        downCount += 1; pendingDowns += 1
        downElement = Int32(element)
        lastEvent = now
        if downSlots.count == 2 {
            let d = downSlots
            pinchBase = max(simd_distance(slots[d[0]].pos * pointsPerUV, slots[d[1]].pos * pointsPerUV), 1)
        }
        return i
    }

    func move(slot i: Int, to uv: SIMD2<Float>, now: Double) {
        guard slots.indices.contains(i), slots[i].isDown else { return }
        let dt = Float(max(now - slots[i].lastMove, 0.001))
        let v = (uv - slots[i].pos) / dt
        slots[i].velocity = slots[i].velocity * 0.5 + v * 0.5
        slots[i].pos = uv
        slots[i].moved = true
        slots[i].lastMove = now
        lastEvent = now
    }

    /// A finger lifted. Returns whether it was a tap, and the element it went down on.
    @discardableResult
    func up(slot i: Int, at uv: SIMD2<Float>, now: Double) -> (isTap: Bool, element: Int) {
        guard slots.indices.contains(i), slots[i].isDown else { return (false, -1) }
        slots[i].pos = uv
        slots[i].isDown = false
        slots[i].phase = 3
        slots[i].upTime = now
        upCount += 1; pendingUps += 1
        lastEvent = now
        let element = slots[i].element
        let duration = now - slots[i].downTime
        let p = point(uv)
        let moved = hypot(p.x - slots[i].downPoint.x, p.y - slots[i].downPoint.y)
        guard duration < 0.3, moved < 10 else { return (false, element) }
        var streak = 1
        if let last = lastTap, now - last.time < 0.35, hypot(p.x - last.point.x, p.y - last.point.y) < 30 {
            streak = last.streak + 1
        }
        lastTap = (uv, now, p, streak)
        tapCount += 1; pendingTaps += 1
        tapElement = Int32(element)
        return (true, element)
    }

    /// The state for the frame being drawn. The "new" counters are above 0 on this one frame only.
    func frame(now: Double, deltaTime dt: Float) -> TouchFrame {
        var f = TouchFrame()
        for i in 0..<4 {
            if slots[i].isDown {
                slots[i].phase = slots[i].moved ? 2 : 1
            } else if slots[i].phase == 3, now - slots[i].upTime > 1 {
                slots[i] = Slot()
            }
            let s = slots[i]
            if s.phase != 0 {
                f.touches[i] = SIMD4(s.pos.x, s.pos.y, Float(s.phase), Float(s.id))
                f.touchTimes[i] = SIMD4(Float(now - s.downTime), s.isDown ? 0 : Float(now - s.upTime), s.velocity.x, s.velocity.y)
                f.touchElements[i] = Int32(s.element)
            }
            slots[i].moved = false
        }
        let down = downSlots
        f.touchCount = Float(down.count)
        touchDownEase += ((down.isEmpty ? 0 : 1) - touchDownEase) * (1 - exp(-dt / 0.04))
        f.touchDown = touchDownEase
        f.sinceTouch = lastEvent.map { Float(now - $0) } ?? 10000
        if down.count >= 2, let base = pinchBase {
            f.pinch = simd_distance(slots[down[0]].pos * pointsPerUV, slots[down[1]].pos * pointsPerUV) / base
        } else {
            f.pinch = 1
        }
        if let t = lastTap { f.tap = SIMD4(t.pos.x, t.pos.y, Float(now - t.time), Float(t.streak)) }
        f.tapCount = Float(tapCount); f.downCount = Float(downCount); f.upCount = Float(upCount)
        f.newTaps = Float(pendingTaps); f.newDowns = Float(pendingDowns); f.newUps = Float(pendingUps)
        pendingTaps = 0; pendingDowns = 0; pendingUps = 0
        f.tapElement = tapElement
        f.downElement = downElement
        return f
    }
}
