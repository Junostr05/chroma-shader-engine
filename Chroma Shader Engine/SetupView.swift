import SwiftUI

/// The first-run setup, and the place to fix audio access later.
struct SetupView: View {
    let store: ShaderStore
    let permission: AudioPermission
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 52))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                Text("Willkommen bei Chroma").font(.title2.bold())
                Text("Shader reagieren auf den Ton, den dein Mac gerade abspielt.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: icon).foregroundStyle(color)
                        Text("Systemaudio-Aufnahme").font(.headline)
                        Spacer()
                        Text(statusText).font(.callout).foregroundStyle(color)
                    }
                    Text("Chroma hört auf die Wiedergabe deines Macs (Spotify, Apple Music, Browser …) und wertet sie nur lokal aus. Es nimmt nichts auf und speichert nichts.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    switch permission.state {
                    case .granted:
                        LevelBar(level: store.audioLevel, active: store.audioStatus == .listening)
                        Text(meterHint).font(.caption).foregroundStyle(.secondary)
                    case .unknown:
                        Button("Zugriff erlauben") { permission.request() }
                            .buttonStyle(.borderedProminent)
                    case .denied:
                        Button("Systemeinstellungen öffnen") { permission.openSystemSettings() }
                            .buttonStyle(.borderedProminent)
                        Text("Aktiviere dort „Chroma Shader Engine“ unter Systemaudio-Aufnahme und komm danach hierher zurück.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            HStack {
                Button("Später", action: onDone).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Fertig", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .disabled(permission.state != .granted)
            }
        }
        .padding(24)
        .frame(width: 480)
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

    private var meterHint: String {
        switch store.audioStatus {
        case .failed(let message): "Fehler: \(message)"
        case .silent: "Kein Signal. Spiel etwas ab und prüfe Lautstärke und Ausgabegerät."
        default: "Spiel etwas ab: der Balken sollte ausschlagen."
        }
    }
}
