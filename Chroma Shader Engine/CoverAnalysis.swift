import CoreGraphics
import simd
import Foundation

/// The cover as the shaders see it: a 256 x 256 square (centre crop) and three colours taken from it.
nonisolated struct CoverAnalysis {
    static let size = 256

    /// BGRA, premultiplied, row 0 at the top.
    var pixels: [UInt8]
    var color0: SIMD4<Float>       // the most vivid colour
    var color1: SIMD4<Float>       // a second one, far round the colour wheel from it
    var color2: SIMD4<Float>       // the overall shade, dimmed

    static let none = CoverAnalysis(
        pixels: [UInt8](repeating: 0, count: 0),
        color0: SIMD4(0.18, 0.36, 1.0, 1), color1: SIMD4(1.0, 0.55, 0.2, 1), color2: SIMD4(0.12, 0.12, 0.16, 1))

    init(pixels: [UInt8], color0: SIMD4<Float>, color1: SIMD4<Float>, color2: SIMD4<Float>) {
        self.pixels = pixels; self.color0 = color0; self.color1 = color1; self.color2 = color2
    }

    init?(image: CGImage) {
        let n = Self.size
        var buffer = [UInt8](repeating: 0, count: n * n * 4)
        let ok = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return false }
            ctx.interpolationQuality = .high
            // Aspect fill, centred.
            let w = CGFloat(image.width), h = CGFloat(image.height), side = CGFloat(n)
            let scale = max(side / w, side / h)
            ctx.draw(image, in: CGRect(x: (side - w * scale) / 2, y: (side - h * scale) / 2, width: w * scale, height: h * scale))
            return true
        }
        guard ok else { return nil }
        self.pixels = buffer
        (color0, color1, color2) = Self.palette(of: buffer)
    }

    // MARK: palette

    private static func palette(of px: [UInt8]) -> (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        let bins = 24
        var weight = [Float](repeating: 0, count: bins)
        var sum = [SIMD3<Float>](repeating: .zero, count: bins)
        var mean = SIMD3<Float>.zero
        var count: Float = 0
        let n = size
        for y in stride(from: 0, to: n, by: 3) {
            for x in stride(from: 0, to: n, by: 3) {
                let i = (y * n + x) * 4
                let c = SIMD3<Float>(Float(px[i + 2]), Float(px[i + 1]), Float(px[i])) / 255
                mean += c; count += 1
                let (h, s, v) = hsv(c)
                let w = s * v * (s > 0.2 && v > 0.2 ? 1 : 0)
                guard w > 0 else { continue }
                let b = min(Int(h * Float(bins)), bins - 1)
                weight[b] += w
                sum[b] += c * w
            }
        }
        mean /= max(count, 1)
        let dimmed = SIMD4<Float>(mean * 0.5, 1)

        guard let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 0.5 else {
            return (none.color0, none.color1, dimmed)       // a grey cover has no vivid colour
        }
        let c0 = sum[best] / weight[best]
        // The second colour: the strongest hue at least a quarter of the wheel away, else the opposite hue.
        var second: Int?
        for b in 0..<bins {
            let d = min((b - best + bins) % bins, (best - b + bins) % bins)
            if d >= bins / 4, weight[b] > weight[best] * 0.15, second == nil || weight[b] > weight[second!] { second = b }
        }
        let c1: SIMD3<Float>
        if let s = second {
            c1 = sum[s] / weight[s]
        } else {
            let (h, s, v) = hsv(c0)
            c1 = rgb(h: (h + 0.5).truncatingRemainder(dividingBy: 1), s: s, v: v)
        }
        return (SIMD4(c0, 1), SIMD4(c1, 1), dimmed)
    }

    private static func hsv(_ c: SIMD3<Float>) -> (Float, Float, Float) {
        let mx = max(c.x, c.y, c.z), mn = min(c.x, c.y, c.z), d = mx - mn
        var h: Float = 0
        if d > 1e-6 {
            if mx == c.x { h = ((c.y - c.z) / d).truncatingRemainder(dividingBy: 6) }
            else if mx == c.y { h = (c.z - c.x) / d + 2 }
            else { h = (c.x - c.y) / d + 4 }
            h = (h / 6).truncatingRemainder(dividingBy: 1)
            if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }

    private static func rgb(h: Float, s: Float, v: Float) -> SIMD3<Float> {
        let k = SIMD3<Float>(1, 2.0 / 3.0, 1.0 / 3.0)
        let p = SIMD3<Float>(abs((h + k.x).truncatingRemainder(dividingBy: 1) * 6 - 3),
                             abs((h + k.y).truncatingRemainder(dividingBy: 1) * 6 - 3),
                             abs((h + k.z).truncatingRemainder(dividingBy: 1) * 6 - 3))
        let clamped = simd_clamp(p - 1, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
        return v * (SIMD3<Float>(repeating: 1 - s) + s * clamped)
    }
}
