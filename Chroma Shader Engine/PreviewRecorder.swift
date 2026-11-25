import AVFoundation
import CoreMedia
import Metal

/// Writes the preview to an MP4 file: H.264 video from the frames the renderer hands over, and the sound that was heard as
/// an AAC track. All calls are safe from any thread.
nonisolated final class PreviewRecorder: @unchecked Sendable {
    let url: URL
    let width: Int
    let height: Int

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var audio: AVAssetWriterInput?
    private let audioRate: Double
    private let queue = DispatchQueue(label: "chroma.record")
    private var firstFrame: Double?
    private var audioWritten = 0
    private(set) var frames = 0
    private var failed = false
    private var halves: [UInt16] = []

    /// `width` and `height` are made even, as H.264 needs.
    init?(url: URL, width: Int, height: Int, audioSampleRate: Double?) {
        let w = width & ~1, h = height & ~1
        guard w >= 16, h >= 16, let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { return nil }
        self.url = url
        self.width = w
        self.height = h
        self.writer = writer
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: w, AVVideoHeightKey: h,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: max(w * h * 6, 4_000_000), AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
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
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000,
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
                                let r = Float(Float16(bitPattern: src[i])), g = Float(Float16(bitPattern: src[i + 1])), b = Float(Float16(bitPattern: src[i + 2]))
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
    func appendAudio(_ samples: [Float]) {
        guard !samples.isEmpty else { return }
        queue.sync {
            guard !failed, firstFrame != nil, let audio, audio.isReadyForMoreMediaData, writer.status == .writing else { return }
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
            if audio.append(sample) { audioWritten += samples.count }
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
