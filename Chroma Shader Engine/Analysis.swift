import Foundation
import FoundationModels

/// What the GPU is doing for the shader on screen, a few times a second.
struct PerfStats: Equatable {
    var liveMs = 0.0                    // average GPU time of a frame as it runs (a slowed-down GPU makes this high)
    var fullClockMs: Double?            // what a frame costs with the GPU at full clock speed, once measured
    var slowestMs = 0.0                 // the slowest of the last frames
    var fps = 0.0
    var targetFPS = 60
    var history: [Float] = []           // GPU time of the last frames, in ms
    /// The line the governor draws: 40 % of a frame at the frame rate it runs at.
    var budgetMs: Double { 0.4 * 1000 / Double(max(targetFPS, 1)) }
    var hardLimitMs: Double { 40 }
}

/// What drawing each part of the screen costs: the preview timed tile by tile.
struct CostMap: Equatable {
    var cols: Int
    var rows: Int
    var pixelsWide: Int
    var pixelsHigh: Int
    /// Milliseconds one tile takes to draw, left to right, top to bottom.
    var ms: [Float]

    func tilePixels(_ i: Int) -> Int {
        let c = i % cols, r = i / cols
        let w = (c + 1) * pixelsWide / cols - c * pixelsWide / cols
        let h = (r + 1) * pixelsHigh / rows - r * pixelsHigh / rows
        return max(w * h, 1)
    }

    /// Cost per megapixel of each tile, so edge tiles that are smaller are not unfairly cheap.
    var perMegapixel: [Float] { ms.indices.map { ms[$0] / Float(tilePixels($0)) * 1_000_000 } }

    var hottestIndex: Int? { perMegapixel.indices.max { perMegapixel[$0] < perMegapixel[$1] } }
    var median: Float {
        let s = perMegapixel.sorted()
        return s.isEmpty ? 0 : s[s.count / 2]
    }

    /// "oben links", "unten Mitte" ...
    func regionName(_ i: Int) -> String {
        let c = i % cols, r = i / cols
        let h = c * 3 / cols, v = r * 3 / rows
        let horizontal = [tr("left", "links"), tr("center", "Mitte"), tr("right", "rechts")][h]
        let vertical = [tr("top", "oben"), tr("center", "Mitte"), tr("bottom", "unten")][v]
        if h == 1 && v == 1 { return tr("center", "Mitte") }
        return v == 1 ? horizontal : (h == 1 ? vertical : "\(vertical) \(horizontal)")
    }
}

/// Facts read from a shader's source: where its cost can come from, without running it.
struct ShaderFacts: Equatable {
    var lines = 0
    var biggestFunctions: [(name: String, lines: Int)] = []
    var loopBounds: [Int] = []            // the upper bound of each literal `for` loop
    var textureSites = 0                  // calls that read a texture, or one of the audio/lyrics textures
    var mathSites = 0                     // sin, cos, exp, pow, ... call sites
    var noiseSites = 0                    // noise and fbm call sites
    var usesPrevious = false
    var usesState = false

    static func == (a: ShaderFacts, b: ShaderFacts) -> Bool {
        a.lines == b.lines && a.loopBounds == b.loopBounds && a.textureSites == b.textureSites
            && a.mathSites == b.mathSites && a.noiseSites == b.noiseSites
    }

    static func read(_ source: String, uses: [String]) -> ShaderFacts {
        // Without comments, so words in them do not count.
        let code = source.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
            return String(line)
        }
        var f = ShaderFacts()
        f.lines = code.count
        f.usesPrevious = uses.contains("previous")
        f.usesState = uses.contains("state")
        let joined = code.joined(separator: "\n")

