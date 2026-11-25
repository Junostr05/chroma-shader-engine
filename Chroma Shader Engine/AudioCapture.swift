import CoreAudio
import AudioToolbox
import os

/// Captures everything the Mac plays (a Core Audio process tap on the whole system output) and keeps the
/// latest samples, mixed down to mono. Needs macOS 14.2 and the "System Audio Recording" permission.
/// Thread-safe: the audio thread writes, any thread reads.
nonisolated final class AudioCapture: @unchecked Sendable {
    enum CaptureError: Error, CustomStringConvertible {
        case status(String, OSStatus)
        var description: String {
            switch self { case .status(let what, let s): return "\(what) failed (OSStatus \(s))" }
        }
    }

    private struct Ring {
        var samples = [Float](repeating: 0, count: 16384)
        var head = 0                      // where the next sample goes
        var written = 0                   // samples ever written
        var sampleRate: Double = 48000
    }

    private let ring = OSAllocatedUnfairLock(initialState: Ring())
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "chroma.audio", qos: .userInteractive)
    private var scratch = [Float](repeating: 0, count: 16384)

    var sampleRate: Double { ring.withLock { $0.sampleRate } }
    var totalSamples: Int { ring.withLock { $0.written } }

    func start() throws {
        stop()
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.muteBehavior = .unmuted
        desc.name = "Chroma"
        var status = AudioHardwareCreateProcessTap(desc, &tapID)
        guard status == noErr else { throw CaptureError.status("creating the process tap", status) }

        let outputUID = try Self.defaultOutputUID()
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Chroma Tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: desc.uuid.uuidString,
            ]],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &aggregateID)
        guard status == noErr else { stop(); throw CaptureError.status("creating the aggregate device", status) }

        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        status = AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format)
        guard status == noErr else { stop(); throw CaptureError.status("reading the tap format", status) }
        ring.withLock { $0.sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 48000 }

        status = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, queue) { [unowned self] _, input, _, _, _ in
            self.consume(input)
        }
        guard status == noErr else { stop(); throw CaptureError.status("creating the IO proc", status) }
        status = AudioDeviceStart(aggregateID, procID)
        guard status == noErr else { stop(); throw CaptureError.status("starting the device", status) }
    }

    func stop() {
        if let procID, aggregateID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    deinit { stop() }

    /// Audio thread: mix every channel down to mono and append.
    private func consume(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = buffers.first else { return }
        let channelsInFirst = max(Int(first.mNumberChannels), 1)
        let frames = min(Int(first.mDataByteSize) / (MemoryLayout<Float>.size * channelsInFirst), scratch.count)
        guard frames > 0 else { return }
        scratch.withUnsafeMutableBufferPointer { out in
            for i in 0..<frames { out[i] = 0 }
            var channels = 0
            for b in buffers {
                guard let data = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
                let n = max(Int(b.mNumberChannels), 1)
                let bufFrames = min(Int(b.mDataByteSize) / (MemoryLayout<Float>.size * n), frames)
                for c in 0..<n {
                    for i in 0..<bufFrames { out[i] += data[i * n + c] }
                    channels += 1
                }
            }
            let gain = 1 / Float(max(channels, 1))
            for i in 0..<frames { out[i] *= gain }
        }
        ring.withLock { r in
            let cap = r.samples.count
            var done = 0
            while done < frames {                          // up to the end of the ring, then round to its start
                let chunk = min(frames - done, cap - r.head)
                scratch.withUnsafeBufferPointer { src in
                    r.samples.withUnsafeMutableBufferPointer { dst in
                        (dst.baseAddress! + r.head).update(from: src.baseAddress! + done, count: chunk)
                    }
                }
                r.head = (r.head + chunk) % cap
                done += chunk
            }
            r.written += frames
        }
    }

    /// Adds mono samples that did not come from the system tap (an audio file that is playing).
    func append(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) {
        guard let base = samples.baseAddress, samples.count > 0 else { return }
        ring.withLock { r in
            r.sampleRate = sampleRate
            let cap = r.samples.count
            var done = 0
            let frames = samples.count
            while done < frames {
                let chunk = min(frames - done, cap - r.head)
                r.samples.withUnsafeMutableBufferPointer { dst in
                    (dst.baseAddress! + r.head).update(from: base + done, count: chunk)
                }
                r.head = (r.head + chunk) % cap
                done += chunk
            }
            r.written += frames
        }
    }

    /// The most recent `count` samples, oldest first (zeros where nothing has arrived yet). Copied in at most two blocks.
    func latest(_ count: Int) -> [Float] {
        ring.withLock { r in
            let cap = r.samples.count
            let n = min(count, cap)
            var out = [Float](repeating: 0, count: count)
            let start = (r.head - n + cap) % cap           // the n newest samples run from here up to head
            out.withUnsafeMutableBufferPointer { o in
                r.samples.withUnsafeBufferPointer { s in
                    let dst = o.baseAddress! + (count - n)
                    let first = min(n, cap - start)
                    dst.update(from: s.baseAddress! + start, count: first)
                    if first < n { (dst + first).update(from: s.baseAddress!, count: n - first) }
                }
            }
            return out
        }
    }

    private static func defaultOutputUID() throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        guard status == noErr else { throw CaptureError.status("finding the output device", status) }
        address.mSelector = kAudioDevicePropertyDeviceUID
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        status = AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid)
        guard status == noErr, let uid else { throw CaptureError.status("reading the output device's UID", status) }
        return uid.takeRetainedValue() as String
    }
}
