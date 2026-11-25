import Foundation

/// The layers that can translate WGSL to Metal Shading Language. naga and SPIRV-Cross are built into the app; Tint is
/// listed so the choice is visible, and become selectable when they are added.
enum ShaderConverter: String, CaseIterable, Identifiable {
    case naga, tint, spirvCross

    static let key = "shaderConverter"
    /// The one the app uses (and the default).
    static let standard: ShaderConverter = .naga

    var id: String { rawValue }

    /// Only converters that are built in can be chosen.
    var isAvailable: Bool { self == .naga || self == .spirvCross }

    var name: String {
        switch self {
        case .naga: "naga"
        case .tint: "Tint"
        case .spirvCross: "naga → SPIR-V → SPIRV-Cross"
        }
    }

    @MainActor var detail: String {
        switch self {
        case .naga:
            tr("Rust translator of the wgpu project (version 30). Built in; what Chroma shaders are checked and translated with.",
               "Rust-Übersetzer des wgpu-Projekts (Version 30). Eingebaut; damit werden Chroma-Shader geprüft und übersetzt.")
        case .tint:
            tr("C++ compiler of Google's Dawn (WebGPU in Chrome). Not built in.",
               "C++-Compiler von Googles Dawn (WebGPU in Chrome). Nicht eingebaut.")
        case .spirvCross:
            tr("Two steps: WGSL to SPIR-V with naga, then SPIR-V to MSL with Khronos' SPIRV-Cross. Built in; the shader is still parsed and checked by naga.",
               "Zwei Schritte: WGSL zu SPIR-V mit naga, dann SPIR-V zu MSL mit Khronos' SPIRV-Cross. Eingebaut; geprüft wird der Shader weiterhin von naga.")
        }
    }

    /// The converter in use: the saved choice when it is built in, otherwise the standard one.
    static var current: ShaderConverter {
        let saved = (ProcessInfo.processInfo.environment["CHROMA_CONVERTER"] ?? UserDefaults.standard.string(forKey: key)).flatMap(ShaderConverter.init(rawValue:))
        if let saved, saved.isAvailable { return saved }
        return standard
    }
}
