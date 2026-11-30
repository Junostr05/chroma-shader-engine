import MetalKit
import MetalPerformanceShaders

/// Draws a tab bar shader: its layers (one pipeline each, into canvas-sized textures), and the mock screen around
/// them: page, `behind`, the glass pieces, `glass`, glyphs, `front`.
@MainActor
final class BarRenderer {
    let manifest: ShaderManifest
    let usesPrevious: Bool
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private var layerPipelines: [(layer: BarLayer, pipeline: MTLRenderPipelineState)] = []
    private(set) var statePipeline: MTLRenderPipelineState?

    /// Per layer: two textures taking turns with "previous", one without.
    private var targets: [BarLayer: [MTLTexture]] = [:]
    private var current = 0
    private var states: [MTLTexture] = []
    private var stateIndex = 0

    // The mock screen.
    private var scene: MTLTexture?
    private var small: MTLTexture?
    private var blurred: MTLTexture?
    private var page: MTLTexture?
    private var pageKey = ""
    private var glyphs: MTLTexture?
    /// Taking turns, so a texture the GPU still reads is not written, and none is made anew while the size stays.
    private var glyphRing: [MTLTexture?] = [nil, nil, nil]
    private var glyphIndex = 0
    private var glyphKey = 0
    private let mock: Mock

    var layers: [BarLayer] { layerPipelines.map(\.layer) }
    var pipelines: [(layer: BarLayer, pipeline: MTLRenderPipelineState)] { layerPipelines }

    private init(manifest: ShaderManifest, device: MTLDevice, queue: MTLCommandQueue, mock: Mock) {
        self.manifest = manifest
        self.device = device
        self.queue = queue
        self.mock = mock
        usesPrevious = manifest.uses.contains("previous")
    }

    // MARK: loading

    /// Compiles every listed layer; nil with the failure when one doesn't.
    static func load(source: String, manifest: ShaderManifest, device: MTLDevice, queue: MTLCommandQueue, options: MTLCompileOptions,
                     displayFormat: MTLPixelFormat) -> (BarRenderer?, ShaderFailure?) {
        guard let mock = Mock.shared(device: device, format: displayFormat) else {
            return (nil, ShaderFailure(message: "the bar's own drawing could not be set up", line: 0, column: 0))
        }
        let bar = BarRenderer(manifest: manifest, device: device, queue: queue, mock: mock)
        let wantsState = manifest.uses.contains("state")
        for layer in manifest.layers {
            let config = manifest.bridgeConfig(entry: layer)
            guard let result = source.withCString({ s in config.withCString { c in chroma_compile(s, c) } }) else {
                return (nil, ShaderFailure(message: "the bridge returned nothing", line: 0, column: 0))
            }
            defer { chroma_compile_free(result) }
            let r = result.pointee
            if let error = r.error {
                return (nil, ShaderFailure(message: String(cString: error), line: Int(r.error_line), column: Int(r.error_column)))
            }
            guard let msl = r.msl, let vs = r.vertex_name, let fs = r.fragment_name else {
                return (nil, ShaderFailure(message: "the bridge returned no MSL", line: 0, column: 0))
            }
            do {
                let library = try device.makeLibrary(source: String(cString: msl), options: options)
                let vsLibrary = try r.vertex_msl.map { try device.makeLibrary(source: String(cString: $0), options: options) } ?? library
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = vsLibrary.makeFunction(name: String(cString: vs))
                d.fragmentFunction = library.makeFunction(name: String(cString: fs))
                d.colorAttachments[0].pixelFormat = .rgba16Float
                bar.layerPipelines.append((layer, try device.makeRenderPipelineState(descriptor: d)))
                if wantsState, bar.statePipeline == nil, let stateName = r.state_name {
                    let stateLibrary = try r.state_msl.map { try device.makeLibrary(source: String(cString: $0), options: options) } ?? library
                    let sd = MTLRenderPipelineDescriptor()
                    sd.vertexFunction = vsLibrary.makeFunction(name: String(cString: vs))
                    sd.fragmentFunction = stateLibrary.makeFunction(name: String(cString: stateName))
                    sd.colorAttachments[0].pixelFormat = .rgba32Float
                    bar.statePipeline = try device.makeRenderPipelineState(descriptor: sd)
                }
            } catch {
                return (nil, ShaderFailure(message: "Metal: \(error.localizedDescription)", line: 0, column: 0))
            }
        }
        return (bar, nil)
    }

    /// Frame 0 again: the previous frames and the state start out blank.
    func restart() {
        targets = [:]
        states = []
        current = 0
        stateIndex = 0
    }

    // MARK: the shader's passes

