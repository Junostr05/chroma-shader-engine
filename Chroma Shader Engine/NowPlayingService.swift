import AppKit

struct TrackInfo: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: Double          // seconds, 0 when unknown
}

/// What a player reported at one moment.
struct PlayerSample {
    var track: TrackInfo
    var position: Double          // seconds into the track at the moment of the sample
    var playing: Bool
    var artworkURL: URL?
}

/// Asks the players for what they are playing. MediaRemote, the system-wide source, is closed to ordinary apps
/// on current macOS, so the players are asked directly (Apple Events: the system asks once per player).
nonisolated enum PlayerScripts {
    private static let sep = Character(UnicodeScalar(31))

    static func poll() -> PlayerSample? {
        if let s = spotify(), s.playing { return s }
        if let m = music(), m.playing { return m }
        // Nothing is playing: show a paused player's track rather than nothing.
        return spotify() ?? music()
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private static func run(_ source: String) -> String? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            if ProcessInfo.processInfo.environment["CHROMA_DEBUG_AUDIO"] != nil {
                fputs("player script failed: \(error[NSAppleScript.errorNumber] ?? "?") \(error[NSAppleScript.errorMessage] ?? "")\n", stderr)
            }
            return nil
        }
        if ProcessInfo.processInfo.environment["CHROMA_DEBUG_AUDIO"] != nil {
            let n = (result.stringValue ?? "nil").split(separator: Character(UnicodeScalar(31)), omittingEmptySubsequences: false).count
            fputs("player script ok: \(n) fields, \((result.stringValue ?? "nil").prefix(12))\n", stderr)
        }
        return result.stringValue
    }

    private static func number(_ s: Substring) -> Double {
        Double(s.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    static func spotify() -> PlayerSample? {
        guard isRunning("com.spotify.client") else { return nil }
        let out = run("""
        tell application "Spotify"
            set playerStateText to player state as text
            if playerStateText is "stopped" then return "stopped"
            set trk to current track
            set sepChar to (ASCII character 31)
            return playerStateText & sepChar & (id of trk) & sepChar & (name of trk) & sepChar & (artist of trk) & sepChar & (album of trk) & sepChar & (duration of trk) & sepChar & (player position) & sepChar & (artwork url of trk)
        end tell
        """)
        guard let out, out != "stopped" else { return nil }
        let f = out.split(separator: sep, omittingEmptySubsequences: false)
        guard f.count >= 8 else { return nil }
        let track = TrackInfo(id: "spotify:" + f[1], title: String(f[2]), artist: String(f[3]), album: String(f[4]),
                              duration: number(f[5]) / 1000)             // Spotify reports milliseconds
        return PlayerSample(track: track, position: number(f[6]), playing: f[0] == "playing",
                            artworkURL: URL(string: String(f[7])))
    }

    static func music() -> PlayerSample? {
        guard isRunning("com.apple.Music") else { return nil }
        let out = run("""
        tell application "Music"
            set playerStateText to player state as text
            if playerStateText is "stopped" then return "stopped"
            set trk to current track
            set sepChar to (ASCII character 31)
            return playerStateText & sepChar & (database ID of trk as text) & sepChar & (name of trk) & sepChar & (artist of trk) & sepChar & (album of trk) & sepChar & (duration of trk) & sepChar & (player position)
        end tell
        """)
        guard let out, out != "stopped" else { return nil }
        let f = out.split(separator: sep, omittingEmptySubsequences: false)
        guard f.count >= 7 else { return nil }
        let track = TrackInfo(id: "music:" + f[1], title: String(f[2]), artist: String(f[3]), album: String(f[4]),
                              duration: number(f[5]))
        return PlayerSample(track: track, position: number(f[6]), playing: f[0] == "playing", artworkURL: nil)
    }

    /// Tells a running player to do something ("playpause", "next track", "previous track", "set player position to 12").
    static func tell(_ app: String, _ command: String) {
        let bundle = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        guard isRunning(bundle), let script = NSAppleScript(source: "tell application \"\(app)\" to \(command)") else { return }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
    }

    /// Apple Music's artwork comes as image data from the player itself.
    static func musicArtwork() -> Data? {
        guard isRunning("com.apple.Music"), let script = NSAppleScript(source: """
        tell application "Music" to return data of artwork 1 of current track
        """) else { return nil }
        var error: NSDictionary?
        let d = script.executeAndReturnError(&error)
        return error == nil ? d.data : nil
    }
}

/// The track that is playing, polled once a second from Spotify and Apple Music, with the position kept
/// moving between polls. `CHROMA_FAKE_TRACK=1` plays a made-up track instead (for testing without a player).
@MainActor
final class NowPlayingService {
    private(set) var track: TrackInfo?
    private(set) var playing = false
    private(set) var artwork: CGImage?
    /// Bumped whenever the track (or its artwork) changed, so the feed knows to look again.
    private(set) var trackVersion = 0
    private(set) var artworkVersion = 0

    private var position = 0.0
    private var sampledAt = Date()
    private var polling: Task<Void, Never>?
    private var started = false
    private let fake = ProcessInfo.processInfo.environment["CHROMA_FAKE_TRACK"] != nil

    var isFake: Bool { fake }

    func start() {
        guard polling == nil, !started else { return }
        started = true
        if fake {
            startFake()
            return
        }
        polling = Task { [weak self] in
            while !Task.isCancelled {
                let sample = await Task.detached(priority: .utility) { PlayerScripts.poll() }.value
                self?.apply(sample)
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Seconds into the track now.
    func currentPosition() -> Double {
        var p = position + (playing ? Date().timeIntervalSince(sampledAt) : 0)
        if let d = track?.duration, d > 0 { p = min(p, d) }
        return max(p, 0)
    }

    // MARK: controls

    private var playerApp: String? {
        guard !fake, let id = track?.id else { return nil }
        return id.hasPrefix("spotify:") ? "Spotify" : "Music"
    }

    private func command(_ c: String) {
        guard let app = playerApp else { return }
        Task.detached(priority: .userInitiated) { PlayerScripts.tell(app, c) }
    }

    func playPause() {
        position = currentPosition()
        sampledAt = Date()
        playing.toggle()
        command("playpause")
    }

    func nextTrack() {
        if fake { position = 0; sampledAt = Date() }
        command("next track")
    }

    func previousTrack() {
        if fake || position > 3 { position = 0; sampledAt = Date() }
        command("previous track")
    }

    func seek(to seconds: Double) {
        position = max(seconds, 0)
        sampledAt = Date()
        command("set player position to \(Int(seconds))")
    }

    private func apply(_ sample: PlayerSample?) {
        guard let sample else {
            if track != nil { track = nil; playing = false; artwork = nil; trackVersion += 1; artworkVersion += 1 }
            return
        }
        let changed = sample.track.id != track?.id
        // A small difference is a poll's jitter; a bigger one is a seek.
        let expected = currentPosition()
        if changed || abs(sample.position - expected) > 0.4 || sample.playing != playing {
            position = sample.position
            sampledAt = Date()
        }
        playing = sample.playing
        if changed {
            track = sample.track
            artwork = nil
            trackVersion += 1
            artworkVersion += 1
            loadArtwork(for: sample)
        }
    }

    private func loadArtwork(for sample: PlayerSample) {
        let id = sample.track.id
        Task { [weak self] in
            var data: Data?
            if let url = sample.artworkURL, url.scheme == "https" {
                data = try? await URLSession.shared.data(from: url).0
            } else if id.hasPrefix("music:") {
                data = await Task.detached { PlayerScripts.musicArtwork() }.value
            }
            guard let self, let data, self.track?.id == id,
                  let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            self.artwork = image
            self.artworkVersion += 1
        }
    }

    // MARK: fake track

    private func startFake() {
        track = TrackInfo(id: "fake", title: "Neon Skyline", artist: "The Test Set", album: "Synthetic Dreams", duration: 200)
        playing = true
        position = 0
        sampledAt = Date()
        trackVersion += 1
        artwork = Self.fakeCover()
        artworkVersion += 1
    }

    static let fakeLyrics = """
    [00:00.00] Walking through the neon lights
    [00:04.00] Every window sings tonight
    [00:08.00] Static in the evening air
    [00:12.00] Sparks of colour everywhere
    [00:16.00]
    [00:20.00] Hold the skyline in your hands
    [00:24.00] Count the beats and understand
    [00:28.00] Nothing here will fade away
    [00:32.00] We keep dancing till the day
    [00:36.00] Neon skyline burning bright
    [00:40.00] Take me through the endless night
    """

    private static func fakeCover() -> CGImage? {
        let size = 512
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let colors = [CGColor(red: 1.0, green: 0.35, blue: 0.2, alpha: 1), CGColor(red: 0.45, green: 0.1, blue: 0.8, alpha: 1)]
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size, y: size), options: [])
        ctx.setFillColor(CGColor(red: 0.1, green: 0.9, blue: 0.9, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 150, y: 190, width: 210, height: 210))
        return ctx.makeImage()
    }
}
