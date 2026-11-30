import ImageIO
import MetalKit
import MetalPerformanceShaders

struct ShaderFailure: Equatable {
    var message: String
    /// 1-based position in the shader's own source, 0 when unknown.
    var line: Int
    var column: Int
}

/// Compiles Chroma shaders (WGSL -> MSL through the bridge) and draws them full screen.
@MainActor
final class ShaderRenderer: NSObject, MTKViewDelegate {
    let device: MTLDevice
    private weak var view: MTKView?
    private let queue: MTLCommandQueue
    private let playerUniforms = FrameUniforms()
    private let barUniforms = FrameUniforms(bar: true)
    private var uniforms: FrameUniforms { bar == nil ? playerUniforms : barUniforms }
    private let sampler: MTLSamplerState
    private var pipeline: MTLRenderPipelineState?
    /// Set instead of `pipeline` while a tab bar shader is loaded.
    private(set) var bar: BarRenderer?
    /// The tab bar mock-up a bar shader runs in.
    var barScene: BarScene?
    private var barSnapshot = BarSnapshot()
    private var barLayerSize = CGSize.zero
    private var barIdleSince: Double?
    private var barDrawnTrack = ""
    private var barInputs = 0
    private var hasShader: Bool { pipeline != nil || bar != nil }
    private var blitPipeline: MTLRenderPipelineState?
    /// The same copy into 8-bit BGRA, for the video.
    private var blitPipeline8: MTLRenderPipelineState?
    private let displayFormat: MTLPixelFormat

    // Textures in the order of the prelude's bindings 2...7 (the MSL texture slots 0...5).
    private let coverTexture: MTLTexture        // 256 x 256, the cover (grey while there is none)
    private let clipTexture: MTLTexture
    private let textTexture: MTLTexture         // 512 x 192: title, artist, album rows
    private let soundTexture: MTLTexture
    private let blankPrevious: MTLTexture
    private let lyricsTexture: MTLTexture       // 2048 x 256: four lyrics rows
    private let labelsTexture: MTLTexture       // 2048 x 512: the manifest's texts
    private let labelMetaTexture: MTLTexture    // 256 x 8, r32float: where each character ends
    private let blankState: MTLTexture
    private let discTexture: MTLTexture         // 512 x 512, a record drawn in code
    private let discMaterialTexture: MTLTexture
    private let logoTexture: MTLTexture         // 1024 x 128: the artist's name
    private let photoTexture: MTLTexture        // 512 x 512 with mips (grey: the app has no photo source)

    // "previous": the shader draws into one of two float targets, reading the other, and the result is copied out.
    private var usesPrevious = false
    private var targets: [MTLTexture] = []
    private var current = 0

    // "state": 16 vec4f of memory, written by the shader's chromaUpdate once a frame (a 16 x 1 float texture, two of
    // them taking turns: the state pass reads the older one and writes the other).
    private var usesState = false
    private var statePipeline: MTLRenderPipelineState?
    private var states: [MTLTexture] = []
    private var stateIndex = 0          // the texture holding the newest state

    let feed = TrackFeed()
    /// The player mockup and the device it stands for (layout, touches, tilt, safe area).
    var player: PlayerModel?
    /// The full screen visualizer: draws at the view's own size, with no device around it.
    var fillsScreen = false { didSet { if fillsScreen != oldValue { governor.reset(fps: governor.fps) } } }
    private var devicePlayer: PlayerModel? { fillsScreen ? nil : player }
    private var uses: Set<String> = []
    private var easedTilt = SIMD2<Float>.zero
    private var easedColors: [SIMD4<Float>] = [CoverAnalysis.none.color0, CoverAnalysis.none.color1, CoverAnalysis.none.color2]
    private var easedLyricsReady: Float = 0
    private var easedPlaying: Float = 1

    var paramSlots = [Float](repeating: 0, count: ParamControl.slotCount)

    private var time: Float = 0
    private var motionTime: Float = 0
    let audio = AudioAnalyzer()
    /// Called about ten times a second with what the audio is doing (for the setup screen and status badge).
    var onAudio: ((AudioAnalyzer.Status, Float) -> Void)?
    private var audioReportClock: Float = 0
    private let debugLog = ProcessInfo.processInfo.environment["CHROMA_DEBUG_AUDIO"] != nil
    private var debugClock: Float = 0
    private var frameIndex: UInt32 = 0
    private var lastFrame: CFTimeInterval?
    private(set) var lastGPUTime: CFTimeInterval = 0

    /// Keeps the shader affordable and sets it aside when the GPU faults on it.
    let governor = Governor()
    /// Called about four times a second: how the shader is doing, its GPU time (ms) and how it is drawn.
    var onHealth: ((ShaderHealth, Double, String) -> Void)?
    private var healthClock: Float = 0
    private var manifestScale = 0.6
    private var lastDelta = 1.0 / 60
    private var reportedHealth = ShaderHealth.ok

    // What the analysis panel shows.
    /// Called about four times a second.
    var onStats: ((PerfStats) -> Void)?
    private var gpuHistory: [Double] = []              // GPU time of the last frames, ms
    private var statFrames = 0
    private var fpsWindowStart = CACurrentMediaTime()
    private var measuredFPS = 0.0
    private var pipelineFormat = MTLPixelFormat.bgra8Unorm
    /// The format of the finished picture: a "previous" shader draws into a float target and is then copied out in the screen's format.
    private var outputFormat: MTLPixelFormat { usesPrevious ? displayFormat : pipelineFormat }
    /// True while the cost map is timed: normal drawing stops so the timing is not disturbed.
    private var paused = false
    private var costMapRunning = false

    // CHROMA_PROFILE=1 prints, every two seconds, where a frame's CPU time goes (milliseconds) and the GPU time.
    private let profiling = ProcessInfo.processInfo.environment["CHROMA_PROFILE"] != nil
    private var profSums = [Double](repeating: 0, count: 6)    // audio, player, track, frame, encode, total
    private var profFrames = 0
    private var profStart = CACurrentMediaTime()
    private var profWorst = 0.0                                // the longest gap between two frames
    private var profLate = 0                                   // gaps over 25 ms
    private var profLast = CACurrentMediaTime()

    init?(view: MTKView) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        self.view = view
        view.device = device
        view.colorPixelFormat = .bgra8Unorm        // display values pass through unchanged
        view.framebufferOnly = true
        view.autoResizeDrawable = false          // the shader's own size decides how many pixels it draws
        view.preferredFramesPerSecond = 60
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        displayFormat = view.colorPixelFormat

