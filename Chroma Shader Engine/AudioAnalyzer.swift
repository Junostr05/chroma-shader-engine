import Accelerate
import Foundation

/// What the shaders hear, once a frame.
struct AudioFeatures {
    var level: Float = 0            // loudness 0...1
    var bass: Float = 0             // under 150 Hz
    var mid: Float = 0              // 150 Hz - 2 kHz
    var treble: Float = 0           // 2 - 12 kHz
    var energy: Float = 0           // loudness over the last few seconds
    var brightness: Float = 0       // where the sound's weight sits, low to high
    var motionRate: Float = 0.35    // the motion clock runs at this many times real time
    var beat: Float = 0             // 1 on a detected beat, fading out (x e^-5t)
    var beatCount: Float = 0
    var bpm: Float = 0              // 0 while unknown, else about 50...182
    var beatPhase: Float = 0        // 0 on the beat, rising to 1 just before the next; 0 while the tempo is unknown
    var beatConfidence: Float = 0   // how firmly beatPhase holds the song's beat
    var key = [Float](repeating: 0, count: 12)   // strength of each pitch class, C ... B
    var spectrum = [Float](repeating: 0, count: AudioAnalyzer.bandCount)
    var wave = [Float](repeating: 0, count: AudioAnalyzer.waveCount)
}

/// FFT analysis of the captured system audio: 2048-point Hann FFT, 128 log-spaced bands (30 Hz - 16 kHz),
/// with automatic gain, beat and tempo tracking and a chromagram.
final class AudioAnalyzer {
    static let fftSize = 2048
    static let bandCount = 128
    static let waveCount = 256
    private static let minFrequency: Float = 30
    private static let maxFrequency: Float = 16000

    enum Status: Equatable {
        case starting, listening, silent, failed(String)
    }
    private(set) var status: Status = .starting

    private let capture = AudioCapture()
    private let log2n = vDSP_Length(11)
    private let fft: FFTSetup
    private var window = [Float](repeating: 0, count: fftSize)
    private var windowed = [Float](repeating: 0, count: fftSize)
    private let realp = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private let imagp = UnsafeMutablePointer<Float>.allocate(capacity: fftSize / 2)
    private var squares = [Float](repeating: 0, count: fftSize / 2)
    private var binDB = [Float](repeating: 0, count: fftSize / 2)
    private var ampBuf = [Float](repeating: 0, count: fftSize / 2)       // amplitude of each FFT bin
    private var bandDBBuf = [Float](repeating: -140, count: bandCount)
    private var bandsBuf = [Float](repeating: 0, count: bandCount)

    // The bands' edges and centres never change, so they are worked out once (not with pow() every frame).
    private let bandLo: [Float]
    private let bandHi: [Float]
    private let bandCenter: [Float]
    private let bassBands: Range<Int>
    private let midBands: Range<Int>
    private let trebleBands: Range<Int>
    private let fluxWeights: [Float]            // the bands up to 5 kHz, bass counting double
    private let fluxWeightSum: Float
    // Pitch class of each FFT bin between C3 and 2 kHz, for one bin width.
    private var pitchClassWidth: Float = 0
    private var pitchClasses: [Int] = []
    private var pitchFirstBin = 0
    private var features = AudioFeatures()
    private var silentFor: Float = 0
    private var started = false

    // Automatic gain: the loudest band recently seen, in dB (decays 2 dB a second).
    private var peakDB: Float = -40
    // Beat tracking.
    private var previousBands = [Float](repeating: 0, count: bandCount)
    private var fluxHistory: [Float] = []          // about one second of flux values
    private var fluxPrev: Float = 0, fluxPrev2: Float = 0
    private var sinceBeat: Float = 10
    // Beat phase: a clock that runs at the tempo and is nudged to every detected beat.
    private var beatClock: Float = 0
    private var phaseConfidence: Float = 0
    private var phaseMisses = 0
    // Tempo: the onset strength sampled at 100 Hz, 10 seconds long.
    private static let onsetRate: Float = 100
    private var onsets = [Float](repeating: 0, count: 1024)
    private var onsetClock: Float = 0              // seconds, to place onsets on the 100 Hz grid
    private var onsetSlot = 0
    private var tempoClock: Float = 0
    private var tempoCandidate: Float = 0
    private var tempoVotes = 0
    private var listenedFor: Float = 0
    private var quietFor: Float = 0
    // Chromagram.
    private var chroma = [Float](repeating: 0, count: 12)

