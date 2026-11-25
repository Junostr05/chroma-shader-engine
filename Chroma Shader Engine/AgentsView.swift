import SwiftUI
import AppKit

/// The sheet that connects Claude, Codex and other MCP clients to the app.
struct AgentsView: View {
    let store: ShaderStore
    let mcp: MCPService
    @AppStorage(MCPService.enabledKey) private var enabled = false

    private var claudeCommand: String {
        // Over stdio through the shim: it reads the port and the key from the app's folder each time, so a changed port or a renewed
        // key never breaks it. (--scope user: every project and session gets it; the older entries are replaced.)
        "claude mcp remove chroma -s local 2>/dev/null; claude mcp remove chroma -s user 2>/dev/null; claude mcp add -s user chroma -- python3 \"\(MCPService.shimURL.path)\""
    }
    private var codexCommand: String { "codex mcp add chroma -- python3 \"\(MCPService.shimURL.path)\"" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(tr("Agents can read and change shaders and manifests directly. Every change is saved as a version and counted; going back takes one command.", "Agenten können Shader und Manifest direkt lesen und ändern. Jede Änderung wird als Version gesichert und gezählt; zurück geht es mit einem Befehl."))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle(tr("Turn on agent access", "Agenten-Zugang einschalten"), isOn: $enabled)
                .toggleStyle(.switch)
                .onChange(of: enabled) { _, on in on ? mcp.start() : mcp.stop() }

            if enabled && mcp.isRunning {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(tr("Running on 127.0.0.1:\(String(mcp.port)) (this Mac only)", "Läuft auf 127.0.0.1:\(String(mcp.port)) (nur dieser Mac)"), systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        if mcp.requestCount > 0 {
                            Text(tr("\(mcp.requestCount) requests · last \(mcp.lastClient.isEmpty ? "unknown" : mcp.lastClient)", "\(mcp.requestCount) Anfragen · zuletzt \(mcp.lastClient.isEmpty ? "unbekannt" : mcp.lastClient)"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        command("Claude Code", claudeCommand)
                        command(tr("Codex (and Claude Desktop over stdio)", "Codex (und Claude Desktop über stdio)"), codexCommand)
                        HStack {
                            Button(tr("Renew Key", "Schlüssel erneuern")) { mcp.renewToken() }
                            Text(tr("Nothing to set up again: the commands above read the key from the app.", "Nichts neu einzurichten: die Befehle oben lesen den Schlüssel aus der App."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if enabled {
                Label(tr("The server could not start (port in use?).", "Der Server konnte nicht starten (Port belegt?)."), systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
            Text(tr("Access is protected by a secret key and can only be reached from this Mac.", "Der Zugang ist durch einen geheimen Schlüssel geschützt und nur von diesem Mac aus erreichbar."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func command(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.bold())
            HStack(alignment: .top) {
                Text(text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .lineLimit(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                .help(tr("Copy", "Kopieren"))
            }
            .padding(8)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