    private func cleared(_ format: MTLPixelFormat, _ w: Int, _ h: Int, writable: Bool = false) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.usage = writable ? [.renderTarget, .shaderRead, .shaderWrite] : [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d), let cb = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = t
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        cb.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        cb.commit()
        return t
    }

    /// The state pass, then each layer into its texture of `width` x `height` pixels. `bind` sets the frame, with
    /// `barLayer` as given, and the textures.
    func encodeLayers(into commands: MTLCommandBuffer, width: Int, height: Int, blank: MTLTexture, blankState: MTLTexture,
                      bind: (MTLRenderCommandEncoder, BarLayer, _ previous: MTLTexture, _ state: MTLTexture) -> Void) -> Bool {
        guard let first = layers.first else { return false }
        let count = usesPrevious ? 2 : 1
        for layer in layers where targets[layer]?.count != count || targets[layer]?.first?.width != width || targets[layer]?.first?.height != height {
            // Textures of another size without a restart (a recording starting or ending): the shader carries on, so
            // its last picture is scaled into the new ones.
            let last = usesPrevious && (targets[layer]?.count ?? 0) > lastWritten ? targets[layer]?[lastWritten] : nil
            targets[layer] = (0..<count).compactMap { _ in cleared(.rgba16Float, width, height, writable: last != nil) }
            guard targets[layer]?.count == count else { return false }
            if let last {
                let scaler = MPSImageBilinearScale(device: device)
                for t in targets[layer]! { scaler.encode(commandBuffer: commands, sourceTexture: last, destinationTexture: t) }
            }
        }
        if let statePipeline {
            if states.count != 2 { states = (0..<2).compactMap { _ in cleared(.rgba32Float, 16, 1) }; stateIndex = 0 }
            guard states.count == 2 else { return false }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = states[1 - stateIndex]
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            if let e = commands.makeRenderCommandEncoder(descriptor: pass) {
                e.setRenderPipelineState(statePipeline)
                bind(e, first, usesPrevious ? targets[first]![1 - current] : blank, states[stateIndex])
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                e.endEncoding()
                stateIndex = 1 - stateIndex
            }
        }
        for (layer, pipeline) in layerPipelines {
            let t = targets[layer]!
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = t[usesPrevious ? current : 0]
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
            e.setRenderPipelineState(pipeline)
            bind(e, layer, usesPrevious ? t[1 - current] : blank, states.count == 2 ? states[stateIndex] : blankState)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        lastWritten = usesPrevious ? current : 0
        if usesPrevious { current = 1 - current }
        return true
    }

    private var lastWritten = 0

    /// The textures a measurement (the cost map) binds.
    func previousTexture(_ layer: BarLayer) -> MTLTexture? { usesPrevious ? targets[layer]?[lastWritten] : nil }

    // MARK: the mock screen

    private struct Piece { var rect: SIMD4<Float>; var params: SIMD4<Float> }
    private struct Composite {
        var size: SIMD2<Float>          // drawable pixels
        var origin: SIMD2<Float>        // the canvas' top left, pixels
        var extent: SIMD2<Float>        // the canvas' size, pixels
        var scale: Float                // drawable pixels per point
        var scroll: Float               // pixels
        var count: Int32
        var clip: Int32
    }

    private func texture(_ w: Int, _ h: Int, format: MTLPixelFormat, usage: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.usage = usage
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    /// Puts the whole screen into `display`, `width` x `height` pixels.
    func composite(into commands: MTLCommandBuffer, display: MTLRenderPassDescriptor, width: Int, height: Int, snapshot s: BarSnapshot,
                   hidden: Set<BarLayer>, title: String, artist: String, cover: CGImage?) {
        guard s.screen.width > 0 else { return }
        let scale = CGFloat(width) / s.screen.width
        if scene?.width != width || scene?.height != height {
            let format = mock.format
            scene = texture(width, height, format: format, usage: [.renderTarget, .shaderRead])
            small = texture(max(width / 3, 1), max(height / 3, 1), format: format, usage: [.shaderRead, .shaderWrite])
            blurred = texture(max(width / 3, 1), max(height / 3, 1), format: format, usage: [.shaderRead, .shaderWrite])
        }
        let key = "\(width)x\(height)"
        if pageKey != key {
            pageKey = key
            let size = CGSize(width: s.screen.width, height: s.screen.height + BarArtwork.scrollRange)
            page = BarArtwork.texture(device, size: size, scale: scale) { BarArtwork.page(screen: s.screen) }
        }
        var hasher = Hasher()
        hasher.combine(width); hasher.combine(title); hasher.combine(artist)
        hasher.combine(cover.map { ObjectIdentifier($0) })
        hasher.combine(s.canvas.origin.y); hasher.combine(s.canvas.height)
        for (id, r) in s.rects.sorted(by: { $0.key < $1.key }) {
            let st = s.states[id]
            hasher.combine(id)
            for v in [r.minX, r.minY, r.width, r.height] { hasher.combine((v * 6).rounded()) }
            for v in [st.x, st.y, st.z] { hasher.combine((v * 50).rounded()) }
        }
        let wanted = hasher.finalize()
        if wanted != glyphKey || glyphs == nil {
            glyphKey = wanted
            glyphIndex = (glyphIndex + 1) % glyphRing.count
            glyphRing[glyphIndex] = BarArtwork.texture(device, size: s.canvas.size, scale: scale, reusing: glyphRing[glyphIndex]) {
                BarArtwork.glyphs(s, title: title, artist: artist, cover: cover)
            }
            glyphs = glyphRing[glyphIndex]
        }
        guard let scene, let small, let blurred, let page else { return }

        var c = Composite(size: SIMD2(Float(width), Float(height)), origin: SIMD2(Float(s.canvas.minX * scale), Float(s.canvas.minY * scale)),
                          extent: SIMD2(Float(s.canvas.width * scale), Float(s.canvas.height * scale)), scale: Float(scale),
                          scroll: Float(s.scroll * scale), count: 0, clip: 0)
        var pieces = s.glass.prefix(8).map { g -> Piece in
            let r = g.rect
            return Piece(rect: SIMD4(Float(r.minX * scale), Float(r.minY * scale), Float(r.width * scale), Float(r.height * scale)),
                         params: SIMD4(Float(g.radius * scale), Float(g.alpha), Float(g.kind), 0))
        }
        c.count = Int32(pieces.count)
        while pieces.count < 8 { pieces.append(Piece(rect: .zero, params: .zero)) }

        func draw(_ e: MTLRenderCommandEncoder, _ pipeline: MTLRenderPipelineState, _ textures: [MTLTexture]) {
            e.setRenderPipelineState(pipeline)
            e.setFragmentBytes(&c, length: MemoryLayout<Composite>.stride, index: 0)
            e.setFragmentBytes(pieces, length: MemoryLayout<Piece>.stride * 8, index: 1)
            e.setFragmentTextures(textures, range: 0..<textures.count)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        func layer(_ e: MTLRenderCommandEncoder, _ which: BarLayer, clipped: Bool) {
            guard !hidden.contains(which), let t = targets[which], t.count > lastWritten else { return }
            c.clip = clipped ? 1 : 0
            draw(e, mock.layer, [t[lastWritten]])
        }

        // The page and what the shader puts under the glass.
        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = scene
        first.colorAttachments[0].loadAction = .dontCare
        first.colorAttachments[0].storeAction = .store
        if let e = commands.makeRenderCommandEncoder(descriptor: first) {
            draw(e, mock.page, [page])
            layer(e, .behind, clipped: false)
            e.endEncoding()
        }
        // The same, blurred, for the glass to look through.
        MPSImageBilinearScale(device: device).encode(commandBuffer: commands, sourceTexture: scene, destinationTexture: small)
        MPSImageGaussianBlur(device: device, sigma: Float(scale) * 2.2).encode(commandBuffer: commands, sourceTexture: small, destinationTexture: blurred)

        guard let e = commands.makeRenderCommandEncoder(descriptor: display) else { return }
        draw(e, mock.glass, [scene, blurred])
        layer(e, .glass, clipped: true)
        if let glyphs { c.clip = 0; draw(e, mock.glyphs, [glyphs]) }
        layer(e, .front, clipped: false)
        e.endEncoding()
    }

    // MARK: the mock's own pipelines

    private final class Mock {
        let format: MTLPixelFormat
        let page, layer, glyphs, glass: MTLRenderPipelineState

        private static var cached: Mock?

        static func shared(device: MTLDevice, format: MTLPixelFormat) -> Mock? {
            if let cached, cached.format == format { return cached }
            cached = Mock(device: device, format: format)
            return cached
        }

        private init?(device: MTLDevice, format: MTLPixelFormat) {
            guard let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
            func make(_ fragment: String, blend: Bool) -> MTLRenderPipelineState? {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: "bar_vs")
                d.fragmentFunction = library.makeFunction(name: fragment)
                let a = d.colorAttachments[0]!
                a.pixelFormat = format
                if blend {                                      // premultiplied: one, one minus source alpha
                    a.isBlendingEnabled = true
                    a.sourceRGBBlendFactor = .one
                    a.sourceAlphaBlendFactor = .one
                    a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                return try? device.makeRenderPipelineState(descriptor: d)
            }
            guard let page = make("bar_page", blend: false), let layer = make("bar_layer", blend: true),
                  let glyphs = make("bar_glyphs", blend: true), let glass = make("bar_glass", blend: false) else { return nil }
            self.format = format
            self.page = page; self.layer = layer; self.glyphs = glyphs; self.glass = glass
        }

        static let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct Piece { float4 rect; float4 params; };
        struct Composite { float2 size; float2 origin; float2 extent; float scale; float scroll; int count; int clip; };
        struct VOut { float4 position [[position]]; };
        constexpr sampler s(filter::linear, address::clamp_to_edge);

        vertex VOut bar_vs(uint vi [[vertex_id]]) {
            VOut o;
            o.position = float4(float((vi << 1) & 2) * 2.0 - 1.0, float(vi & 2) * 2.0 - 1.0, 0.0, 1.0);
            return o;
        }

        static float distanceTo(float2 p, Piece g) {
            float2 half_ = g.rect.zw * 0.5;
            float r = min(g.params.x, min(half_.x, half_.y));
            float2 q = abs(p - (g.rect.xy + half_)) - (half_ - r);
            return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
        }

        fragment float4 bar_page(VOut in [[stage_in]], constant Composite &c [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
            float2 p = in.position.xy + float2(0.0, c.scroll);
            return float4(t.sample(s, p / float2(t.get_width(), t.get_height())).rgb, 1.0);
        }

        // A layer of the shader over the canvas; the glass layer only shows on the pieces.
        fragment float4 bar_layer(VOut in [[stage_in]], constant Composite &c [[buffer(0)]], constant Piece *pieces [[buffer(1)]],
                                  texture2d<float> t [[texture(0)]]) {
            float2 uv = (in.position.xy - c.origin) / c.extent;
            if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return float4(0.0); }
            float4 v = t.sample(s, uv);
            if (c.clip == 1) {
                float cover = 0.0;
                for (int i = 0; i < c.count; i++) {
                    if (pieces[i].params.z > 0.5) { continue; }
                    cover = max(cover, clamp(0.5 - distanceTo(in.position.xy, pieces[i]), 0.0, 1.0) * pieces[i].params.y);
                }
                v *= cover;
            }
            return v;
        }

        fragment float4 bar_glyphs(VOut in [[stage_in]], constant Composite &c [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
            float2 uv = (in.position.xy - c.origin) / c.extent;
            if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) { return float4(0.0); }
            return t.sample(s, uv);
        }

        // The screen under the glass, seen through each piece: a soft blur, bent toward the rim, tinted, with a highlight.
        // An imitation of Liquid Glass, not Apple's.
        fragment float4 bar_glass(VOut in [[stage_in]], constant Composite &c [[buffer(0)]], constant Piece *pieces [[buffer(1)]],
                                  texture2d<float> sharp [[texture(0)]], texture2d<float> soft [[texture(1)]]) {
            float2 p = in.position.xy;
            float3 colour = sharp.sample(s, p / c.size).rgb;
            for (int i = 0; i < c.count; i++) {
                Piece g = pieces[i];
                float d = distanceTo(p, g);
                float shadow = (g.params.z < 0.5 && d > 0.0) ? exp(-d / (10.0 * c.scale)) * 0.18 * g.params.y : 0.0;
                colour *= 1.0 - shadow;
                float cover = clamp(0.5 - d, 0.0, 1.0) * g.params.y;
                if (cover <= 0.0) { continue; }
                float2 normal = float2(distanceTo(p + float2(1.0, 0.0), g) - distanceTo(p - float2(1.0, 0.0), g),
                                       distanceTo(p + float2(0.0, 1.0), g) - distanceTo(p - float2(0.0, 1.0), g));
                normal = length(normal) > 0.0001 ? normalize(normal) : float2(0.0);
                float depth = max(-d, 0.0);
                float edge = clamp(1.0 - depth / (16.0 * c.scale), 0.0, 1.0);
                float light = abs(dot(normal, normalize(float2(-0.5, -1.0))));
                float rim = (1.0 - smoothstep(0.0, 1.4 * c.scale, depth)) * (0.10 + 0.30 * light);
                float3 seen;
                if (g.params.z < 0.5) {
                    float2 at = (p - normal * edge * edge * 24.0 * c.scale) / c.size;
                    seen = mix(soft.sample(s, at).rgb, sharp.sample(s, at).rgb, 0.18 + 0.4 * edge) * 0.66 + 0.055 + rim;
                } else if (g.params.z < 1.5) {
                    seen = colour + 0.085 + rim * 0.5;              // the selection bubble
                } else {
                    float2 middle = g.rect.xy + g.rect.zw * 0.5;
                    float2 at = (middle + (p - middle) / 1.14 - normal * edge * edge * 14.0 * c.scale) / c.size;
                    seen = mix(sharp.sample(s, at).rgb * 0.8 + 0.07, colour, 0.35) + rim * 1.4;   // the press lens
                }
                colour = mix(colour, seen, cover);
            }
            return float4(colour, 1.0);
        }
        """
    }
}