    init() {
        fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        let ratio = Self.maxFrequency / Self.minFrequency
        let count = Float(Self.bandCount)
        bandLo = (0..<Self.bandCount).map { Self.minFrequency * pow(ratio, Float($0) / count) }
        bandHi = (0..<Self.bandCount).map { Self.minFrequency * pow(ratio, Float($0 + 1) / count) }
        let centers = (0..<Self.bandCount).map { Self.minFrequency * pow(ratio, (Float($0) + 0.5) / count) }
        bandCenter = centers
        func range(_ from: Float, _ to: Float) -> Range<Int> {
            let idx = centers.indices.filter { centers[$0] >= from && centers[$0] < to }
            return (idx.first ?? 0)..<((idx.last ?? -1) + 1)
        }
        bassBands = range(0, 150)
        midBands = range(150, 2000)
        trebleBands = range(2000, 12000)
        let weights = centers.filter { $0 <= 5000 }.map { $0 < 200 ? Float(2) : Float(1) }
        fluxWeights = weights
        fluxWeightSum = weights.reduce(0, +)
        // A plain Hann window (mean 0.5), which the amplitude scaling in update() assumes.
        vDSP_hann_window(&window, vDSP_Length(Self.fftSize), Int32(vDSP_HANN_DENORM))
    }

    deinit {
        vDSP_destroy_fftsetup(fft)
        realp.deallocate()
        imagp.deallocate()
    }

    var debugSamples: Int { capture.totalSamples }
    var debugRate: Double { capture.sampleRate }

    /// Starts the capture over, for after the permission was granted.
    func restart() {
        capture.stop()
        started = false
        status = .starting
        start()
    }

    func start() {
        guard !started else { return }
        started = true
        do {
            try capture.start()
            status = .listening
        } catch {
            status = .failed("\(error)")
        }
    }

    /// Analyses the newest 2048 samples. Call once per drawn frame.
    /// A fixed, repeatable signal (120 bpm kick, slow mids, shimmering treble) instead of the real audio, for judging shaders.
    enum Source: String { case system, testSignal, file }

    /// Where the sound comes from: what the Mac plays, the fixed test signal, or an audio file played by the app.
    var source: Source = .system {
        didSet {
            guard source != oldValue else { return }
            if source == .testSignal { testClock = 0 }
            if oldValue == .file && source != .file { filePlayer.stop(); started = false; start() }
            if source == .file { capture.stop(); started = true; status = .listening }
        }
    }
    var testMode: Bool {
        get { source == .testSignal }
        set { source = newValue ? .testSignal : .system }
    }
    @MainActor lazy var filePlayer = AudioFilePlayer(capture: capture)
    private var testClock: Float = 0

