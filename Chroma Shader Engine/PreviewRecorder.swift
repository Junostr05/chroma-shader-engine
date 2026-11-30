import AVFoundation
import CoreMedia
import Metal
import VideoToolbox

/// How large a recording is: the number of pixels on the picture's shorter side. While recording, the shader really
/// draws at this size (nothing is scaled up), whatever the manifest's `scale` says.
nonisolated enum RecordResolution: Int, CaseIterable, Identifiable {
    case p720 = 720, p1080 = 1080, p1440 = 1440

    static let key = "recordResolution"
    static var current: RecordResolution {
        RecordResolution(rawValue: UserDefaults.standard.integer(forKey: key)) ?? .p1080
    }

    var id: Int { rawValue }
    var name: String { "\(rawValue)p" }

    /// The video's size for a picture with the proportions of `base`, both sides even, neither over 4096 (H.264).
    func size(for base: CGSize) -> CGSize {
        let short = min(base.width, base.height), long = max(base.width, base.height)
        guard short > 0 else { return .zero }
        let k = min(CGFloat(rawValue) / short, 4096 / long)
        return CGSize(width: CGFloat(Int((base.width * k).rounded()) & ~1), height: CGFloat(Int((base.height * k).rounded()) & ~1))
    }

    /// Video bits per second: for H.264 0.18 per pixel and frame, which keeps gradients and grain clean, within 12 to
    /// 60 Mbit/s. H.265 needs about 60 % of that for the same picture.
    static func bitRate(width: Int, height: Int, fps: Int, codec: RecordCodec) -> Int {
        let h264 = min(max(Int(Double(width * height * fps) * 0.18), 12_000_000), 60_000_000)
        return codec == .hevc ? h264 / 10 * 6 : h264
    }
}

/// How the video is compressed. H.264 plays everywhere; H.265 (HEVC) makes smaller files.
nonisolated enum RecordCodec: String, CaseIterable, Identifiable {
    case h264, hevc

    static let key = "recordCodec"
    /// Used until a format is chosen. Intel gets H.264: its H.265 recordings dropped most frames (seen under Rosetta).
#if arch(x86_64)
    static let standard = RecordCodec.h264
#else
    static let standard = RecordCodec.hevc
#endif
    static var current: RecordCodec {
        UserDefaults.standard.string(forKey: key).flatMap(RecordCodec.init) ?? standard
    }

    var id: String { rawValue }
    var name: String { self == .h264 ? "H.264" : "H.265" }
}

