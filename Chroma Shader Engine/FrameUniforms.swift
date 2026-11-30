import Foundation

/// The bytes of the `frame` uniform. Member offsets come from the WGSL prelude itself (through the
/// bridge), so Swift never keeps its own copy of the layout.
final class FrameUniforms {
    let size: Int
    private let offsets: [String: Int]
    let storage: UnsafeMutableRawPointer

    /// `bar`: a tab bar shader's frame, which has the bar block where the player's has the lyrics.
    init(bar: Bool = false) {
        let raw = (bar ? chroma_bar_frame_layout() : chroma_frame_layout())!
        let text = String(cString: raw)
        chroma_string_free(raw)
        var size = 0
        var offsets: [String: Int] = [:]
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let value = Int(parts[1]) else { continue }
            if parts[0] == "size" { size = value } else { offsets[String(parts[0])] = value }
        }
        precondition(size > 0 && size % 16 == 0, "the frame layout is missing")
        self.size = size
        self.offsets = offsets
        storage = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        storage.initializeMemory(as: UInt8.self, repeating: 0, count: size)
    }

    deinit { storage.deallocate() }

    private func offset(_ name: String) -> Int {
        guard let o = offsets[name] else { preconditionFailure("frame has no member \(name)") }
        return o
    }

    func set(_ name: String, _ value: Float) {
        storage.storeBytes(of: value, toByteOffset: offset(name), as: Float.self)
    }

    func set(_ name: String, _ value: UInt32) {
        storage.storeBytes(of: value, toByteOffset: offset(name), as: UInt32.self)
    }

    func set(_ name: String, _ value: Int32) {
        storage.storeBytes(of: value, toByteOffset: offset(name), as: Int32.self)
    }

    /// A vec2f, a vec4f, or one element of an array of vec4fs: `values` are written in order.
    func set(_ name: String, floats values: [Float], element: Int = 0) {
        let base = offset(name) + element * 16
        for (i, v) in values.enumerated() {
            storage.storeBytes(of: v, toByteOffset: base + i * 4, as: Float.self)
        }
    }

    /// A vec4i member.
    func set(_ name: String, ints values: [Int32]) {
        let base = offset(name)
        for (i, v) in values.enumerated() {
            storage.storeBytes(of: v, toByteOffset: base + i * 4, as: Int32.self)
        }
    }
}