    private func synthetic(_ dt: Float) -> AudioFeatures {
        testClock += dt
        let period: Float = 0.5
        let phase = testClock.truncatingRemainder(dividingBy: period)
        var f = AudioFeatures()
        f.beat = exp(-5 * phase)
        f.beatCount = floor(testClock / period) + 1
        f.bpm = 120
        f.beatPhase = phase / period
        f.beatConfidence = 1
        f.bass = clamp01(0.25 + 0.65 * f.beat)
        f.mid = clamp01(0.4 + 0.15 * sin(testClock * 1.7))
        f.treble = clamp01(0.3 + 0.2 * sin(testClock * 5.3) * sin(testClock * 0.9))
        f.level = clamp01(0.5 * f.bass + 0.3 * f.mid + 0.2 * f.treble)
        f.energy = 0.6
        f.brightness = 0.35
        f.motionRate = 0.9
        f.key[0] = 1; f.key[4] = 0.7; f.key[7] = 0.8
        for i in 0..<f.spectrum.count {
            let x = Float(i) / Float(f.spectrum.count - 1)
            func bump(_ c: Float, _ w: Float) -> Float { exp(-pow((x - c) / w, 2)) }
            f.spectrum[i] = clamp01(f.bass * bump(0.12, 0.08) + f.mid * bump(0.45, 0.15) + f.treble * bump(0.8, 0.12))
        }
        for i in 0..<f.wave.count {
            f.wave[i] = sin(2 * .pi * (Float(i) / Float(f.wave.count) * 3 + testClock * 2)) * f.level
        }
        return f
    }

    /// Values set by hand (the frame inspector) that replace what was heard.
    enum Field: String, CaseIterable, Identifiable {
        case level, bass, mid, treble, energy, brightness, beat, bpm
        var id: String { rawValue }
    }
    var overrides: [Field: Float] = [:]

    private var recordMark = 0
    var captureRate: Double { capture.sampleRate }
    /// The samples that arrived since the last call (for the recording), or none when the sound is the synthetic test signal.
    func takeRecordedSamples(restart: Bool = false) -> [Float] {
        let total = capture.totalSamples
        defer { recordMark = total }
        guard !restart, source != .testSignal else { return [] }
        let n = min(total - recordMark, 16000)
        return n > 0 ? capture.latest(n) : []
    }

    func update(deltaTime dt: Float) -> AudioFeatures {
        var f = heard(deltaTime: dt)
        for (field, v) in overrides {
            switch field {
            case .level: f.level = v
            case .bass: f.bass = v
            case .mid: f.mid = v
            case .treble: f.treble = v
            case .energy: f.energy = v
            case .brightness: f.brightness = v
            case .beat: f.beat = v
            case .bpm: f.bpm = v
            }
        }
        return f
    }

