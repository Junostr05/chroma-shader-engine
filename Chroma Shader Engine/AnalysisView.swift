import SwiftUI

/// The analysis in the inspector: GPU numbers, the cost map and a written summary.
struct AnalysisSection: View {
    let store: ShaderStore

    var body: some View {
        Section(tr("Analysis", "Analyse")) {
            HealthRows(store: store)
            StatTiles(perf: store.perf)
            Sparkline(perf: store.perf)
            Text(tr("Measured on this Mac's GPU. The line at \(String(format: "%.1f", store.perf.budgetMs)) ms is 40 % of a frame at \(store.perf.targetFPS) fps: above it the app lowers the shader's frame rate, above 40 ms it draws it smaller. A phone's GPU is often several times slower.", "Gemessen auf der GPU dieses Macs. Die Linie bei \(String(format: "%.1f", store.perf.budgetMs)) ms sind 40 % eines Frames bei \(store.perf.targetFPS) fps: darüber senkt die App die Bildrate des Shaders, ab 40 ms zeichnet sie ihn kleiner. Die GPU eines Telefons ist oft mehrmals langsamer."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            CostMapControls(store: store)
            SummaryControls(store: store)
        }
    }
}

private struct StatTiles: View {
    let perf: PerfStats

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
            GridRow {
                tile(ms(perf.liveMs), tr("GPU time", "GPU-Zeit"))
                tile(perf.fullClockMs.map(ms) ?? "–", tr("GPU / frame", "GPU / Frame"))
            }
            GridRow {
                tile(ms(perf.slowestMs), tr("Slowest", "Langsamster"))
                tile(String(format: "%.0f", perf.fps), "fps")
            }
        }
        .help(tr("GPU time: measured while running. GPU / frame: measured at full clock speed, the number the app decides by.", "GPU-Zeit: im Lauf gemessen. GPU / Frame: bei voller Taktrate gemessen, die Zahl, nach der die App entscheidet."))
    }

    private func ms(_ v: Double) -> String { String(format: "%.2f ms", v) }

    private func tile(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.title3.monospacedDigit().weight(.semibold))
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The last frames' GPU times with the governor's line.
private struct Sparkline: View {
    let perf: PerfStats

    var body: some View {
        Canvas { ctx, size in
            let top = max(Float(perf.budgetMs) * 1.6, perf.history.max() ?? 0, 1)
            func y(_ v: Float) -> CGFloat { size.height - CGFloat(min(v / top, 1)) * size.height }
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y(Float(perf.budgetMs))))
            line.addLine(to: CGPoint(x: size.width, y: y(Float(perf.budgetMs))))
            ctx.stroke(line, with: .color(.orange.opacity(0.8)), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            guard perf.history.count > 1 else { return }
            var path = Path()
            for (i, v) in perf.history.enumerated() {
                let p = CGPoint(x: size.width * CGFloat(i) / CGFloat(perf.history.count - 1), y: y(v))
                i == 0 ? path.move(to: p) : path.addLine(to: p)
            }
            ctx.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
        }
        .frame(height: 46)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityLabel(tr("GPU time history", "Verlauf der GPU-Zeit"))
    }
}

private struct CostMapControls: View {
    let store: ShaderStore

    var body: some View {
        if store.kind == .bar {
            Text(tr("The cost map is only for player shaders so far. The GPU times above are a tab bar shader's layers together.",
                    "Die Kostenkarte gibt es bisher nur für Player-Shader. Die GPU-Zeiten oben sind die der Ebenen eines Tab-Leisten-Shaders zusammen."))
                .font(.caption).foregroundStyle(.secondary)
        } else { map }
    }

