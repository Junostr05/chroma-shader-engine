import Foundation
import Metal

/// How a shader is doing, in words the app can show.
enum ShaderHealth: Equatable {
    case ok
    /// Running, but the app cut something to keep it affordable.
    case slowed(String)
    /// Set aside: the title says why in a few words, the detail what to look at.
    case stopped(title: String, detail: String)

    var isStopped: Bool { if case .stopped = self { true } else { false } }
}

/// Keeps a shader affordable: lowers its frame rate until the GPU needs under 40 % of the frame interval, draws it
/// once at 0.7 of its size when it still averages over 40 ms a frame, and sets it aside when the GPU faults on it
/// or it stays too slow. Works from the GPU time of each frame.
@MainActor
final class Governor {
    private(set) var health: ShaderHealth = .ok
    private(set) var fps = 60
    private(set) var scaleFactor = 1.0
    private(set) var gpuAverage = 0.0                   // seconds
    private(set) var recent: [Double] = []              // the last frames' GPU times
    /// What one frame costs with the GPU at full clock speed, measured by a short burst of frames. The GPU slows down
    /// when it has little to do, so the live times of a cheap shader look several times too high; deciding by those
    /// would cut the frame rate of a shader that has plenty of room, which slows the GPU further. nil until measured.
    private(set) var baseCost: Double?
    /// What a shader may cost. The player's: 40 % of a frame, then drawn smaller and set aside past 40 ms. A tab bar's:
    /// 15 %, smaller past 6 ms, set aside past 8 ms (C9 of the contract).
    struct Limits {
        var share = 0.4
        var drawSmaller = 0.040
        var setAside = 0.040
        static let bar = Limits(share: 0.15, drawSmaller: 0.006, setAside: 0.008)
    }
    var limits = Limits()

    /// While true (recording) the frame rate and size are left as they are.
    var frozen = false

    /// Ends a freeze and forgets the times measured during it, which belong to another picture size.
    func thaw() {
        frozen = false
        frames = 0
        gpuAverage = 0
        recent = []
        overBudget = 0
    }

    private var manifestFPS = 60
    private var frames = 0
    private var overBudget = 0.0                        // seconds spent over the budget
    private var scaleLowered = false
    private var overAfterScale = 0.0

    func reset(fps wanted: Int) {
        manifestFPS = wanted
        fps = wanted
        scaleFactor = 1
        gpuAverage = 0
        recent = []
        baseCost = nil
        frames = 0
        overBudget = 0
        scaleLowered = false
        overAfterScale = 0
        health = .ok
    }

    /// A burst of frames was timed with the GPU at full clock speed.
    func calibrated(cost seconds: Double) {
        baseCost = seconds
        overBudget = 0
    }

    /// Takes one frame's GPU time. Returns true when the frame rate or the size changed.
    func record(gpuTime: Double, deltaTime dt: Double) -> Bool {
        guard !health.isStopped else { return false }
        frames += 1
        recent.append(gpuTime)
        if recent.count > 8 { recent.removeFirst() }
        gpuAverage = frames <= 1 ? gpuTime : gpuAverage + (gpuTime - gpuAverage) * 0.1
        guard !frozen, frames > 30 else { return false }          // the first frames compile and warm up

        let cost = baseCost ?? gpuAverage
        let budget = limits.share / Double(fps)
        if cost > budget {
            overBudget += dt
        } else {
            overBudget = max(overBudget - dt, 0)
        }
        guard overBudget > 1 else {
            return false
        }
        overBudget = 0
        if fps > 30 {
            fps = fps >= 120 ? 60 : 30
            health = .slowed("Frame rate lowered to \(fps): the GPU needs \(ms(cost)) a frame")
            return true
        }
        // At 30 frames a second already: only a really slow shader is drawn smaller, then set aside.
        if cost > (scaleLowered ? limits.setAside : limits.drawSmaller) {
            if !scaleLowered {
                scaleLowered = true
                scaleFactor = 0.7
                health = .slowed("Drawn at 70 % of its size: the GPU needs \(ms(cost)) a frame")
                frames = 0
                baseCost = nil                  // a smaller picture costs less: measure again
                return true
            }
            overAfterScale += 1
            if overAfterScale >= 3 {
                health = .stopped(title: "Too slow",
                                  detail: "It needs \(ms(cost)) of GPU a frame even drawn smaller. Try the cost map ideas: fewer loop steps, fewer texture reads, a lower scale. \(report())")
                return true
            }
        }
        return false
    }

    /// The GPU reported an error on a frame.
    func fault(_ error: NSError?) {
        guard !health.isStopped else { return }
        let code = error.flatMap { MTLCommandBufferError.Code(rawValue: UInt($0.code)) }
        switch code {
        case .timeout:
            health = .stopped(title: "Timed out",
                              detail: "One frame ran so long the GPU stopped it: a loop that runs far longer than meant, often on the first frame or for one input. \(report())")
        case .pageFault, .accessRevoked:
            health = .stopped(title: "Bad memory read",
                              detail: "The GPU read outside what it was given: array indices and textureLoad coordinates out of range. \(report())")
        case .outOfMemory:
            health = .stopped(title: "Out of memory",
                              detail: "The GPU was short of memory: a high scale on a large screen, or many apps open. \(report())")
        default:
            health = .stopped(title: "Other",
                              detail: "A GPU error without a clearer cause: try it again; report it if it repeats. \(error?.localizedDescription ?? "") \(report())")
        }
    }

    private func ms(_ seconds: Double) -> String { String(format: "%.1f ms", seconds * 1000) }

    /// Last frames' GPU times, the frame rate and scale it ran at, and how warm the Mac was.
    func report() -> String {
        let thermal: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermal = "nominal"
        case .fair: thermal = "fair"
        case .serious: thermal = "serious"
        case .critical: thermal = "critical"
        @unknown default: thermal = "unknown"
        }
        let times = recent.suffix(5).map { String(format: "%.1f", $0 * 1000) }.joined(separator: ", ")
        return "Last frames: \(times.isEmpty ? "none" : times + " ms"); \(fps) fps; drawn at \(Int(scaleFactor * 100)) % of its size; thermal state \(thermal)."
    }
}