/// Writes the preview to an MP4 file: H.264 or H.265 video from the frames the renderer hands over, and the sound that was heard as
/// an AAC track. All calls are safe from any thread.
nonisolated final class PreviewRecorder: @unchecked Sendable {
    let url: URL
    let width: Int
    let height: Int
    let bitRate: Int
    /// Videos are at most this fast: 1440p at 120 frames a second is more than H.264 can hold, and shared files play at 60.
    static let maxFPS = 60
    private var lastFrame = -1.0

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var audio: AVAssetWriterInput?
    private let audioRate: Double
    private let queue = DispatchQueue(label: "chroma.record")
    private var firstFrame: Double?
    private var audioWritten = 0
    private var pending: [Float] = []
    private(set) var frames = 0
    private var failed = false
    private var halves: [UInt16] = []

    /// `width` and `height` are made even, as H.264 needs.
    init?(url: URL, width: Int, height: Int, fps: Int, codec: RecordCodec, audioSampleRate: Double?) {
        let w = width & ~1, h = height & ~1
        guard w >= 16, h >= 16, let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        self.url = url
        self.width = w
        self.height = h
        bitRate = RecordResolution.bitRate(width: w, height: h, fps: fps, codec: codec)
        self.writer = writer
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec == .hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate,
                AVVideoProfileLevelKey: codec == .hevc ? kVTProfileLevel_HEVC_Main_AutoLevel as String : AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: fps, AVVideoMaxKeyFrameIntervalDurationKey: 2,
            ],
        ])
        video.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: w, kCVPixelBufferHeightKey as String: h,
        ])
        audioRate = audioSampleRate ?? 0
        guard writer.canAdd(video) else { return nil }
        writer.add(video)
        if let rate = audioSampleRate {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 192_000,
            ])
            a.expectsMediaDataInRealTime = true
            if writer.canAdd(a) { writer.add(a); audio = a }
        }
        guard writer.startWriting() else { return nil }
        writer.startSession(atSourceTime: .zero)
    }

    /// One picture, taken from a texture the GPU has finished. `time` is the clock in seconds.
    func appendFrame(_ texture: MTLTexture, at time: Double) {
        queue.sync {
            guard !failed, writer.status == .writing, video.isReadyForMoreMediaData,
                  texture.width >= width, texture.height >= height, let pool = adaptor.pixelBufferPool else { return }
            // A faster preview hands over more frames than the video takes: the ones in between are left out.
            guard time - lastFrame > 0.75 / Double(Self.maxFPS) else { return }
            lastFrame = time
            if firstFrame == nil { firstFrame = time }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let pb = buffer else { return }
            CVPixelBufferLockBaseAddress(pb, [])
            if let base = CVPixelBufferGetBaseAddress(pb) {
                let rowBytes = CVPixelBufferGetBytesPerRow(pb)
                let bytes = base.assumingMemoryBound(to: UInt8.self)
                if texture.pixelFormat == .rgba16Float {
                    // The shaders draw in 16-bit floats: read them and convert to the 8-bit BGRA the video wants (alpha 1).
                    let count = width * height * 4
                    if halves.count != count { halves = [UInt16](repeating: 0, count: count) }
                    halves.withUnsafeMutableBytes {
                        texture.getBytes($0.baseAddress!, bytesPerRow: width * 8, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                    }
                    halves.withUnsafeBufferPointer { src in
                        for y in 0..<height {
                            var o = bytes + y * rowBytes
                            var i = y * width * 4
                            for _ in 0..<width {
                                let r = halfToFloat(src[i]), g = halfToFloat(src[i + 1]), b = halfToFloat(src[i + 2])
                                o[0] = UInt8(max(0, min(1, b)) * 255 + 0.5)
                                o[1] = UInt8(max(0, min(1, g)) * 255 + 0.5)
                                o[2] = UInt8(max(0, min(1, r)) * 255 + 0.5)
                                o[3] = 255
                                o += 4; i += 4
                            }
                        }
                    }
                } else {
                    // The GPU already made it 8-bit BGRA with alpha 1 (see the renderer): a plain copy.
                    texture.getBytes(base, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
                }
            }
            CVPixelBufferUnlockBaseAddress(pb, [])
            let pts = CMTime(seconds: max(time - (firstFrame ?? time), 0), preferredTimescale: 600)
            if adaptor.append(pb, withPresentationTime: pts) { frames += 1 } else { failed = true }
        }
    }

    /// Mono samples that were heard since the last call (at the sample rate given when the recorder was made).
    func appendAudio(_ new: [Float]) {
        guard !new.isEmpty else { return }
        queue.sync {
            guard !failed, firstFrame != nil, let audio, writer.status == .writing else { return }
            // Samples the encoder has no room for yet wait for the next call: leaving them out would shorten the sound.
            pending += new
            guard audio.isReadyForMoreMediaData else { return }
            let samples = pending
            var asbd = AudioStreamBasicDescription(
                mSampleRate: audioRate, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
                mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
            var format: CMAudioFormatDescription?
            guard CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                                 magicCookie: nil, extensions: nil, formatDescriptionOut: &format) == noErr, let format else { return }
            let bytes = samples.count * 4
            var block: CMBlockBuffer?
            guard CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                                      customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0,
                                                      blockBufferOut: &block) == noErr, let block else { return }
            let copied = samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes) }
            guard copied == noErr else { return }
            let pts = CMTime(value: CMTimeValue(audioWritten), timescale: CMTimeScale(audioRate))
            var sample: CMSampleBuffer?
            guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block, formatDescription: format,
                                                                       sampleCount: samples.count, presentationTimeStamp: pts,
                                                                       packetDescriptions: nil, sampleBufferOut: &sample) == noErr,
                  let sample else { return }
            if audio.append(sample) { audioWritten += samples.count; pending = [] }
        }
    }

    /// Ends the file; `done` is called with whether it was written.
    func finish(_ done: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            guard self.writer.status == .writing, self.frames > 0 else {
                self.writer.cancelWriting()
                done(false)
                return
            }
            self.video.markAsFinished()
            self.audio?.markAsFinished()
            self.writer.finishWriting { done(self.writer.status == .completed) }
        }
    }
}