    private var map: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                if let progress = store.costMapProgress {
                    ProgressView(value: progress) { Text(tr("Measuring the cost map …", "Kostenkarte wird gemessen …")).font(.caption) }
                } else {
                    Button { store.measureCostMap() } label: { Label(tr("Measure cost map", "Kostenkarte messen"), systemImage: "square.grid.3x3.square") }
                        .disabled(store.health.isStopped)
                }
            }
            if let map = store.costMap {
                @Bindable var store = store
                Toggle(tr("Show on the preview", "Auf der Vorschau zeigen"), isOn: $store.showCostMap)
                if let i = map.hottestIndex, map.median > 0 {
                    Text(String(format: tr("Most expensive region: %@, %.1f× a median one (%.2f ms per megapixel).", "Teuerste Region: %@, %.1f-fach einer mittleren (%.2f ms pro Megapixel)."),
                                map.regionName(i), map.perMegapixel[i] / map.median, map.perMegapixel[i]))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(tr("Tints the preview by what each part of the picture costs, to find a shader's slow spot.", "Färbt die Vorschau danach, was jeder Teil des Bildes kostet, um die langsame Stelle eines Shaders zu finden."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct SummaryControls: View {
    let store: ShaderStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { store.summarize() } label: { Label(tr("Write summary", "Zusammenfassung erstellen"), systemImage: "sparkles") }
                .disabled(store.summaryState.isWorking)
            switch store.summaryState {
            case .idle:
                EmptyView()
            case .working:
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(tr("The language model is writing …", "Das Sprachmodell schreibt …")).font(.caption) }
            case .summary(let text):
                VStack(alignment: .leading, spacing: 6) {
                    Label(tr("Summary", "Zusammenfassung"), systemImage: "sparkles").font(.caption.bold())
                    Text(text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Text(tr("Written by this Mac's built-in language model; nothing leaves the Mac. It can make mistakes: the findings below are measured.", "Vom eingebauten Sprachmodell dieses Macs geschrieben, nichts verlässt den Mac. Kann Fehler enthalten: die Befunde darunter sind gemessen."))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                findingsList
            case .unavailable(let note):
                Text(note).font(.caption).foregroundStyle(.secondary)
                findingsList
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                findingsList
            }
        }
    }

    @ViewBuilder
    private var findingsList: some View {
        DisclosureGroup(tr("Findings", "Befunde")) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(store.findings, id: \.self) { Text("• \($0)").font(.caption).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.top, 4)
        }
        .font(.caption)
    }
}

/// The preview shaded by what each tile costs: cool is cheap, red is expensive.
struct CostMapOverlay: View {
    let map: CostMap

    var body: some View {
        Canvas { ctx, size in
            let values = map.perMegapixel
            guard let maxV = values.max(), let minV = values.min() else { return }
            for i in values.indices {
                let c = i % map.cols, r = i / map.cols
                let rect = CGRect(x: size.width * CGFloat(c) / CGFloat(map.cols), y: size.height * CGFloat(r) / CGFloat(map.rows),
                                  width: size.width / CGFloat(map.cols) + 0.5, height: size.height / CGFloat(map.rows) + 0.5)
                let t = maxV > minV ? Double((values[i] - minV) / (maxV - minV)) : 0
                ctx.fill(Path(rect), with: .color(Color(hue: 0.62 - 0.62 * t, saturation: 0.85, brightness: 1).opacity(0.18 + 0.5 * t)))
            }
            if let hot = map.hottestIndex {
                let c = hot % map.cols, r = hot / map.cols
                let rect = CGRect(x: size.width * CGFloat(c) / CGFloat(map.cols), y: size.height * CGFloat(r) / CGFloat(map.rows),
                                  width: size.width / CGFloat(map.cols), height: size.height / CGFloat(map.rows))
                ctx.stroke(Path(rect), with: .color(.white), lineWidth: 1.5)
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Text(tr("cheap", "billig")).font(.caption2)
                LinearGradient(colors: (0...8).map { Color(hue: 0.62 - 0.62 * Double($0) / 8, saturation: 0.85, brightness: 1) },
                               startPoint: .leading, endPoint: .trailing)
                    .frame(width: 60, height: 6).clipShape(Capsule())
                Text(tr("expensive", "teuer")).font(.caption2)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .padding(10)
        }
        .allowsHitTesting(false)
    }
}