        func count(_ pattern: String) -> Int {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return 0 }
            return re.numberOfMatches(in: joined, range: NSRange(joined.startIndex..., in: joined))
        }
        f.textureSites = count(#"\b(textureSampleLevel|textureLoad|chromaCover|chromaPrevious|chromaClip|chromaArtwork|chromaSpectrum|chromaWave|chromaText|chromaLyric|chromaLabel|chromaState)\s*\("#)
        f.mathSites = count(#"\b(sin|cos|tan|atan2|atan|exp|exp2|log|log2|pow|sqrt|inverseSqrt)\s*\("#)
        f.noiseSites = count(#"\b(chromaFbm|chromaPerlin|chromaSimplex|chromaNoise3|chromaVoronoi|chromaNoise|vnoise\w*|noise\w*)\s*\("#)

        if let re = try? NSRegularExpression(pattern: #"for\s*\(\s*var\s+\w+\s*(?::\s*\w+)?\s*=\s*\d+\s*;\s*\w+\s*(<|<=)\s*(\d+)"#) {
            for m in re.matches(in: joined, range: NSRange(joined.startIndex..., in: joined)) {
                if let r = Range(m.range(at: 2), in: joined), let n = Int(joined[r]) { f.loopBounds.append(n) }
            }
        }

        // Functions by size: from "fn name" to the line before the next "fn" (or the end).
        var starts: [(name: String, line: Int)] = []
        if let re = try? NSRegularExpression(pattern: #"^\s*fn\s+(\w+)"#) {
            for (i, line) in code.enumerated() {
                if let m = re.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                   let r = Range(m.range(at: 1), in: line) { starts.append((String(line[r]), i)) }
            }
        }
        var sizes: [(String, Int)] = []
        for (i, s) in starts.enumerated() {
            let end = i + 1 < starts.count ? starts[i + 1].line : code.count
            sizes.append((s.name, end - s.line))
        }
        f.biggestFunctions = sizes.sorted { $0.1 > $1.1 }.prefix(3).map { (name: $0.0, lines: $0.1) }
        return f
    }
}

/// Findings worked out in plain code, so every number the summary mentions is one that was measured or counted.
enum PerformanceReport {
    static func findings(perf: PerfStats, facts: ShaderFacts, map: CostMap?, resolution: String) -> [String] {
        var out: [String] = []
        if let full = perf.fullClockMs {
            let budget = String(format: "%.1f", perf.budgetMs)
            let cost = String(format: "%.2f", full)
            if full <= perf.budgetMs {
                out.append(tr("A frame costs \(cost) ms at full GPU clock; the limit for \(perf.targetFPS) fps is \(budget) ms: the shader has room.", "Ein Frame kostet \(cost) ms bei voller GPU-Taktrate, die Grenze für \(perf.targetFPS) fps liegt bei \(budget) ms: der Shader hat Platz."))
            } else {
                out.append(tr("A frame costs \(cost) ms at full GPU clock, above the limit of \(budget) ms for \(perf.targetFPS) fps: the app lowers the frame rate or size.", "Ein Frame kostet \(cost) ms bei voller GPU-Taktrate, über der Grenze von \(budget) ms für \(perf.targetFPS) fps: die App senkt Bildrate oder Größe."))
            }
        }
        if perf.slowestMs > perf.budgetMs * 2 {
            out.append(String(format: tr("The slowest of the last frames took %.1f ms, well above the average (%.1f ms): there are occasional outliers.", "Der langsamste der letzten Frames brauchte %.1f ms, deutlich mehr als im Schnitt (%.1f ms): es gibt einzelne Ausreißer."), perf.slowestMs, perf.liveMs))
        }
        out.append(tr("Drawn at \(resolution).", "Gezeichnet wird mit \(resolution)."))
        if let worst = facts.loopBounds.max(), worst >= 32 {
            out.append(tr("The shader has a loop of up to \(worst) iterations per pixel\(facts.loopBounds.count > 1 ? " (\(facts.loopBounds.count) loops in all)" : "").", "Der Shader hat eine Schleife mit bis zu \(worst) Durchläufen pro Pixel\(facts.loopBounds.count > 1 ? " (insgesamt \(facts.loopBounds.count) Schleifen)" : "")."))
        }
        if facts.textureSites >= 12 {
            out.append(tr("The source has \(facts.textureSites) places that read a texture or audio data.", "Der Quelltext enthält \(facts.textureSites) Stellen, die eine Textur oder Audio-Daten lesen."))
        }
        if facts.noiseSites >= 3 {
            out.append(tr("There are \(facts.noiseSites) places with noise functions, each needing several hash and interpolation steps.", "Es gibt \(facts.noiseSites) Stellen mit Rauschfunktionen, die jeweils mehrere Hash- und Interpolationsschritte brauchen."))
        }
        if facts.mathSites >= 25 {
            out.append(tr("The source has \(facts.mathSites) calls to sin, cos, exp, pow and the like.", "Der Quelltext enthält \(facts.mathSites) Aufrufe von sin, cos, exp, pow und ähnlichem."))
        }
        if facts.usesPrevious {
            out.append(tr("The shader reads the previous frame and so needs an extra copy per frame.", "Der Shader liest das vorige Bild und braucht dafür zusätzlich eine Kopie pro Frame."))
        }
        if let f = facts.biggestFunctions.first, f.lines >= 60 {
            out.append(tr("The biggest function is \(f.name) with \(f.lines) lines.", "Die größte Funktion ist \(f.name) mit \(f.lines) Zeilen."))
        }
        if let map, let i = map.hottestIndex, map.median > 0 {
            let ratio = map.perMegapixel[i] / map.median
            if ratio >= 1.5 {
                out.append(String(format: tr("The cost is uneven: the most expensive region (%@) costs %.1f× a median one.", "Die Kosten sind ungleich verteilt: die teuerste Bildregion (%@) kostet das %.1f-Fache einer mittleren."), map.regionName(i), ratio))
            } else {
                out.append(tr("The cost is spread evenly across the picture.", "Die Kosten sind gleichmäßig über das Bild verteilt."))
            }
        }
        out += recommendations(perf: perf, facts: facts, map: map)
        return out
    }

    /// What to do about it, decided by rules, so the summary only has to put it in words.
    private static func recommendations(perf: PerfStats, facts: ShaderFacts, map: CostMap?) -> [String] {
        var out: [String] = []
        let over = (perf.fullClockMs ?? 0) > perf.budgetMs
        if let worst = facts.loopBounds.max(), worst >= 32, over || worst >= 200 {
            out.append(tr("Recommendation: reduce the iterations of the big loop, or run it for only some of the pixels.", "Empfehlung: die Durchläufe der großen Schleife verringern, oder sie nur für einen Teil der Pixel ausführen."))
        }
        if facts.textureSites >= 12 && over {
            out.append(tr("Recommendation: combine texture reads and read results that do not change per pixel only once.", "Empfehlung: Texturzugriffe zusammenfassen und Ergebnisse, die sich nicht pro Pixel ändern, nur einmal lesen."))
        }
        if facts.noiseSites >= 3 && over {
            out.append(tr("Recommendation: use fewer noise octaves or compute the noise with larger cells.", "Empfehlung: weniger Rauschstufen (Oktaven) verwenden oder das Rauschen mit größeren Zellen berechnen."))
        }
        if let map, let i = map.hottestIndex, map.median > 0, map.perMegapixel[i] / map.median >= 1.5 {
            out.append(tr("Recommendation: check the code that determines the \(map.regionName(i)) region; most of the work happens there.", "Empfehlung: den Code prüfen, der die Region \(map.regionName(i)) bestimmt, dort wird am meisten gerechnet."))
        }
        if over {
            out.append(tr("Recommendation: choose a smaller scale value in the manifest; it lowers the cost almost in proportion.", "Empfehlung: im Manifest einen kleineren scale-Wert wählen, das senkt die Kosten fast im gleichen Maß."))
        }
        if out.isEmpty {
            out.append(tr("Recommendation: no action needed, the shader has plenty of headroom.", "Empfehlung: keine Maßnahme nötig, der Shader hat genug Spielraum."))
        }
        return out
    }
}

/// A short summary of the findings, written by the language model that is built into macOS. It runs on this Mac:
/// nothing about the shader leaves it.
enum PerformanceSummary {
    enum Outcome {
        case summary(String)
        case unavailable(String)
        case failed(String)
    }

    static func availabilityNote() -> String? {
        guard #available(macOS 26.0, *) else { return tr("The built-in language model needs macOS 26 or newer.", "Das eingebaute Sprachmodell braucht macOS 26 oder neuer.") }
        return modelNote()
    }

    @available(macOS 26.0, *)
    private static func modelNote() -> String? {
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return tr("This Mac does not support the built-in language model.", "Dieser Mac unterstützt das eingebaute Sprachmodell nicht.")
            case .appleIntelligenceNotEnabled: return tr("Apple Intelligence is turned off (System Settings).", "Apple Intelligence ist ausgeschaltet (Systemeinstellungen).")
            case .modelNotReady: return tr("The language model is still loading. Please try again later.", "Das Sprachmodell wird noch geladen. Bitte später noch einmal versuchen.")
            @unknown default: return tr("The built-in language model is not available.", "Das eingebaute Sprachmodell ist nicht verfügbar.")
            }
        }
    }

    static func write(name: String, findings: [String]) async -> Outcome {
        if let note = availabilityNote() { return .unavailable(note) }
        guard #available(macOS 26.0, *) else { return .unavailable(tr("The built-in language model needs macOS 26 or newer.", "Das eingebaute Sprachmodell braucht macOS 26 oder neuer.")) }
        return await writeWithModel(name: name, findings: findings)
    }

    @available(macOS 26.0, *)
    private static func writeWithModel(name: String, findings: [String]) async -> Outcome {
        let session = LanguageModelSession(
            model: .default,
            instructions: Lang.shared.isGerman ? """
            Du bist ein Berater für die Leistung von GPU-Shadern. Du bekommst Befunde, die bereits gemessen oder gezählt \
            wurden. Fasse sie auf Deutsch in höchstens vier kurzen Sätzen zusammen: wo der Shader Zeit braucht, ob er im \
            Budget liegt und eine konkrete Verbesserung. Verwende nur Zahlen und Aussagen aus den Befunden. Erfinde nichts \
            und rechne nichts um.
            """ : """
            You are an advisor on the performance of GPU shaders. You are given findings that were already measured or \
            counted. Summarise them in English in at most four short sentences: where the shader spends its time, whether \
            it is within budget, and one concrete improvement. Use only numbers and statements from the findings. Do not \
            invent anything and do not convert anything.
            """)
        let prompt = (Lang.shared.isGerman ? "Shader: \(name)\nBefunde:\n" : "Shader: \(name)\nFindings:\n") + findings.map { "- \($0)" }.joined(separator: "\n")
        do {
            let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.2))
            return .summary(response.content.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            return .failed("\(error.localizedDescription)")
        }
    }
}
