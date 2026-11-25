import SwiftUI
import AppKit

/// Where the sound comes from (what the Mac plays, a fixed test signal, an audio file) and the live values the shader
/// gets, which can be set by hand.
struct SoundSection: View {
    let store: ShaderStore
    let permission: AudioPermission
    let onAudioSetup: () -> Void

    var body: some View {
        @Bindable var store = store
        Section(tr("Sound", "Ton")) {
            GlassTabBar(tabs: [AudioAnalyzer.Source.system, .file],
                        title: { $0 == .system ? tr("System", "System") : tr("File", "Datei") },
                        selection: $store.audioSource)
            if store.audioSource == .file {
                HStack {
                    Button(store.audioFileName.isEmpty ? tr("Choose File …", "Datei wählen …") : store.audioFileName) { store.chooseAudioFile() }
                        .lineLimit(1)
                    Spacer()
                    if !store.audioFileName.isEmpty {
                        Button { store.toggleAudioFile() } label: {
                            Image(systemName: store.audioFilePlaying ? "pause.fill" : "play.fill")
                        }
                        .help(store.audioFilePlaying ? tr("Pause", "Pause") : tr("Play", "Abspielen"))
                    }
                }
            }
            if store.audioSource == .system {
                LabeledContent(tr("Audio", "Audio")) { AudioStatusLabel(status: store.audioStatus, permission: permission) }
                LevelBar(level: store.audioLevel, active: store.audioStatus == .listening && permission.state == .granted)
                Button(tr("Audio Access …", "Audiozugriff …"), action: onAudioSetup)
            }
        }
        Section {
            LiveValues(store: store)
        } header: {
            HStack {
                Text(tr("Live values", "Live-Werte"))
                Spacer()
                Button(tr("Release All", "Alle freigeben")) { store.releaseOverrides() }
                    .controlSize(.small)
                    .disabled(store.audioOverrides.isEmpty)
                    .help(tr("Give up every value set by hand", "Alle von Hand gesetzten Werte aufgeben"))
            }
        }
    }
}

/// What the shader receives right now, ten times a second, with a switch per value to set it by hand.
private struct LiveValues: View {
    let store: ShaderStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let heard = store.renderer?.lastHeard ?? AudioFeatures()
            VStack(spacing: 8) {
                ForEach(AudioAnalyzer.Field.allCases) { field in row(field, heard) }
            }
        }
        Text(tr("Switch a value on to set it yourself: the shader then gets it instead of the sound, so it can be tested without music.",
                "Einen Wert einschalten, um ihn selbst zu setzen: der Shader bekommt ihn dann statt des Tons, so lässt er sich ohne Musik testen."))
            .font(.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func range(_ f: AudioAnalyzer.Field) -> ClosedRange<Float> { f == .bpm ? 0...200 : 0...1 }

    private func value(_ f: AudioAnalyzer.Field, _ h: AudioFeatures) -> Float {
        switch f {
        case .level: h.level
        case .bass: h.bass
        case .mid: h.mid
        case .treble: h.treble
        case .energy: h.energy
        case .brightness: h.brightness
        case .beat: h.beat
        case .bpm: h.bpm
        }
    }

    private func title(_ f: AudioAnalyzer.Field) -> String {
        switch f {
        case .level: tr("Level", "Pegel")
        case .bass: tr("Bass", "Bass")
        case .mid: tr("Mid", "Mitten")
        case .treble: tr("Treble", "Höhen")
        case .energy: tr("Energy", "Energie")
        case .brightness: tr("Brightness", "Helligkeit")
        case .beat: tr("Beat", "Beat")
        case .bpm: tr("Tempo (bpm)", "Tempo (bpm)")
        }
    }

    @ViewBuilder
    private func row(_ f: AudioAnalyzer.Field, _ heard: AudioFeatures) -> some View {
        let overridden = store.audioOverrides[f] != nil
        let v = store.audioOverrides[f] ?? value(f, heard)
        HStack(spacing: 8) {
            Toggle("", isOn: Binding(
                get: { overridden },
                set: { on in
                    if on { store.audioOverrides[f] = value(f, heard) } else { store.audioOverrides[f] = nil }
                }))
                .labelsHidden()
                .toggleStyle(.checkbox)
            Text(title(f)).font(.callout).frame(width: 92, alignment: .leading)
            if overridden {
                Slider(value: Binding(get: { store.audioOverrides[f] ?? 0 }, set: { store.audioOverrides[f] = $0 }), in: range(f))
            } else {
                ProgressView(value: Double(min(max((v - range(f).lowerBound) / (range(f).upperBound - range(f).lowerBound), 0), 1)))
                    .tint(.secondary)
            }
            Text(f == .bpm ? String(format: "%.0f", v) : String(format: "%.2f", v))
                .font(.caption.monospacedDigit()).foregroundStyle(overridden ? Color.orange : Color.secondary)
                .frame(width: 34, alignment: .trailing)
        }
    }
}
