import SwiftUI

/// The first-run setup, and the place to fix audio access later.
struct SetupView: View {
    let store: ShaderStore
    let permission: AudioPermission
    let onDone: () -> Void

    /// The first screen asks for the language, before anything else (and before the system asks for audio access).
    @State private var languageChosen = Lang.shared.isChosen

    var body: some View {
        if languageChosen { permissionStep } else { languageStep }
    }

    private var languageStep: some View {
        VStack(spacing: 20) {
            Image(systemName: "globe")
                .font(.system(size: 48))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.tint)
            Text("Language · Sprache").font(.title2.bold())
            Text("Which language should the app use? You can change it later in the settings.\nWelche Sprache soll die App verwenden? Du kannst sie später in den Einstellungen ändern.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Button("English") { Lang.shared.choose("en"); languageChosen = true }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Deutsch") { Lang.shared.choose("de"); languageChosen = true }
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 480)
    }

    private var permissionStep: some View {
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 52))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tint)
                Text(tr("Welcome to Chroma", "Willkommen bei Chroma")).font(.title2.bold())
                Text(tr("Shaders react to the sound your Mac is playing.", "Shader reagieren auf den Ton, den dein Mac gerade abspielt."))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: icon).foregroundStyle(color)
                        Text(tr("System audio recording", "Systemaudio-Aufnahme")).font(.headline)
                        Spacer()
                        Text(statusText).font(.callout).foregroundStyle(color)
                    }
                    Text(tr("Chroma listens to what your Mac plays (Spotify, Apple Music, browser …) and analyses it locally only. It records nothing and stores nothing.", "Chroma hört auf die Wiedergabe deines Macs (Spotify, Apple Music, Browser …) und wertet sie nur lokal aus. Es nimmt nichts auf und speichert nichts."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    switch permission.state {
                    case .granted:
                        LevelBar(level: store.audioLevel, active: store.audioStatus == .listening)
                        Text(meterHint).font(.caption).foregroundStyle(.secondary)
                    case .unknown:
                        Button(tr("Allow Access", "Zugriff erlauben")) { permission.request() }
                            .buttonStyle(.borderedProminent)
                    case .denied:
                        Button(tr("Open System Settings", "Systemeinstellungen öffnen")) { permission.openSystemSettings() }
                            .buttonStyle(.borderedProminent)
                        Text(tr("Turn on “Chroma Shader Engine” under System Audio Recording there, then come back here.", "Aktiviere dort „Chroma Shader Engine“ unter Systemaudio-Aufnahme und komm danach hierher zurück."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            HStack {
                Button(tr("Later", "Später"), action: onDone).keyboardShortcut(.cancelAction)
                Spacer()
                Button(tr("Done", "Fertig"), action: onDone)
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
        case .granted: tr("allowed", "erlaubt")
        case .denied: tr("denied", "abgelehnt")
        case .unknown: tr("not asked yet", "noch nicht gefragt")
        }
    }

    private var meterHint: String {
        switch store.audioStatus {
        case .failed(let message): tr("Error: \(message)", "Fehler: \(message)")
        case .silent: tr("No signal. Play something and check the volume and output device.", "Kein Signal. Spiel etwas ab und prüfe Lautstärke und Ausgabegerät.")
        default: tr("Play something: the bar should move.", "Spiel etwas ab: der Balken sollte ausschlagen.")
        }
    }
}
