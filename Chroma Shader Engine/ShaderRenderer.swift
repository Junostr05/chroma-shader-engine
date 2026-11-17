import MetalKit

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
    private let uniforms = FrameUniforms()
    private let sampler: MTLSamplerState
    private var pipeline: MTLRenderPipelineState?
    private var blitPipeline: MTLRenderPipelineState?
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
        guard let cover = sized(.bgra8Unorm, coverSize, coverSize),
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
        cover.replace(region: MTLRegionMake2D(0, 0, coverSize, coverSize), mipmapLevel: 0, withBytes: TrackFeed.greyCover, bytesPerRow: coverSize * 4)
        super.init()
        blitPipeline = makeBlitPipeline()
        view.delegate = self
        audio.start()
    }

    private func makeBlitPipeline() -> MTLRenderPipelineState? {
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
        d.colorAttachments[0].pixelFormat = displayFormat
        return try? device.makeRenderPipelineState(descriptor: d)
    }

    /// Compiles `source` and, if it is valid, makes it the shader that is drawn. A failing shader leaves
    /// the previous one running.
    func setShader(_ source: String, manifest: ShaderManifest) -> ShaderFailure? {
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
            let options = MTLCompileOptions()
            options.fastMathEnabled = false         // the contract maps NaN to 0, so NaN must survive
            if #available(macOS 15.0, *) {
                switch ProcessInfo.processInfo.environment["CHROMA_MATH"] {
                case "fast": options.mathMode = .fast
                case "relaxed": options.mathMode = .relaxed
                case "safe": options.mathMode = .safe
                // Relaxed lets the compiler reorder and approximate but still honours NaN, which the contract maps to 0.
                default: options.mathMode = .relaxed
                }
            }
            let library = try device.makeLibrary(source: String(cString: msl), options: options)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: String(cString: vs))
            d.fragmentFunction = library.makeFunction(name: String(cString: fs))
            d.colorAttachments[0].pixelFormat = wantsPrevious ? .rgba16Float : displayFormat
            let built = try device.makeRenderPipelineState(descriptor: d)
            if let stateName = r.state_name {
                let sd = MTLRenderPipelineDescriptor()
                sd.vertexFunction = library.makeFunction(name: String(cString: vs))
                sd.fragmentFunction = library.makeFunction(name: String(cString: stateName))
                sd.colorAttachments[0].pixelFormat = .rgba32Float
                newStatePipeline = try device.makeRenderPipelineState(descriptor: sd)
            }
            pipeline = built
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

    /// Frame 0 again: a new shader or a new size. The previous frame starts out blank.
    private func restartFrames() {
        frameIndex = 0
        targets = []
        current = 0
        states = []
        stateIndex = 0
    }

    private func makeTargets(width: Int, height: Int) {
        guard width > 0, height > 0, let queue = device.makeCommandQueue(), let cb = queue.makeCommandBuffer() else { return }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        targets = (0..<2).compactMap { _ in device.makeTexture(descriptor: d) }
        for t in targets {            // blank both: "what this shader returned last frame" is 0 at frame 0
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
            [coverTexture, clipTexture, textTexture, soundTexture, previous, lyricsTexture, state, labelsTexture, labelMetaTexture],
            range: 0..<9)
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

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { restartFrames() }

    /// The pixels the shader draws: the device's points at its screen scale, times the manifest's `scale` (a share of
    /// the screen's pixels) and the governor's cut. Without a device, the view's own size.
    private func desiredDrawableSize(_ view: MTKView) -> CGSize {
        guard let player else { return view.drawableSize }
        let k = player.profile.nativeScale * CGFloat(manifestScale * governor.scaleFactor)
        return CGSize(width: max((player.pointsSize.width * k).rounded(), 64), height: max((player.pointsSize.height * k).rounded(), 64))
    }

    private func stopShader() {
        pipeline = nil
        statePipeline = nil
    }

    private func frameFinished(gpuTime: Double, failed: Bool, error: NSError?) {
        lastGPUTime = gpuTime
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
        let wanted = desiredDrawableSize(view)
        if view.drawableSize != wanted {
            view.drawableSize = wanted
            return
        }
        guard let pipeline, let drawable = view.currentDrawable, let display = view.currentRenderPassDescriptor,
              let commands = queue.makeCommandBuffer() else { return }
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
        motionTime += dt * heard.motionRate
        audioReportClock += dt
        if audioReportClock > 0.1 {
            audioReportClock = 0
            onAudio?(audio.status, heard.level)
        }
        updateSound(spectrum: heard.spectrum, wave: heard.wave)
        let tAudio = CACurrentMediaTime()
        let pf = player?.frameData(now: now, deltaTime: dt) ?? PlayerFrame()
        let tPlayer = CACurrentMediaTime()
        // Points are the device's: the drawn area is that many pixels across.
        let ppp: Float = player.map { Float(view.drawableSize.width / $0.pointsSize.width) } ?? Float(view.window?.backingScaleFactor ?? 2)
        let track = feed.update(deltaTime: dt, heard: heard, pixelsPerPoint: CGFloat(ppp), resolution: view.drawableSize)
        upload(track)
        let tTrack = CACurrentMediaTime()
        fillFrame(size: view.drawableSize, deltaTime: dt, heard: heard, track: track, player: pf, pixelsPerPoint: ppp)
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

        runBenchmarkIfAsked(view)
        calibrateIfNeeded(view)
        guard encode(into: commands, display: display) else { return }

        commands.addCompletedHandler { [weak self] cb in
            let t = cb.gpuEndTime - cb.gpuStartTime
            let failed = cb.status == .error
            let error = cb.error as NSError?
            Task { @MainActor [weak self] in self?.frameFinished(gpuTime: t, failed: failed, error: error) }
        }
        healthClock += dt
        if healthClock > 0.25 {
            healthClock = 0
            var info = String(format: "%.0f × %.0f px · %d fps · scale %.2f", view.drawableSize.width, view.drawableSize.height,
                              governor.fps, manifestScale * governor.scaleFactor)
            if let base = governor.baseCost { info += String(format: " · %.1f ms bei vollem Takt", base * 1000) }
            onHealth?(governor.health, (governor.baseCost ?? governor.gpuAverage) * 1000, info)
        }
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

    // MARK: benchmark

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
            let pf = player?.frameData(now: CACurrentMediaTime(), deltaTime: dt) ?? PlayerFrame()
            let ppp: Float = player.map { Float(size.width / $0.pointsSize.width) } ?? 2
            let track = feed.update(deltaTime: dt, heard: heard, pixelsPerPoint: CGFloat(ppp), resolution: size)
            upload(track)
            fillFrame(size: size, deltaTime: dt, heard: heard, track: track, player: pf, pixelsPerPoint: ppp)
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

    private func upload(_ t: TrackFeed.Frame) {
        func put(_ texture: MTLTexture, _ pixels: [UInt8]?) {
            guard let pixels, pixels.count == texture.width * texture.height * 4 else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0,
                            withBytes: pixels, bytesPerRow: texture.width * 4)
        }
        put(coverTexture, t.coverPixels)
        put(textTexture, t.textPixels)
        put(lyricsTexture, t.lyricsPixels)
        put(labelsTexture, t.labelAtlas)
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
        u.set("textReady", track.textReady)
        u.set("textAspect", floats: [track.textAspect.x, track.textAspect.y, track.textAspect.z, 0])
        easedLyricsReady += (track.lyricsReady - easedLyricsReady) * (1 - exp(-deltaTime / 0.13))
        u.set("lyricsReady", easedLyricsReady)
        u.set("lyricsTiming", track.lyricsTiming)
        u.set("lyricIndex", track.lyricIndex)
        u.set("lyricCount", track.lyricCount)
        for r in 0..<4 { u.set("lyricLines", floats: [track.lyricLines[r].x, track.lyricLines[r].y, track.lyricLines[r].z, track.lyricLines[r].w], element: r) }
        for i in 0..<96 { let w = track.lyricWords[i]; u.set("lyricWords", floats: [w.x, w.y, w.z, w.w], element: i) }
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
