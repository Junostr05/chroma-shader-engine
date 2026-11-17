import SwiftUI

/// The tools next to the phone: which shader, the audio status, the device and its tilt, the shader's params.
struct SidePanel: View {
    let store: ShaderStore
    let permission: AudioPermission
    @Binding var showEditor: Bool
    let onAudioSetup: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Menu {
                    ForEach(store.library.items) { item in
                        Button {
                            store.select(item)
                        } label: {
                            if item == store.selected { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                        }
                    }
                    Divider()
                    Button("Neuer Shader") { store.newShader() }
                    Button("Ordner im Finder zeigen") { NSWorkspace.shared.open(store.library.root) }
                } label: {
                    Label(store.selected?.name ?? "Shader", systemImage: "wand.and.stars")
                }
                .menuStyle(.borderlessButton)

                Toggle("Editor", isOn: $showEditor).font(.caption)

                HealthBox(store: store)

                AudioStatusChip(status: store.audioStatus, permission: permission, action: onAudioSetup)

                Divider()
                DevicePanel(player: store.player)
                Divider()
                ParamsView(store: store)
            }
            .padding(14)
        }
        .frame(width: 260)
        .background(.regularMaterial)
    }
}

struct DevicePanel: View {
    let player: PlayerModel

    var body: some View {
        @Bindable var player = player
        VStack(alignment: .leading, spacing: 10) {
            Text("Gerät").font(.caption.bold())
            Picker("Gerät", selection: $player.profile) {
                ForEach(DeviceProfile.all) { Text($0.name).tag($0) }
            }
            .labelsHidden()
            Toggle("Querformat", isOn: $player.landscape).font(.caption)
            Text("Neigung").font(.caption.bold())
            TiltPad(tilt: $player.tilt)
            Text("Maus = ein Finger, mit ⌥ ein zweiter gespiegelter.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Drag the dot to tilt the simulated phone: right = the right side goes down, up = the top goes down (away).
struct TiltPad: View {
    @Binding var tilt: CGPoint

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(.quaternary)
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(.secondary.opacity(0.4))
                Circle().fill(.tint).frame(width: 14, height: 14)
                    .position(x: (tilt.x + 1) / 2 * w, y: (1 - tilt.y) / 2 * h)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                tilt = CGPoint(x: min(max(g.location.x / w * 2 - 1, -1), 1), y: min(max(1 - g.location.y / h * 2, -1), 1))
            })
            .onTapGesture(count: 2) { tilt = .zero }
        }
        .frame(height: 110)
    }
}

/// The GPU time and how the shader is drawn; in words when the app cut something or set it aside.
struct HealthBox: View {
    let store: ShaderStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch store.health {
            case .ok:
                Text(String(format: "GPU %.1f ms", store.gpuMilliseconds)).font(.caption.monospacedDigit())
                Text(store.renderInfo).font(.caption2).foregroundStyle(.secondary)
            case .slowed(let message):
                Label(message, systemImage: "gauge.with.dots.needle.33percent").font(.caption).foregroundStyle(.orange)
                Text(String(format: "GPU %.1f ms · %@", store.gpuMilliseconds, store.renderInfo)).font(.caption2).foregroundStyle(.secondary)
            case .stopped(let title, let detail):
                Label("Angehalten: \(title)", systemImage: "exclamationmark.octagon.fill").font(.caption.bold()).foregroundStyle(.red)
                Text(detail).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Neu starten") { store.apply(keepValues: true) }.controlSize(.small)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}