    private func heard(deltaTime dt: Float) -> AudioFeatures {
        if source == .testSignal { return synthetic(dt) }
        let n = Self.fftSize
        let samples = capture.latest(n + 1024)
        let sampleRate = Float(capture.sampleRate)

        // The newest 2048 samples are the last of `samples`; no copy of them is made.
        var rms: Float = 0
        samples.withUnsafeBufferPointer { sp in
            let recent = sp.baseAddress! + 1024
            vDSP_rmsqv(recent, 1, &rms, vDSP_Length(n))
            vDSP_vmul(recent, 1, window, 1, &windowed, 1, vDSP_Length(n))
        }
        let hasSignal = rms > 1e-5

        // Spectrum.
        var split = DSPSplitComplex(realp: realp, imagp: imagp)
        windowed.withUnsafeBufferPointer { wp in
            wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { c in
                vDSP_ctoz(c, 2, &split, 1, vDSP_Length(n / 2))
            }
        }
        vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
        vDSP_zvmags(&split, 1, &squares, 1, vDSP_Length(n / 2))
        // vDSP's real FFT is scaled by 2 and a Hann window halves a sine's peak, so amplitude A reads
        // A * n / 2 here: amplitude = 2 * |X| / n, and a full-scale sine is 0 dB.
        let binCount = n / 2
        var count = Int32(binCount)
        vvsqrtf(&ampBuf, squares, &count)
        var scale = 2 / Float(n)
        vDSP_vsmul(ampBuf, 1, &scale, &ampBuf, 1, vDSP_Length(binCount))
        var floorAmp: Float = 1e-7
        vDSP_vthr(ampBuf, 1, &floorAmp, &ampBuf, 1, vDSP_Length(binCount))
        vvlog10f(&binDB, ampBuf, &count)
        var twenty: Float = 20
        vDSP_vsmul(binDB, 1, &twenty, &binDB, 1, vDSP_Length(binCount))
        binDB[0] = binDB[1]

        let binWidth = sampleRate / Float(n)
        func bin(at freq: Float) -> Float {   // interpolated dB at a frequency
            let x = min(max(freq / binWidth, 0), Float(binCount - 1))
            let i = Int(x)
            let j = min(i + 1, binCount - 1)
            return binDB[i] + (binDB[j] - binDB[i]) * (x - Float(i))
        }

        // Band levels in dB.
        for b in 0..<Self.bandCount {
            let lo = bandLo[b], hi = bandHi[b]
            let firstBin = Int((lo / binWidth).rounded(.up))
            let lastBin = min(Int(hi / binWidth), binCount - 1)
            if lastBin >= firstBin && firstBin >= 1 {
                var db: Float = -200
                for k in firstBin...lastBin { db = max(db, binDB[k]) }
                bandDBBuf[b] = db
            } else {
                bandDBBuf[b] = bin(at: bandCenter[b])
            }
        }

        // Automatic gain, so quiet playback still fills the range: the loudest band recently seen sits near
        // -12 dB, with at most 30 dB of boost (never into the noise floor).
        if hasSignal {
            peakDB = max(bandDBBuf.max() ?? -140, peakDB - 2 * dt)
        }
        let boost = hasSignal ? min(max(-12 - peakDB, 0), 30) : 0

        var centroidNum: Float = 0, centroidDen: Float = 0
        for b in 0..<Self.bandCount {
            let v = clamp01((bandDBBuf[b] + boost + 70) / 60)
            bandsBuf[b] = v
            centroidNum += v * Float(b)
            centroidDen += v
        }
        let levelNow = hasSignal ? clamp01((20 * log10(max(rms, 1e-7)) + boost + 60) / 60) : 0

        // Smoothing: fast attack, slower release.
        let attack = 1 - exp(-dt / 0.02)
        let release = 1 - exp(-dt / 0.12)
        for b in 0..<Self.bandCount {
            let old = features.spectrum[b]
            features.spectrum[b] = old + (bandsBuf[b] - old) * (bandsBuf[b] > old ? attack : release)
        }

        func region(_ r: Range<Int>) -> Float {
            guard !r.isEmpty else { return 0 }
            var sum: Float = 0, top: Float = 0
            for b in r {
                let v = features.spectrum[b]
                sum += v; top = max(top, v)
            }
            return 0.5 * (sum / Float(r.count)) + 0.5 * top
        }
        features.bass = region(bassBands)
        features.mid = region(midBands)
        features.treble = region(trebleBands)

        let oldLevel = features.level
        features.level = oldLevel + (levelNow - oldLevel) * (levelNow > oldLevel ? attack : release)
        features.energy += (features.level - features.energy) * (1 - exp(-dt / 3))
        let centroid = centroidDen > 0.001 ? centroidNum / centroidDen / Float(Self.bandCount - 1) : 0
        features.brightness += (clamp01(centroid) - features.brightness) * (1 - exp(-dt / 0.3))
        features.motionRate = 0.35 + 0.9 * features.level
        features.wave = oscilloscope(samples)

        trackBeat(bands: bandsBuf, dt: dt, active: hasSignal)
        updateKey(binWidth: binWidth, dt: dt, active: hasSignal)

        // Is there any signal at all (or is the permission missing)?
        if case .failed = status {} else {
            silentFor = hasSignal ? 0 : silentFor + dt
            status = silentFor > 2 ? .silent : .listening
        }
        return features
    }

    // MARK: beat and tempo

