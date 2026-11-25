import AVFoundation

/// Plays an audio file through the speakers and feeds the same samples to the analysis, so shaders can be judged on
/// music that is identical every time. Used instead of the system audio tap (which would hear it twice).
@MainActor
final class AudioFilePlayer {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let capture: AudioCapture
    private var file: AVAudioFile?
    private var generation = 0

    private(set) var url: URL?
    private(set) var isPlaying = false
    var loops = true
    var name: String { url?.deletingPathExtension().lastPathComponent ?? "" }
    var duration: Double { file.map { Double($0.length) / $0.processingFormat.sampleRate } ?? 0 }

    init(capture: AudioCapture) {
        self.capture = capture
        engine.attach(node)
    }

    func load(_ url: URL) throws {
        stop()
        let file = try AVAudioFile(forReading: url)
        self.file = file
        self.url = url
        engine.disconnectNodeOutput(node)
        engine.connect(node, to: engine.mainMixerNode, format: file.processingFormat)
        engine.mainMixerNode.removeTap(onBus: 0)
        Self.installTap(on: engine.mainMixerNode, into: capture)
    }

    /// The tap runs on an audio thread: nothing here touches the main actor.
    private nonisolated static func installTap(on mixer: AVAudioMixerNode, into capture: AudioCapture) {
        mixer.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            guard let data = buffer.floatChannelData else { return }
            let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
            guard frames > 0, channels > 0 else { return }
            var mono = [Float](repeating: 0, count: frames)
            for c in 0..<channels { for i in 0..<frames { mono[i] += data[c][i] } }
            if channels > 1 { let g = 1 / Float(channels); for i in 0..<frames { mono[i] *= g } }
            mono.withUnsafeBufferPointer { capture.append($0, sampleRate: buffer.format.sampleRate) }
        }
    }

    func play() throws {
        guard file != nil else { return }
        if !engine.isRunning { try engine.start() }
        if !isPlaying { schedule(); node.play(); isPlaying = true }
    }

    func pause() {
        node.pause()
        isPlaying = false
    }

    func stop() {
        generation += 1
        node.stop()
        engine.mainMixerNode.removeTap(onBus: 0)
        if engine.isRunning { engine.stop() }
        isPlaying = false
    }

    /// Plays the file once; when it ends and loops are on, plays it again.
    private func schedule() {
        guard let file else { return }
        generation += 1
        let mine = generation
        file.framePosition = 0
        node.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == mine, self.isPlaying, self.loops else { return }
                self.schedule()
            }
        }
    }
}
