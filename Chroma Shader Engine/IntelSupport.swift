import Metal

/// The few places where an Intel Mac differs from Apple Silicon.

/// The value of a 16-bit float's bits. Swift has no `Float16` on Intel Macs.
nonisolated func halfToFloat(_ half: UInt16) -> Float {
    let sign = UInt32(half & 0x8000) << 16
    let exponent = UInt32(half >> 10) & 0x1F
    let mantissa = UInt32(half & 0x3FF)
    switch exponent {
    case 0:                                         // zero and the very small values
        let small = Float(mantissa) * 0x1p-24
        return sign == 0 ? small : -small
    case 31:                                        // infinity and not-a-number
        return Float(bitPattern: sign | 0x7F80_0000 | (mantissa << 13))
    default:
        return Float(bitPattern: sign | ((exponent + 112) << 23) | (mantissa << 13))
    }
}

extension MTLDevice {
    /// For textures the GPU draws and the CPU reads. Intel and AMD graphics have memory of their own, where such a
    /// texture is `.managed` and has to be synchronized (see `synchronizeForCPU`) before it is read.
    /// `CHROMA_MANAGED=1` takes that path on Apple Silicon too, to test it.
    nonisolated var readbackStorageMode: MTLStorageMode {
        hasUnifiedMemory && ProcessInfo.processInfo.environment["CHROMA_MANAGED"] == nil ? .shared : .managed
    }
}

extension MTLCommandBuffer {
    /// Copies what the GPU drew back to the memory the CPU reads. Call after the last pass that draws into `texture`.
    nonisolated func synchronizeForCPU(_ texture: MTLTexture) {
        guard texture.storageMode == .managed, let blit = makeBlitCommandEncoder() else { return }
        blit.synchronize(resource: texture)
        blit.endEncoding()
    }
}