    private func trackBeat(bands: [Float], dt: Float, active: Bool) {
        // Onset strength: spectral flux (positive change) over 30 Hz - 5 kHz, bass counting double.
        var flux: Float = 0
        for b in 0..<fluxWeights.count {
            flux += max(bands[b] - previousBands[b], 0) * fluxWeights[b]
        }
        let weightSum = fluxWeightSum
        previousBands = bands
        flux = active ? flux / max(weightSum, 1) : 0

        // A beat is a local peak of the flux well above its recent average.
        fluxHistory.append(flux)
        let keep = max(Int(1.0 / max(dt, 0.004)), 20)
        if fluxHistory.count > keep { fluxHistory.removeFirst(fluxHistory.count - keep) }
        var mean: Float = 0, deviation: Float = 0
        vDSP_normalize(fluxHistory, 1, nil, 1, &mean, &deviation, vDSP_Length(fluxHistory.count))
        sinceBeat += dt
        let threshold = mean + 1.6 * deviation + 0.02
        // The clock runs at the tempo between beats.
        if features.bpm > 0 {
            beatClock += dt * features.bpm / 60
            beatClock -= beatClock.rounded(.down)
        } else {
            beatClock = 0
            phaseConfidence = 0
        }
        if fluxPrev > threshold && fluxPrev >= fluxPrev2 && fluxPrev >= flux && sinceBeat > 0.25 {
            features.beat = 1
            features.beatCount += 1
            sinceBeat = 0
            if features.bpm > 0 {
                // How far the detected beat is from where the clock said it would be (a share of a beat).
                let error = beatClock < 0.5 ? beatClock : beatClock - 1
                phaseConfidence += (max(1 - 2.2 * abs(error), 0) - phaseConfidence) * 0.25
                if abs(error) < 0.35 {
                    beatClock -= error * 0.3          // bends gently to stay on the beat
                    beatClock -= beatClock.rounded(.down)
                    phaseMisses = 0
                } else {
                    phaseMisses += 1
                    if phaseMisses >= 3 { beatClock = 0; phaseMisses = 0 }   // the song's beat moved: jump to the new one
                }
            }
        } else {
            features.beat *= exp(-5 * dt)
            if sinceBeat > 2 { phaseConfidence *= exp(-dt / 4) }
        }
        features.beatPhase = features.bpm > 0 ? beatClock : 0
        features.beatConfidence = features.bpm > 0 ? phaseConfidence : 0
        fluxPrev2 = fluxPrev
        fluxPrev = flux

        // Tempo: keep the onset strength on a 100 Hz grid and look for its repeating period.
        onsetClock += dt
        let target = Int(onsetClock * Self.onsetRate)
        while onsetSlot < target {
            onsets[onsetSlot % onsets.count] = flux
            onsetSlot += 1
        }
        // Gaps between hits are not the end of the music: only a second of silence starts the tempo over.
        quietFor = active ? 0 : quietFor + dt
        listenedFor = quietFor > 1 ? 0 : listenedFor + dt
        tempoClock += dt
        if tempoClock > 0.5 {
            tempoClock = 0
            estimateTempo()
        }
    }

