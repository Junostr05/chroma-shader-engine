import Foundation

nonisolated struct LyricLine: Equatable {
    var start: Double
    var text: String
}

nonisolated enum LRC {
    /// "[mm:ss.xx] words" lines (a line may carry several times), sorted by time.
    static func parse(_ text: String) -> [LyricLine] {
        var out: [LyricLine] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                let parts = tag.split(separator: ":")
                if parts.count == 2, let m = Double(parts[0]), let s = Double(parts[1]) { times.append(m * 60 + s) }
                else if !times.isEmpty { break }
                else { times = []; break }
                rest = rest[rest.index(after: close)...]
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for t in times { out.append(LyricLine(start: t, text: words)) }
        }
        return out.sorted { $0.start < $1.start }
    }
}

/// Timed lyrics for the playing track from LRCLIB (lrclib.net), a free lyrics database.
/// The track's title, artist, album and length are what is sent to look it up.
@MainActor
final class LyricsService {
    private(set) var lines: [LyricLine] = []
    /// Bumped whenever `lines` changed.
    private(set) var version = 0
    private var task: Task<Void, Never>?
    private var cache: [String: [LyricLine]] = [:]

    func load(for track: TrackInfo?, fake: String? = nil) {
        task?.cancel()
        lines = []
        version += 1
        guard let track else { return }
        if let fake {
            lines = LRC.parse(fake)
            version += 1
            return
        }
        if let cached = cache[track.id] {
            lines = cached
            version += 1
            return
        }
        task = Task { [weak self] in
            let found = await Self.fetch(track)
            guard let self, !Task.isCancelled else { return }
            self.cache[track.id] = found
            self.lines = found
            self.version += 1
        }
    }

    private nonisolated static func fetch(_ track: TrackInfo) async -> [LyricLine] {
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "album_name", value: track.album),
        ]
        if track.duration > 0 { c.queryItems?.append(URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))) }
        guard let url = c.url else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("ChromaShaderEngine/1.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let synced = json["syncedLyrics"] as? String else { return [] }
        return LRC.parse(synced)
    }
}
