import SwiftUI

/// The first-run setup and the place to fix audio access later.
struct SetupView: View {
    let store: ShaderStore
    let permission: AudioPermission
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 6) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.tint)
                Text("Chroma Shader Engine")
                    .font(.title2.bold())
                Text("Shader reagieren auf den Ton, den dein Mac gerade abspielt.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .foregroundStyle(color)
                        .font(.title3)
                    Text("Systemaudio-Aufnahme")
                        .font(.headline)
                    Spacer()
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(color)
                }
                Text(explanation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                switch permission.state {
                case .granted:
                    LevelMeter(level: store.audioLevel, listening: store.audioStatus == .listening)
                    Text(meterHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .unknown:
                    Button("Zugriff erlauben") { permission.request() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                case .denied:
                    Button("Systemeinstellungen öffnen") { permission.openSystemSettings() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                    Text("Aktiviere dort „Chroma Shader Engine“ unter Systemaudio-Aufnahme. Danach hier zurückkehren.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: 420, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))

            HStack {
                Button("Später") { onDone() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                Button("Fertig") { onDone() }
                    .buttonStyle(.borderedProminent)
                    .disabled(permission.state != .granted)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
    }

    private var icon: String {
        switch permission.state {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.octagon.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    private var color: Color {
        switch permission.state {
        case .granted: .green
        case .denied: .red
        case .unknown: .orange
        }
    }

    private var statusText: String {
        switch permission.state {
        case .granted: "erlaubt"
        case .denied: "abgelehnt"
        case .unknown: "noch nicht gefragt"
        }
    }

    private var explanation: String {
        "Chroma hört auf die Wiedergabe deines Macs (Spotify, Apple Music, Browser …) und wertet sie nur lokal aus. Es nimmt nichts auf und speichert nichts."
    }

    private var meterHint: String {
        switch store.audioStatus {
        case .failed(let message): "Fehler: \(message)"
        case .silent: "Kein Signal. Spiel etwas ab und prüfe Lautstärke und Ausgabegerät."
        default: "Spiel etwas ab: der Balken sollte ausschlagen."
        }
    }
}

private struct LevelMeter: View {
    let level: Float
    let listening: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(listening ? Color.green : Color.gray)
                    .frame(width: max(6, geo.size.width * CGFloat(level)))
                    .animation(.linear(duration: 0.08), value: level)
            }
        }
        .frame(height: 8)
    }
}

/// A small badge on the shader that shows whether audio is arriving; a click opens the setup.
struct AudioStatusChip: View {
    let status: AudioAnalyzer.Status
    let permission: AudioPermission
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(text).font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Audio-Einstellungen")
    }

    private var color: Color {
        if permission.state != .granted { return .red }
        switch status {
        case .listening: return .green
        case .silent, .starting: return .orange
        case .failed: return .red
        }
    }

    private var text: String {
        if permission.state != .granted { return "Kein Audiozugriff" }
        switch status {
        case .listening: return "Hört zu"
        case .silent: return "Kein Signal"
        case .starting: return "Startet …"
        case .failed: return "Audiofehler"
        }
    }
}