    private func estimateTempo() {
        let size = onsets.count
        guard listenedFor > 4, onsetSlot > size / 2 else {
            if listenedFor == 0 { features.bpm = 0; tempoVotes = 0 }
            return
        }
        // The last `count` slots in order, with their mean removed.
        let count = min(size, onsetSlot)
        var x = [Float](repeating: 0, count: count)
        for i in 0..<count { x[i] = onsets[(onsetSlot - count + i) % size] }
        var mean: Float = 0
        vDSP_meanv(x, 1, &mean, vDSP_Length(count))
        var negMean = -mean
        vDSP_vsadd(x, 1, &negMean, &x, 1, vDSP_Length(count))
        var zero: Float = 0
        vDSP_dotpr(x, 1, x, 1, &zero, vDSP_Length(count))
        guard zero > 1e-6 else { return }

        let minLag = Int(Self.onsetRate * 60 / 182), maxLag = min(Int(Self.onsetRate * 60 / 50), count / 2)
        var ac = [Float](repeating: 0, count: maxLag * 2 + 2)
        for lag in 1..<(maxLag * 2 + 1) where lag < count {
            var d: Float = 0
            x.withUnsafeBufferPointer { p in
                vDSP_dotpr(p.baseAddress!, 1, p.baseAddress! + lag, 1, &d, vDSP_Length(count - lag))
            }
            ac[lag] = d / Float(count - lag) / (zero / Float(count))
        }
        var best = 0, bestScore: Float = 0
        for lag in minLag...maxLag {
            let bpm = Self.onsetRate * 60 / Float(lag)
            // Prefer tempos near 120 BPM (a log-Gaussian prior), and credit the double and half period.
            let prior = exp(-pow(log2(bpm / 120), 2) / (2 * 0.8 * 0.8))
            var s = ac[lag] + 0.5 * ac[min(lag * 2, ac.count - 1)]
            if lag / 2 >= 1 { s += 0.25 * ac[lag / 2] }
            s *= prior
            if s > bestScore && ac[lag] >= ac[lag - 1] && ac[lag] >= ac[lag + 1] { bestScore = s; best = lag }
        }
        guard best > 0, ac[best] > 0.1 else { return }
        // Parabolic refinement of the peak.
        let a = ac[best - 1], b = ac[best], c = ac[best + 1]
        let denom = a - 2 * b + c
        let shift = denom != 0 ? 0.5 * (a - c) / denom : 0
        let bpm = Self.onsetRate * 60 / (Float(best) + max(-1, min(1, shift)))

        // Switch tempo only when the new estimate keeps agreeing.
        if features.bpm == 0 {
            features.bpm = bpm
        } else if abs(bpm - features.bpm) / features.bpm < 0.04 {
            features.bpm += (bpm - features.bpm) * 0.3
            tempoVotes = 0
        } else if abs(bpm - tempoCandidate) / max(tempoCandidate, 1) < 0.04 {
            tempoVotes += 1
            if tempoVotes >= 3 { features.bpm = bpm; tempoVotes = 0 }
        } else {
            tempoCandidate = bpm
            tempoVotes = 1
        }
    }

    // MARK: key

    /// Pitch-class strengths from the spectrum between C3 and 2 kHz.
    private func updateKey(binWidth: Float, dt: Float, active: Bool) {
        var raw = [Float](repeating: 0, count: 12)
        if active {
            if pitchClassWidth != binWidth {          // only when the sample rate changes
                pitchClassWidth = binWidth
                pitchFirstBin = Int((130 / binWidth).rounded(.up))
                let last = min(Int(2000 / binWidth), binDB.count - 1)
                pitchClasses = pitchFirstBin < last
                    ? (pitchFirstBin...last).map { k in
                        let midi = 69 + 12 * log2(Float(k) * binWidth / 440)
                        return ((Int(midi.rounded()) % 12) + 12) % 12      // 0 = C
                    }
                    : []
            }
            for (i, pc) in pitchClasses.enumerated() { raw[pc] += ampBuf[pitchFirstBin + i] }
        }
        let top = raw.max() ?? 0
        let k = 1 - exp(-dt / 0.4)
        for i in 0..<12 {
            let target: Float = top > 1e-6 ? raw[i] / top : 0
            chroma[i] += (target - chroma[i]) * k
            features.key[i] = chroma[i]
        }
    }

    /// 256 points (about 11 ms at 48 kHz), started at a rising zero crossing so a steady note holds still.
    private func oscilloscope(_ samples: [Float]) -> [Float] {
        let span = Self.waveCount * 2
        let total = samples.count
        var start = total - span
        let searchFrom = max(total - span - 512, 0)
        var i = total - span
        while i > searchFrom {
            if samples[i - 1] < 0 && samples[i] >= 0 { start = i; break }
            i -= 1
        }
        var out = [Float](repeating: 0, count: Self.waveCount)
        for k in 0..<Self.waveCount {
            let idx = start + k * 2
            out[k] = idx < total ? max(-1, min(1, samples[idx] * 2)) : 0
        }
        return out
    }

    private func clamp01(_ x: Float) -> Float { min(max(x, 0), 1) }
}