        let s = MTLSamplerDescriptor()
        s.minFilter = .linear
        s.magFilter = .linear
        s.mipFilter = .linear
        s.sAddressMode = .clampToEdge
        s.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: s) else { return nil }
        self.sampler = sampler

        func solid(_ format: MTLPixelFormat, _ bytes: [UInt8]) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: 1, height: 1, mipmapped: false)
            guard let t = device.makeTexture(descriptor: d) else { return nil }
            t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: bytes, bytesPerRow: bytes.count)
            return t
        }
        let soundDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: 256, height: 2, mipmapped: false)
        func sized(_ format: MTLPixelFormat, _ w: Int, _ h: Int) -> MTLTexture? {
            device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false))
        }
        func blank(_ t: MTLTexture?, bytesPerPixel: Int) -> MTLTexture? {
            guard let t else { return nil }
            let zeros = [UInt8](repeating: 0, count: t.width * t.height * bytesPerPixel)
            t.replace(region: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0, withBytes: zeros, bytesPerRow: t.width * bytesPerPixel)
            return t
        }
        let coverSize = CoverAnalysis.size
        func mipped(_ w: Int, _ h: Int) -> MTLTexture? {
            device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: true))
        }
        guard let cover = mipped(coverSize, coverSize),
              let disc = sized(.bgra8Unorm, TrackFeed.discSize, TrackFeed.discSize),
              let discMaterial = sized(.bgra8Unorm, TrackFeed.discSize, TrackFeed.discSize),
              let logo = blank(sized(.bgra8Unorm, TrackFeed.logoSize.width, TrackFeed.logoSize.height), bytesPerPixel: 4),
              let photo = mipped(512, 512),
              let clip = solid(.bgra8Unorm, [0, 0, 0, 255]),
              let text = blank(sized(.bgra8Unorm, TrackFeed.textSize.width, TrackFeed.textSize.rowHeight * TrackFeed.textSize.rows), bytesPerPixel: 4),
              let sound = device.makeTexture(descriptor: soundDesc),
              let previous = solid(.bgra8Unorm, [0, 0, 0, 0]),
              let lyrics = blank(sized(.bgra8Unorm, TrackFeed.lyricsSize.width, TrackFeed.lyricsSize.rowHeight * TrackFeed.lyricsSize.rows), bytesPerPixel: 4),
              let labels = blank(sized(.bgra8Unorm, TrackFeed.atlasSize.width, TrackFeed.atlasSize.height), bytesPerPixel: 4),
              let meta = blank(sized(.r32Float, TrackFeed.metaWidth, 8), bytesPerPixel: 4),
              let state = solid(.rgba32Float, [UInt8](repeating: 0, count: 16)) else { return nil }
        coverTexture = cover; clipTexture = clip; textTexture = text
        soundTexture = sound; blankPrevious = previous; lyricsTexture = lyrics; blankState = state

        labelsTexture = labels; labelMetaTexture = meta
        discTexture = disc; discMaterialTexture = discMaterial; logoTexture = logo; photoTexture = photo
        let discSide = TrackFeed.discSize
        disc.replace(region: MTLRegionMake2D(0, 0, discSide, discSide), mipmapLevel: 0, withBytes: TrackFeed.discPixels.colour, bytesPerRow: discSide * 4)
        discMaterial.replace(region: MTLRegionMake2D(0, 0, discSide, discSide), mipmapLevel: 0, withBytes: TrackFeed.discPixels.material, bytesPerRow: discSide * 4)
        var grey = [UInt8](repeating: 255, count: 512 * 512 * 4)
        for i in stride(from: 0, to: grey.count, by: 4) { grey[i] = 46; grey[i + 1] = 40; grey[i + 2] = 40 }
        photo.replace(region: MTLRegionMake2D(0, 0, 512, 512), mipmapLevel: 0, withBytes: grey, bytesPerRow: 512 * 4)
        cover.replace(region: MTLRegionMake2D(0, 0, coverSize, coverSize), mipmapLevel: 0, withBytes: TrackFeed.greyCover, bytesPerRow: coverSize * 4)
        super.init()
        generateMips([coverTexture, photoTexture])
        blitPipeline = makeBlitPipeline()
        blitPipeline8 = makeBlitPipeline(format: .bgra8Unorm)
        view.delegate = self
        audio.start()
    }

    private func makeBlitPipeline(format: MTLPixelFormat? = nil) -> MTLRenderPipelineState? {
        let source = """
        #include <metal_stdlib>
        using namespace metal;
        struct VOut { float4 position [[position]]; };
        vertex VOut copy_vs(uint vi [[vertex_id]]) {
            float x = float((vi << 1) & 2);
            float y = float(vi & 2);
            VOut o;
            o.position = float4(x * 2.0 - 1.0, y * 2.0 - 1.0, 0.0, 1.0);
            return o;
        }
        fragment float4 copy_fs(VOut in [[stage_in]], texture2d<float> t [[texture(0)]]) {
            return float4(t.read(uint2(in.position.xy)).rgb, 1.0);
        }
        """
        guard let library = try? device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "copy_vs")
        d.fragmentFunction = library.makeFunction(name: "copy_fs")
        d.colorAttachments[0].pixelFormat = format ?? displayFormat
        return try? device.makeRenderPipelineState(descriptor: d)
    }

    /// Compiles `source` and, if it is valid, makes it the shader that is drawn. A failing shader leaves
    /// the previous one running.
    func setShader(_ source: String, manifest: ShaderManifest) -> ShaderFailure? {
        if manifest.kind == .bar { return setBarShader(source, manifest: manifest) }
        let result = source.withCString { s in
            manifest.bridgeConfig.withCString { p in chroma_compile(s, p) }
        }
        guard let result else {
            return ShaderFailure(message: "the bridge returned nothing", line: 0, column: 0)
        }
        defer { chroma_compile_free(result) }
        let r = result.pointee
        if let error = r.error {
            return ShaderFailure(message: String(cString: error), line: Int(r.error_line), column: Int(r.error_column))
        }
        guard let msl = r.msl, let vs = r.vertex_name, let fs = r.fragment_name else {
            return ShaderFailure(message: "the bridge returned no MSL", line: 0, column: 0)
        }
        let wantsPrevious = manifest.uses.contains("previous")
        var newStatePipeline: MTLRenderPipelineState?
        do {
            let options = Self.compileOptions()
            let library = try device.makeLibrary(source: String(cString: msl), options: options)
            // SPIRV-Cross writes each entry point as its own source.
            let vsLibrary = try r.vertex_msl.map { try device.makeLibrary(source: String(cString: $0), options: options) } ?? library
            let stateLibrary = try r.state_msl.map { try device.makeLibrary(source: String(cString: $0), options: options) } ?? library
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = vsLibrary.makeFunction(name: String(cString: vs))
            d.fragmentFunction = library.makeFunction(name: String(cString: fs))
            d.colorAttachments[0].pixelFormat = wantsPrevious ? .rgba16Float : displayFormat
            let built = try device.makeRenderPipelineState(descriptor: d)
            if let stateName = r.state_name {
                let sd = MTLRenderPipelineDescriptor()
                sd.vertexFunction = vsLibrary.makeFunction(name: String(cString: vs))
                sd.fragmentFunction = stateLibrary.makeFunction(name: String(cString: stateName))
                sd.colorAttachments[0].pixelFormat = .rgba32Float
                newStatePipeline = try device.makeRenderPipelineState(descriptor: sd)
            }
            bar = nil
            governor.limits = Governor.Limits()
            pipeline = built
            pipelineFormat = d.colorAttachments[0].pixelFormat
        } catch {
            return ShaderFailure(message: "Metal: \(error.localizedDescription)", line: 0, column: 0)
        }
        usesPrevious = wantsPrevious
        uses = Set(manifest.uses)
        statePipeline = newStatePipeline
        usesState = newStatePipeline != nil
        manifestScale = manifest.scale
        reportedHealth = .ok
        governor.reset(fps: [30, 60, 120].contains(manifest.fps) ? manifest.fps : 60)
        view?.preferredFramesPerSecond = governor.fps
        feed.configure(manifest: manifest)
        restartFrames()
        return nil
    }

    private func setBarShader(_ source: String, manifest: ShaderManifest) -> ShaderFailure? {
        let (loaded, failure) = BarRenderer.load(source: source, manifest: manifest, device: device, queue: queue,
                                                 options: Self.compileOptions(), displayFormat: displayFormat)
        guard let loaded else { return failure }
        bar = loaded
        pipeline = nil
        statePipeline = nil
        usesState = false
        usesPrevious = false
        pipelineFormat = displayFormat
        uses = Set(manifest.uses)
        manifestScale = manifest.scale
        reportedHealth = .ok
        governor.limits = .bar
        governor.reset(fps: manifest.fps == 30 ? 30 : 60)
        view?.preferredFramesPerSecond = governor.fps
        feed.configure(manifest: manifest)
        barScene?.overflow = manifest.overflow
        barScene?.resetCounters()
        barScene?.wake()
        barIdleSince = nil
        restartFrames()
        return nil
    }

    private static func compileOptions() -> MTLCompileOptions {
        let options = MTLCompileOptions()
        options.fastMathEnabled = false         // the contract maps NaN to 0, so NaN must survive
        if #available(macOS 15.0, *) {
            switch ProcessInfo.processInfo.environment["CHROMA_MATH"] {
            case "fast": options.mathMode = .fast
            case "safe": options.mathMode = .safe
            // Relaxed lets the compiler reorder and approximate but still honours NaN, which the contract maps to 0.
            default: options.mathMode = .relaxed
            }
        }
        return options
    }

    /// The phone a bar shader is shown on (an iPad has none) and its screen in points.
    private var barDevice: DeviceProfile {
        guard let p = player?.profile, !p.isTablet else { return DeviceProfile.all[0] }
        return p
    }
    private var barScreen: CGSize { barDevice.size(landscape: player?.landscape ?? false) }

    /// Frame 0 again: a new shader or a new size. The previous frame starts out blank.
    private func restartFrames() {
        frameIndex = 0
        targets = []
        current = 0
        states = []
        stateIndex = 0
        bar?.restart()
    }

    private func makeTargets(width: Int, height: Int) {
        guard width > 0, height > 0, let queue = device.makeCommandQueue(), let cb = queue.makeCommandBuffer() else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        // Still holding targets of another size means no restart was asked for: the last picture is scaled into the new ones.
        let last = targets.count == 2 ? targets[1 - current] : nil
        targets = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
        if let last, targets.count == 2 {
            d.usage = [.renderTarget, .shaderRead, .shaderWrite]
            targets = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
            let scaler = MPSImageBilinearScale(device: device)
            for t in targets { scaler.encode(commandBuffer: cb, sourceTexture: last, destinationTexture: t) }
        }
        for t in targets where last == nil {            // blank both: "what this shader returned last frame" is 0 at frame 0
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = t
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            cb.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        current = 0
    }

    private func makeStates() {
        guard let queue = device.makeCommandQueue(), let cb = queue.makeCommandBuffer() else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: 16, height: 1, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        states = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
        for t in states {            // all slots start at zero
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = t
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            cb.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        stateIndex = 0
    }

    private func bind(_ encoder: MTLRenderCommandEncoder, previous: MTLTexture, state: MTLTexture) {
        encoder.setFragmentBytes(uniforms.storage, length: uniforms.size, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.setFragmentTextures(
            [coverTexture, clipTexture, textTexture, soundTexture, previous, lyricsTexture, state, labelsTexture, labelMetaTexture,
             discTexture, discMaterialTexture, logoTexture, photoTexture],
            range: 0..<13)
    }

    /// Fills the lower levels of a texture (for a blurred cover or photo).
    private func generateMips(_ textures: [MTLTexture]) {
        guard let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() else { return }
        for t in textures { blit.generateMipmaps(for: t) }
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()
    }

    /// 128 spectrum bands and 256 wave samples for the sound texture.
    func updateSound(spectrum: [Float], wave: [Float]) {
        var row = [Float](repeating: 0, count: 256)
        for i in 0..<min(128, spectrum.count) { row[i] = spectrum[i] }
        soundTexture.replace(region: MTLRegionMake2D(0, 0, 256, 1), mipmapLevel: 0, withBytes: row, bytesPerRow: 1024)
        var w = [Float](repeating: 0, count: 256)
        for i in 0..<min(256, wave.count) { w[i] = wave[i] }
        soundTexture.replace(region: MTLRegionMake2D(0, 1, 256, 1), mipmapLevel: 0, withBytes: w, bytesPerRow: 1024)
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Starting or ending a recording changes the size too: the shader carries on there, trails and state and all.
        if !resizingForRecording { restartFrames() }
    }

    /// The pixels the shader draws: the device's points at its screen scale, times the manifest's `scale` (a share of
    /// the screen's pixels) and the governor's cut. Without a device, the view's own size.
    private func desiredDrawableSize(_ view: MTKView) -> CGSize {
        if let recordingSize { return recordingSize }      // recording draws at the video's own size
        if bar != nil {                                    // the whole phone screen; the layers take `scale`
            let k = barDevice.nativeScale
            return CGSize(width: (barScreen.width * k).rounded(), height: (barScreen.height * k).rounded())
        }
        if fillsScreen {
            let k = (view.window?.backingScaleFactor ?? 2) * CGFloat(manifestScale * governor.scaleFactor)
            return CGSize(width: max((view.bounds.width * k).rounded(), 64), height: max((view.bounds.height * k).rounded(), 64))
        }
        guard let player else { return view.drawableSize }
        let k = player.profile.nativeScale * CGFloat(manifestScale * governor.scaleFactor)
        return CGSize(width: max((player.pointsSize.width * k).rounded(), 64), height: max((player.pointsSize.height * k).rounded(), 64))
    }

    private func stopShader() {
        bar = nil
        pipeline = nil
        statePipeline = nil
    }

    private func frameFinished(gpuTime: Double, failed: Bool, error: NSError?) {
        lastGPUTime = gpuTime
        gpuHistory.append(gpuTime * 1000)
        if gpuHistory.count > 120 { gpuHistory.removeFirst(gpuHistory.count - 120) }
        if failed {
            governor.fault(error)
            stopShader()
            return
        }
        if governor.record(gpuTime: gpuTime, deltaTime: lastDelta) {
            view?.preferredFramesPerSecond = governor.fps
        }
        if governor.health.isStopped { stopShader() }
        if governor.health != reportedHealth, let view {      // a change of state is told at once
            reportedHealth = governor.health
            onHealth?(governor.health, governor.gpuAverage * 1000, "\(Int(view.drawableSize.width)) × \(Int(view.drawableSize.height)) px · \(governor.fps) fps")
        }
    }

    func draw(in view: MTKView) {
        if paused { return }
        let wanted = desiredDrawableSize(view)
        if view.drawableSize != wanted {
            view.drawableSize = wanted
            return
        }
        resizingForRecording = false
        if bar != nil && barIsIdle(view) { return }
        guard hasShader, let drawable = view.currentDrawable, var display = view.currentRenderPassDescriptor,
              let commands = queue.makeCommandBuffer() else { return }
        let screenDescriptor = display          // the real screen, which `display` may be swapped away from
        // A requested picture is drawn into a texture of its own instead of the screen, in this very frame.
        var captureTexture: MTLTexture?
        var captureWaiter: CheckedContinuation<Data?, Never>?
        if let waiter = captureWaiter0 {
            captureWaiter0 = nil
            let cd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: outputFormat, width: Int(view.drawableSize.width),
                                                              height: Int(view.drawableSize.height), mipmapped: false)
            cd.usage = [.renderTarget]
            cd.storageMode = device.readbackStorageMode
            if let t = device.makeTexture(descriptor: cd) {
                let pd = MTLRenderPassDescriptor()
                pd.colorAttachments[0].texture = t
                pd.colorAttachments[0].loadAction = .dontCare
                pd.colorAttachments[0].storeAction = .store
                display = pd
                captureTexture = t
                captureWaiter = waiter
            } else { waiter.resume(returning: nil) }
        }
        let width = Int(view.drawableSize.width), height = Int(view.drawableSize.height)
        if usesPrevious && (targets.count != 2 || targets[0].width != width || targets[0].height != height) {
            makeTargets(width: width, height: height)
            guard targets.count == 2 else { return }
        }

        let now = CACurrentMediaTime()
        let dt = Float(min(max(now - (lastFrame ?? now), 0), 0.1))
        lastDelta = Double(dt)
        lastFrame = now
        time += dt
        let tStart = CACurrentMediaTime()
        let heard = audio.update(deltaTime: dt)
        lastHeard = heard
        motionTime += dt * heard.motionRate
        audioReportClock += dt
        if audioReportClock > 0.1 {
            audioReportClock = 0
            onAudio?(audio.status, heard.level)
        }
        updateSound(spectrum: heard.spectrum, wave: heard.wave)
        let tAudio = CACurrentMediaTime()
        let pf = bar != nil ? stepBar(deltaTime: dt, now: now) : (devicePlayer?.frameData(now: now, deltaTime: dt) ?? PlayerFrame())
        let tPlayer = CACurrentMediaTime()
        // Points are the device's: the drawn area is that many pixels across.
        var ppp: Float = devicePlayer.map { Float(view.drawableSize.width / $0.pointsSize.width) }
            ?? (recordingSize != nil && view.bounds.width > 0 ? Float(view.drawableSize.width / view.bounds.width)
                : Float(view.window?.backingScaleFactor ?? 2))
        var shaderSize = view.drawableSize
        if bar != nil {                 // a bar shader's pixels: the canvas at `scale` of the screen's
            ppp = Float(view.drawableSize.width / barScreen.width * CGFloat(manifestScale * governor.scaleFactor))
            shaderSize = barSize(pixelsPerPoint: ppp)
        }
        let track = feed.update(deltaTime: dt, heard: heard, pixelsPerPoint: CGFloat(ppp), resolution: shaderSize)
        upload(track)
        let tTrack = CACurrentMediaTime()
        fillFrame(size: shaderSize, deltaTime: dt, heard: heard, track: track, player: pf, pixelsPerPoint: ppp)
        if bar != nil { fillBar(pixelsPerPoint: ppp) }
        let tFill = CACurrentMediaTime()
        if debugLog {
            debugClock += dt
            if debugClock > 1 {
                debugClock = 0
                fputs(String(format: "audio %@ level %.2f bass %.2f mid %.2f treble %.2f bright %.2f beats %.0f bpm %.1f pos %.1f line %.0f of %.0f track \"%@\" playing %.0f taps %.0f downs %.0f els %d/%d\n",
                             "\(audio.status)", heard.level, heard.bass, heard.mid, heard.treble, heard.brightness,
                             heard.beatCount, heard.bpm, track.position, track.lyricIndex, track.lyricCount, feed.nowPlaying.track?.title ?? "-", track.playing, pf.touch.tapCount, pf.touch.downCount, pf.touch.tapElement, pf.touch.downElement), stderr)
            }
        }

        // Recording: the picture goes into an offscreen texture first, then to the screen, and is read back from there.
        var recordTexture: MTLTexture?
        if let rec = recorder, captureTexture == nil, (width & ~1) == rec.width, (height & ~1) == rec.height, blitPipeline != nil {
            if recordTextures.count != 3 || recordTextures[0].width != width || recordTextures[0].height != height || recordTextures[0].pixelFormat != outputFormat {
                let rd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: outputFormat, width: width, height: height, mipmapped: false)
                rd.usage = [.renderTarget, .shaderRead]
                rd.storageMode = device.readbackStorageMode
                recordTextures = (0..<3).compactMap { _ in device.makeTexture(descriptor: rd) }
            }
            if recordTextures.count == 3 {
                let t = recordTextures[recordIndex % 3]
                recordIndex += 1
                let pd = MTLRenderPassDescriptor()
                pd.colorAttachments[0].texture = t
                pd.colorAttachments[0].loadAction = .dontCare
                pd.colorAttachments[0].storeAction = .store
                display = pd
                recordTexture = t
            }
        }

        runBenchmarkIfAsked(view)
        if recorder == nil { calibrateIfNeeded(view) }        // the recording's size says nothing about the preview's
        // A bar shader's layers go in a command buffer of their own, so the GPU time measured is the shader's and not the
        // mock screen's around it.
        guard let work = bar == nil ? commands : queue.makeCommandBuffer(), encode(into: work, display: display) else {
            captureWaiter?.resume(returning: nil); return
        }
        if let bar, let scene = barScene {
            let np = feed.nowPlaying
            bar.composite(into: commands, display: display, width: width, height: height, snapshot: barSnapshot, hidden: scene.hiddenLayers,
                          title: np.track?.title ?? "Nothing playing", artist: np.track?.artist ?? "Chroma", cover: np.artwork)
        }
        if let recordTexture, let rec = recorder, let blitPipeline,
           let out = commands.makeRenderCommandEncoder(descriptor: screenDescriptor) {
            out.setRenderPipelineState(blitPipeline)
            out.setFragmentTexture(recordTexture, index: 0)
            out.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            out.endEncoding()
            rec.appendAudio(audio.takeRecordedSamples())
            let stamp = now
            // The video wants 8-bit BGRA: the GPU converts the picture once more into a texture the CPU can copy as it is.
            var readable = recordTexture
            if recordBGRA.count != 3 || recordBGRA[0].width != width || recordBGRA[0].height != height {
                let bd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
                bd.usage = [.renderTarget]
                bd.storageMode = device.readbackStorageMode
                recordBGRA = (0..<3).compactMap { _ in device.makeTexture(descriptor: bd) }
            }
            if recordBGRA.count == 3, let blit8 = blitPipeline8 {
                let target = recordBGRA[(recordIndex + 2) % 3]
                let bp = MTLRenderPassDescriptor()
                bp.colorAttachments[0].texture = target
                bp.colorAttachments[0].loadAction = .dontCare
                bp.colorAttachments[0].storeAction = .store
                if let out2 = commands.makeRenderCommandEncoder(descriptor: bp) {
                    out2.setRenderPipelineState(blit8)
                    out2.setFragmentTexture(recordTexture, index: 0)
                    out2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    out2.endEncoding()
                    readable = target
                }
            }
            let frameTexture = readable
            commands.synchronizeForCPU(frameTexture)
            commands.addCompletedHandler { cb in
                if cb.status != .error { rec.appendFrame(frameTexture, at: stamp) }
            }
        }
        if let captureTexture, let captureWaiter {
            let format = outputFormat
            let maxWidth = captureMaxWidth
            commands.synchronizeForCPU(captureTexture)
            commands.addCompletedHandler { cb in
                captureWaiter.resume(returning: cb.status == .error ? nil : ShaderRenderer.pngData(of: captureTexture, format: format, maxWidth: maxWidth))
            }
        }

        work.addCompletedHandler { [weak self] cb in
            let t = cb.gpuEndTime - cb.gpuStartTime
            let failed = cb.status == .error
            let error = cb.error as NSError?
            Task { @MainActor [weak self] in self?.frameFinished(gpuTime: t, failed: failed, error: error) }
        }
        healthClock += dt
        statFrames += 1
        if now - fpsWindowStart >= 1 {                      // the frame rate that is really reached
            measuredFPS = Double(statFrames) / (now - fpsWindowStart)
            statFrames = 0
            fpsWindowStart = now
        }
        if healthClock > 0.25 {
            healthClock = 0
            var info = String(format: "%.0f × %.0f px · %d fps · scale %.2f", view.drawableSize.width, view.drawableSize.height,
                              governor.fps, manifestScale * governor.scaleFactor)
            if let base = governor.baseCost { info += String(format: " · %.1f ms bei vollem Takt", base * 1000) }
            onHealth?(governor.health, (governor.baseCost ?? governor.gpuAverage) * 1000, info)
            onStats?(PerfStats(liveMs: governor.gpuAverage * 1000, fullClockMs: governor.baseCost.map { $0 * 1000 },
                               slowestMs: gpuHistory.max() ?? 0, fps: measuredFPS, targetFPS: governor.fps,
                               history: gpuHistory.suffix(90).map { Float($0) }))
        }
        if work !== commands { work.commit() }
        commands.present(drawable)
        commands.commit()
        frameIndex &+= 1
        if profiling {
            let tEnd = CACurrentMediaTime()
            let gap = tEnd - profLast
            profLast = tEnd
            profWorst = max(profWorst, gap)
            if gap > 0.025 { profLate += 1 }
            let parts = [tAudio - tStart, tPlayer - tAudio, tTrack - tPlayer, tFill - tTrack, tEnd - tFill, tEnd - tStart]
            for i in 0..<6 { profSums[i] += parts[i] }
            profFrames += 1
            if tEnd - profStart > 2 {
                let n = Double(profFrames), span = tEnd - profStart
                fputs(String(format: "profile: %.0f fps | cpu ms: audio %.2f player %.2f track %.2f frame %.2f encode %.2f total %.2f | gpu %.2f ms | worst gap %.0f ms, %d late | %dx%d\n",
                             n / span, profSums[0] / n * 1000, profSums[1] / n * 1000, profSums[2] / n * 1000, profSums[3] / n * 1000,
                             profSums[4] / n * 1000, profSums[5] / n * 1000, governor.gpuAverage * 1000, profWorst * 1000, profLate, width, height), stderr)
                profSums = [Double](repeating: 0, count: 6)
                profFrames = 0
                profStart = tEnd
                profWorst = 0
                profLate = 0
            }
        }
    }

    /// The state pass, the shader's own pass and, for a shader that reads its last frame, the copy to the screen.
    private func encode(into commands: MTLCommandBuffer, display: MTLRenderPassDescriptor) -> Bool {
        if let bar {
            return bar.encodeLayers(into: commands, width: Int(barLayerSize.width), height: Int(barLayerSize.height),
                                    blank: blankPrevious, blankState: blankState) { encoder, layer, previous, state in
                barUniforms.set("barLayer", layer.index)
                bind(encoder, previous: previous, state: state)
            }
        }
        guard let pipeline else { return false }
        // The state pass first: chromaUpdate for each of the 16 slots, reading last frame's state.
        if usesState, let statePipeline {
            if states.count != 2 { makeStates() }
            if states.count == 2 {
                let sp = MTLRenderPassDescriptor()
                sp.colorAttachments[0].texture = states[1 - stateIndex]
                sp.colorAttachments[0].loadAction = .dontCare
                sp.colorAttachments[0].storeAction = .store
                if let se = commands.makeRenderCommandEncoder(descriptor: sp) {
                    se.setRenderPipelineState(statePipeline)
                    bind(se, previous: usesPrevious && targets.count == 2 ? targets[1 - current] : blankPrevious,
                         state: states[stateIndex])
                    se.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    se.endEncoding()
                    stateIndex = 1 - stateIndex
                }
            }
        }

        // The shader's own pass: straight to the screen, or into a float target when it wants its last frame.
        var pass = display
        if usesPrevious {
            pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = targets[current]
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
        }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        let previous = usesPrevious ? targets[1 - current] : blankPrevious
        bind(encoder, previous: previous, state: usesState && states.count == 2 ? states[stateIndex] : blankState)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        if usesPrevious, let blitPipeline,
           let out = commands.makeRenderCommandEncoder(descriptor: display) {
            out.setRenderPipelineState(blitPipeline)
            out.setFragmentTexture(targets[current], index: 0)
            out.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            out.endEncoding()
            current = 1 - current
        }

        return true
    }

    // MARK: capture

    // MARK: recording

    private(set) var recorder: PreviewRecorder?
    private var recordTextures: [MTLTexture] = []
    private var recordBGRA: [MTLTexture] = []
    private var recordIndex = 0
    private var recordingSize: CGSize?
    private var resizingForRecording = false
    /// What the last finished recording was: size, bit rate and the frames that made it into the file.
    private(set) var lastRecording: (width: Int, height: Int, bitRate: Int, frames: Int)?

    /// Starts writing the preview (and the sound) to `url`. False when the file cannot be made.
    func startRecording(to url: URL, resolution: RecordResolution = .current, codec: RecordCodec = .current) -> Bool {
        guard recorder == nil, let view else { return false }
        let withAudio = audio.source != .testSignal
        let size = resolution.size(for: bar != nil ? barScreen : (devicePlayer?.pointsSize ?? view.bounds.size))
        guard let rec = PreviewRecorder(url: url, width: Int(size.width), height: Int(size.height), fps: min(governor.fps, PreviewRecorder.maxFPS),
                                        codec: codec, audioSampleRate: withAudio ? audio.captureRate : nil) else { return false }
        recordingSize = size
        resizingForRecording = true
        // A faster preview would only draw frames the video leaves out, at the video's large size.
        view.preferredFramesPerSecond = min(governor.fps, PreviewRecorder.maxFPS)
        _ = audio.takeRecordedSamples(restart: true)
        governor.frozen = true
        recorder = rec
        return true
    }

    /// Ends the recording; `done` gets whether the file was written.
    func stopRecording(_ done: @escaping @MainActor (Bool) -> Void) {
        guard let rec = recorder else { done(false); return }
        recorder = nil
        recordingSize = nil
        resizingForRecording = true
        governor.thaw()
        view?.preferredFramesPerSecond = governor.fps
        recordTextures = []
        recordBGRA = []
        rec.finish { [weak self] ok in
            Task { @MainActor in
                self?.lastRecording = (rec.width, rec.height, rec.bitRate, rec.frames)
                done(ok)
            }
        }
    }

    /// What the shaders heard in the last frame.
    private(set) var lastHeard = AudioFeatures()
    private var captureMaxWidth = 900
    private var captureWaiter0: CheckedContinuation<Data?, Never>?

    /// A PNG of the next frame (at most 900 px wide), or nil when nothing is drawing.
    func capturePreview(maxWidth: Int = 900) async -> Data? {
        guard hasShader, !paused, captureWaiter0 == nil else { return nil }
        captureMaxWidth = maxWidth
        return await withCheckedContinuation { (c: CheckedContinuation<Data?, Never>) in
            captureWaiter0 = c
            Task { @MainActor [weak self] in            // nothing draws (window hidden): do not wait forever
                try? await Task.sleep(for: .seconds(3))
                if let w = self?.captureWaiter0 { self?.captureWaiter0 = nil; w.resume(returning: nil) }
            }
        }
    }

    nonisolated static func pngData(of texture: MTLTexture, format: MTLPixelFormat, maxWidth: Int = 900) -> Data? {
        let w = texture.width, h = texture.height
        guard w > 0, h > 0 else { return nil }
        let bytesPerPixel = format == .rgba16Float ? 8 : 4
        var raw = [UInt8](repeating: 0, count: w * h * bytesPerPixel)
        texture.getBytes(&raw, bytesPerRow: w * bytesPerPixel, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        var rgba = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h) {
            switch format {
            case .rgba16Float:
                for c in 0..<3 {
                    let half = raw.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: i * 8 + c * 2, as: UInt16.self) }
                    rgba[i * 4 + c] = UInt8(max(0, min(1, halfToFloat(half))) * 255 + 0.5)
                }
            case .bgra8Unorm, .bgra8Unorm_srgb:
                rgba[i * 4] = raw[i * 4 + 2]; rgba[i * 4 + 1] = raw[i * 4 + 1]; rgba[i * 4 + 2] = raw[i * 4]
            default:
                rgba[i * 4] = raw[i * 4]; rgba[i * 4 + 1] = raw[i * 4 + 1]; rgba[i * 4 + 2] = raw[i * 4 + 2]
            }
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              var image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider,
                                  decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        if w > maxWidth {
            let nw = maxWidth, nh = max(1, h * maxWidth / w)
            if let ctx = CGContext(data: nil, width: nw, height: nh, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) {
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: nw, height: nh))
                if let scaled = ctx.makeImage() { image = scaled }
            }
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    // MARK: cost map

    /// Times the picture tile by tile: each tile is drawn many times on its own (the rest of the screen is cut away
    /// with a scissor rectangle), so what each part of the screen costs shows up. Normal drawing stops meanwhile.
    func measureCostMap(progress: @escaping (Double) -> Void) async -> CostMap? {
        guard let pipeline, let view, !costMapRunning else { return nil }
        costMapRunning = true
        paused = true
        defer { costMapRunning = false; paused = false }

        let size = view.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 8, height > 8 else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pipelineFormat, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget]
        d.storageMode = .private
        guard let target = device.makeTexture(descriptor: d) else { return nil }
        let previousTexture = usesPrevious && targets.count == 2 ? targets[1 - current] : blankPrevious
        let stateTexture = usesState && states.count == 2 ? states[stateIndex] : blankState

        /// GPU seconds of `repeats` draws of the picture limited to `rect`.
        func time(_ rect: MTLScissorRect, repeats: Int) async -> Double? {
            guard let cb = queue.makeCommandBuffer() else { return nil }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = target
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .dontCare
            guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { return nil }
            enc.setRenderPipelineState(pipeline)
            bind(enc, previous: previousTexture, state: stateTexture)
            enc.setScissorRect(rect)
            for _ in 0..<repeats { enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3) }
            enc.endEncoding()
            return await withCheckedContinuation { (continuation: CheckedContinuation<Double?, Never>) in
                cb.addCompletedHandler { cb in
                    continuation.resume(returning: cb.status == .error ? nil : cb.gpuEndTime - cb.gpuStartTime)
                }
                cb.commit()
            }
        }

        let whole = MTLScissorRect(x: 0, y: 0, width: width, height: height)
        // Warm up so the GPU is at full clock, then see what the fixed cost of a pass is and what the whole picture costs.
        for _ in 0..<4 { _ = await time(whole, repeats: 8) }
        var overheads: [Double] = []
        for _ in 0..<3 { if let t = await time(MTLScissorRect(x: 0, y: 0, width: 1, height: 1), repeats: 0) { overheads.append(t) } }
        let overhead = overheads.min() ?? 0
        guard let wholeTime = await time(whole, repeats: 6) else { return nil }
        let perFrame = max((wholeTime - overhead) / 6, 1e-5)

        let cols = 6
        let rows = max(4, min(14, Int((Double(cols) * Double(height) / Double(width)).rounded())))
        let tiles = cols * rows
        // Enough draws per tile for a measurable time, but not so many that a heavy shader takes long.
        let repeats = max(12, min(64, Int(0.012 / (perFrame / Double(tiles)))))
        var ms = [Float](repeating: 0, count: tiles)
        for i in 0..<tiles {
            let c = i % cols, r = i / cols
            let x0 = c * width / cols, x1 = (c + 1) * width / cols
            let y0 = r * height / rows, y1 = (r + 1) * height / rows
            guard let t = await time(MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), repeats: repeats) else { return nil }
            ms[i] = Float(max(t - overhead, 0) / Double(repeats) * 1000)
            progress(Double(i + 1) / Double(tiles))
        }
        return CostMap(cols: cols, rows: rows, pixelsWide: width, pixelsHigh: height, ms: ms)
    }

    // MARK: benchmark

    /// GPU time per frame at full clock for each draw scale (a share of the device's native pixels), median of a few dozen frames.
    func benchmark(scales: [Double]) -> [(scale: Double, width: Int, height: Int, ms: Double)] {
        guard hasShader, let player, !benchmarkRunning else { return [] }
        benchmarkRunning = true
        paused = true
        defer { benchmarkRunning = false; paused = false }
        var out: [(Double, Int, Int, Double)] = []
        for t in scales {
            let points = bar == nil ? player.pointsSize : barScreen
            let native = bar == nil ? player.profile.nativeScale : barDevice.nativeScale
            let size = CGSize(width: (points.width * native * t).rounded(), height: (points.height * native * t).rounded())
            guard size.width >= 16, size.height >= 16 else { continue }
            var times = measureFullClock(size: size, maxFrames: 46, skip: 10, timeLimit: 2).sorted()
            if times.isEmpty { break }
            let median = times[times.count / 2]
            times.removeAll()
            out.append((t, Int(size.width), Int(size.height), median * 1000))
        }
        return out
    }
    private var benchmarkRunning = false

    private var benchStarted = false
    private var calibrating = false

    /// Draws frames back to back off screen, waiting for each, and returns every frame's GPU time (seconds) after
    /// `skip` warm-up frames. Stops after `maxFrames` frames or `timeLimit` seconds. Frame-rate limits make the GPU slow
    /// down, so this is the only way to see what a frame costs at full clock speed.
    private func measureFullClock(size: CGSize, maxFrames: Int, skip: Int, timeLimit: Double) -> [Double] {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: displayFormat, width: Int(size.width), height: Int(size.height), mipmapped: false)
        d.usage = [.renderTarget]
        d.storageMode = .private
        guard let target = device.makeTexture(descriptor: d) else { return [] }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        var times: [Double] = []
        let dt: Float = 1.0 / 60
        let started = CACurrentMediaTime()
        for i in 0..<maxFrames {
            time += dt
            let heard = audio.update(deltaTime: dt)
            motionTime += dt * heard.motionRate
            updateSound(spectrum: heard.spectrum, wave: heard.wave)
            let isBar = bar != nil
            let pf = isBar ? stepBar(deltaTime: dt, now: CACurrentMediaTime()) : (player?.frameData(now: CACurrentMediaTime(), deltaTime: dt) ?? PlayerFrame())
            var ppp: Float = player.map { Float(size.width / $0.pointsSize.width) } ?? 2
            var shaderSize = size
            if isBar {
                // `size` is the screen drawn: at a calibration its pixels, scaled to the shader's.
                let screenScale = size.width / barScreen.width
                let isScreen = abs(screenScale - barDevice.nativeScale) < 0.01 && !benchmarkRunning
                ppp = Float(screenScale * (isScreen ? CGFloat(manifestScale * governor.scaleFactor) : 1))
                shaderSize = barSize(pixelsPerPoint: ppp)
            }
            let track = feed.update(deltaTime: dt, heard: heard, pixelsPerPoint: CGFloat(ppp), resolution: shaderSize)
            upload(track)
            fillFrame(size: shaderSize, deltaTime: dt, heard: heard, track: track, player: pf, pixelsPerPoint: ppp)
            if isBar { fillBar(pixelsPerPoint: ppp) }
            guard let cb = queue.makeCommandBuffer(), encode(into: cb, display: pass) else { break }
            cb.commit()
            cb.waitUntilCompleted()
            if cb.status == .error {
                governor.fault(cb.error as NSError?)
                stopShader()
                return []
            }
            if i >= skip { times.append(cb.gpuEndTime - cb.gpuStartTime) }
            frameIndex &+= 1
            if CACurrentMediaTime() - started > timeLimit { break }
        }
        return times
    }

    /// Times a short burst once the shader has warmed up, so the governor decides by what a frame really costs.
    private func calibrateIfNeeded(_ view: MTKView) {
        guard governor.baseCost == nil, !calibrating, frameIndex > 45, !governor.health.isStopped else { return }
        calibrating = true
        defer { calibrating = false }
        var times = measureFullClock(size: view.drawableSize, maxFrames: 26, skip: 6, timeLimit: 0.35)
        guard !times.isEmpty else {
            governor.calibrated(cost: governor.gpuAverage)   // nothing could be timed: fall back to the live number
            return
        }
        times.sort()
        governor.calibrated(cost: times[times.count / 2])
    }

    /// CHROMA_BENCH=<frames>: draws that many frames back to back off screen and prints the mean GPU time of one
    /// frame at full clock speed, then quits.
    private func runBenchmarkIfAsked(_ view: MTKView) {
        guard !benchStarted, frameIndex > 45, let text = ProcessInfo.processInfo.environment["CHROMA_BENCH"],
              let frames = Int(text), frames > 40 else { return }
        benchStarted = true
        var times = measureFullClock(size: view.drawableSize, maxFrames: frames, skip: 40, timeLimit: 60)
        times.sort()
        let mean = times.reduce(0, +) / Double(max(times.count, 1))
        fputs(String(format: "bench: mean %.3f ms  median %.3f ms  best %.3f ms  (%d frames, %.0fx%.0f px)\n",
                     mean * 1000, (times.isEmpty ? 0 : times[times.count / 2]) * 1000, (times.first ?? 0) * 1000, times.count,
                     view.drawableSize.width, view.drawableSize.height), stderr)
        exit(0)
    }

    // MARK: tab bar

    private func stepBar(deltaTime dt: Float, now: Double) -> PlayerFrame {
        guard let scene = barScene, let player else { return PlayerFrame() }
        let np = feed.nowPlaying
        let progress = np.track.map { $0.duration > 0 ? min(np.currentPosition() / $0.duration, 1) : 0 } ?? 0
        barSnapshot = scene.step(profile: barDevice, landscape: player.landscape, deltaTime: dt, now: now, progress: progress)
        return scene.playerFrame(barSnapshot, profile: barDevice, landscape: player.landscape, tilt: player.tilt)
    }

    /// The layers' size in pixels.
    private func barSize(pixelsPerPoint: Float) -> CGSize {
        let c = barSnapshot.canvas.size
        barLayerSize = CGSize(width: max((c.width * CGFloat(pixelsPerPoint)).rounded(), 8), height: max((c.height * CGFloat(pixelsPerPoint)).rounded(), 8))
        return barLayerSize
    }

    private func fillBar(pixelsPerPoint: Float) {
        let u = barUniforms, s = barSnapshot
        func put(_ name: String, _ v: SIMD4<Float>) { u.set(name, floats: [v.x, v.y, v.z, v.w]) }
        u.set("barContracted", s.contracted)
        u.set("barHandOff", s.handOff)
        u.set("barShown", s.shown)
        put("barCanvas", SIMD4(Float(s.canvas.width), Float(s.canvas.height), s.overflow, pixelsPerPoint))
        put("barRect", s.barRect)
        put("barTab", s.tab)
        put("barPress", s.press)
        put("barMorph", s.morph)
        put("barInfo", s.info)
        put("barTrack", s.trackInfo)
        for i in 0..<8 { u.set("barRadii", floats: Array(s.radii[i * 4..<i * 4 + 4]), element: i) }
    }

    /// C10: paused or with nothing playing, the bar draws on for 1.6 s and then at `idle` frames a second (0 keeps the
    /// last frame); a touch wakes it for 3 s. With Reduce Motion it keeps its first frame and draws one per track.
    private func barIsIdle(_ view: MTKView) -> Bool {
        guard let bar, let scene = barScene, recorder == nil, captureWaiter0 == nil, frameIndex > 2 else {
            barIdleSince = nil
            return false
        }
        let now = CACurrentMediaTime()
        // Anything changed from outside (a slider, a value set by hand, the sound's source, the device or the size of
        // the picture) must be seen even while nothing plays.
        var hasher = Hasher()
        hasher.combine(paramSlots)
        for (field, value) in audio.overrides.sorted(by: { $0.key.rawValue < $1.key.rawValue }) { hasher.combine(field.rawValue); hasher.combine(value) }
        hasher.combine(audio.source.rawValue)
        hasher.combine(view.drawableSize.width); hasher.combine(view.drawableSize.height)
        if let player { hasher.combine(player.profile); hasher.combine(player.landscape); hasher.combine(player.tilt.x); hasher.combine(player.tilt.y) }
        let inputs = hasher.finalize()
        if inputs != barInputs { barInputs = inputs; scene.wake() }
        // C10: nothing is drawn while the player is held fully open over the bar.
        if scene.handOff >= 1, barSnapshot.handOff >= 1 { return true }
        let np = feed.nowPlaying
        let track = np.track?.title ?? ""
        let changedTrack = track != barDrawnTrack
        barDrawnTrack = track
        let awake = now < scene.wakeUntil || barSnapshot.moving
        if scene.reduceMotion { return !awake && !changedTrack }
        let playing = np.track == nil ? true : np.playing
        if playing || awake || changedTrack {
            if barIdleSince != nil { view.preferredFramesPerSecond = governor.fps; barIdleSince = nil }
            return false
        }
        guard let since = barIdleSince else { barIdleSince = now; return false }
        guard now - since > 1.6 else { return false }
        if bar.manifest.idle == 0 { return true }
        view.preferredFramesPerSecond = bar.manifest.idle
        return false
    }

    private func upload(_ t: TrackFeed.Frame) {
        func put(_ texture: MTLTexture, _ pixels: [UInt8]?) {
            guard let pixels, pixels.count == texture.width * texture.height * 4 else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0,
                            withBytes: pixels, bytesPerRow: texture.width * 4)
        }
        if t.coverPixels != nil { put(coverTexture, t.coverPixels); generateMips([coverTexture]) }
        put(textTexture, t.textPixels)
        put(lyricsTexture, t.lyricsPixels)
        put(labelsTexture, t.labelAtlas)
        put(logoTexture, t.logoPixels)
        if let meta = t.labelMeta {
            labelMetaTexture.replace(region: MTLRegionMake2D(0, 0, TrackFeed.metaWidth, 8), mipmapLevel: 0,
                                     withBytes: meta, bytesPerRow: TrackFeed.metaWidth * 4)
        }
    }

    private func fillFrame(size: CGSize, deltaTime: Float, heard: AudioFeatures, track: TrackFeed.Frame, player pf: PlayerFrame, pixelsPerPoint: Float) {
        let u = uniforms
        u.set("resolution", floats: [Float(size.width), Float(size.height)])
        u.set("focus", floats: [pf.focus.x, pf.focus.y])
        u.set("focusRadius", pf.focusRadius)
        u.set("time", time)
        u.set("deltaTime", deltaTime)
        u.set("frameIndex", frameIndex)
        u.set("motion", motionTime)
        u.set("level", heard.level)
        u.set("bass", heard.bass)
        u.set("mid", heard.mid)
        u.set("treble", heard.treble)
        u.set("energy", heard.energy)
        u.set("brightness", heard.brightness)
        u.set("beat", heard.beat)
        u.set("beatCount", heard.beatCount)
        u.set("bpm", heard.bpm)
        if uses.contains("smooth") {
            u.set("levelSmooth", heard.level)
            u.set("bassSmooth", heard.bass)
        }
        easedPlaying += (track.playing - easedPlaying) * (1 - exp(-deltaTime / 0.1))
        u.set("playing", easedPlaying)
        u.set("position", track.position)
        u.set("duration", track.duration)
        u.set("progress", track.progress)
        u.set("sinceTrackChange", track.sinceTrackChange)
        u.set("trackSeed", track.trackSeed)
        // Device, tilt, layout and touch exist only for a shader that lists them.
        if uses.contains("device") {
            u.set("pixelsPerPoint", pixelsPerPoint)
            u.set("safeArea", floats: [pf.safeArea.x, pf.safeArea.y, pf.safeArea.z, pf.safeArea.w])
            u.set("isTablet", pf.isTablet)
            u.set("aspectRatio", pf.aspectRatio)
            u.set("landscape", pf.landscape)
        }
        if uses.contains("tilt") {
            u.set("tilt", floats: [pf.tilt.x, pf.tilt.y])
            if uses.contains("smooth") {
                easedTilt += (pf.tilt - easedTilt) * (1 - exp(-deltaTime / 0.35))
                u.set("tiltSmooth", floats: [easedTilt.x, easedTilt.y])
            }
        }
        if uses.contains("layout") {
            for id in 0..<Element.count {
                let r = pf.rects[id], st = pf.states[id]
                u.set("elementRects", floats: [r.x, r.y, r.z, r.w], element: id)
                u.set("elementStates", floats: [st.x, st.y, st.z, st.w], element: id)
            }
        }
        let t = pf.touch
        let hasLayout = uses.contains("layout")
        u.set("tapElement", hasLayout ? t.tapElement : -1)
        u.set("downElement", hasLayout ? t.downElement : -1)
        u.set("touchElements", ints: hasLayout ? [t.touchElements.x, t.touchElements.y, t.touchElements.z, t.touchElements.w] : [-1, -1, -1, -1])
        if uses.contains("touch") {
            for i in 0..<4 {
                u.set("touches", floats: [t.touches[i].x, t.touches[i].y, t.touches[i].z, t.touches[i].w], element: i)
                u.set("touchTimes", floats: [t.touchTimes[i].x, t.touchTimes[i].y, t.touchTimes[i].z, t.touchTimes[i].w], element: i)
            }
            u.set("tap", floats: [t.tap.x, t.tap.y, t.tap.z, t.tap.w])
            u.set("touchCount", t.touchCount)
            u.set("touchDown", t.touchDown)
            u.set("sinceTouch", t.sinceTouch)
            u.set("pinch", t.pinch)
            u.set("tapCount", t.tapCount)
            u.set("downCount", t.downCount)
            u.set("upCount", t.upCount)
            u.set("newTaps", t.newTaps)
            u.set("newDowns", t.newDowns)
            u.set("newUps", t.newUps)
        } else {
            u.set("sinceTouch", Float(10000))
            u.set("pinch", Float(1))
        }

        u.set("discReady", Float(1))
        u.set("discReal", Float(0))
        u.set("logoReady", track.logoReady)
        u.set("logoAspect", track.logoAspect)
        u.set("logoReal", Float(0))
        u.set("photoReady", Float(0))
        u.set("beatPhase", heard.beatPhase)
        u.set("beatConfidence", heard.beatConfidence)
        u.set("textReady", track.textReady)
        u.set("textAspect", floats: [track.textAspect.x, track.textAspect.y, track.textAspect.z, 0])
        if bar == nil {                  // a bar shader has the bar block in these bytes
            easedLyricsReady += (track.lyricsReady - easedLyricsReady) * (1 - exp(-deltaTime / 0.13))
            u.set("lyricsReady", easedLyricsReady)
            u.set("lyricsTiming", track.lyricsTiming)
            u.set("lyricIndex", track.lyricIndex)
            u.set("lyricCount", track.lyricCount)
            for r in 0..<4 { u.set("lyricLines", floats: [track.lyricLines[r].x, track.lyricLines[r].y, track.lyricLines[r].z, track.lyricLines[r].w], element: r) }
            for i in 0..<96 { let w = track.lyricWords[i]; u.set("lyricWords", floats: [w.x, w.y, w.z, w.w], element: i) }
        }
        for i in 0..<8 {
            let r = track.labelRects[i], s = track.labelSizes[i]
            u.set("labelRects", floats: [r.x, r.y, r.z, r.w], element: i)
            u.set("labelSizes", floats: [s.x, s.y, s.z, s.w], element: i)
        }
        for i in 0..<2 { let c = track.labelChars[i]; u.set("labelChars", floats: [c.x, c.y, c.z, c.w], element: i) }
        for e in 0..<3 { u.set("key", floats: Array(heard.key[e * 4..<e * 4 + 4]), element: e) }
        for e in 0..<8 { u.set("paramSlots", floats: Array(paramSlots[e * 4..<e * 4 + 4]), element: e) }
        let ease = 1 - exp(-deltaTime / 0.2)             // colours settle over about 0.6 s
        for i in 0..<3 { easedColors[i] += (track.colors[i] - easedColors[i]) * ease }
        u.set("color0", floats: [easedColors[0].x, easedColors[0].y, easedColors[0].z, 1])
        u.set("color1", floats: [easedColors[1].x, easedColors[1].y, easedColors[1].z, 1])
        u.set("color2", floats: [easedColors[2].x, easedColors[2].y, easedColors[2].z, 1])
        u.set("accent", floats: [0.3, 0.8, 0.6, 1])
    }
}
