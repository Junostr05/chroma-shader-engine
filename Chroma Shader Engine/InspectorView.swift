import SwiftUI
import AppKit

/// The details of the open shader and of the device it runs on, as a standard grouped form.
struct InspectorView: View {
    let store: ShaderStore
    let permission: AudioPermission
    let onAudioSetup: () -> Void

    var body: some View {
        @Bindable var player = store.player
        Form {
            Section("Wiedergabe") {
                LabeledContent("Audio") { AudioStatusLabel(status: store.audioStatus, permission: permission) }
                LevelBar(level: store.audioLevel, active: store.audioStatus == .listening && permission.state == .granted)
                Button("Audiozugriff …", action: onAudioSetup)
            }

            Section("Gerät") {
                Picker("Gerät", selection: $player.profile) {
                    ForEach(DeviceProfile.all) { Text($0.name).tag($0) }
                }
                Toggle("Querformat", isOn: $player.landscape)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Neigung")
                    TiltPad(tilt: $player.tilt)
                    Text("Ziehen neigt das Gerät, ein Doppelklick setzt zurück. Die Maus ist ein Finger, mit ⌥ kommt ein zweiter dazu.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !store.controls.isEmpty {
                Section("Parameter") {
                    ForEach(store.controls) { ParamRow(store: store, control: $0) }
                }
            }

            Section("Leistung") {
                HealthRows(store: store)
            }
        }
        .formStyle(.grouped)
    }
}

/// How loud the music is, as a thin bar.
struct LevelBar: View {
    let level: Float
    let active: Bool

    var body: some View {
        ProgressView(value: Double(min(max(level, 0), 1)))
            .tint(active ? .green : .gray)
            .accessibilityLabel("Pegel")
    }
}

struct AudioStatusLabel: View {
    let status: AudioAnalyzer.Status
    let permission: AudioPermission

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text)
        }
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

/// One control per manifest param. Controls are found by their id every time they are read or written, never by a
/// position: the params change under the form while a manifest is edited.
struct ParamRow: View {
    let store: ShaderStore
    let control: ParamControl

    var body: some View {
        let c = control
        switch c.kind {
        case .float:
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(c.label)
                    Spacer()
                    Text(String(format: "%.2f", value(0))).monospacedDigit().foregroundStyle(.secondary)
                }
                if let step = c.step, step > 0 {
                    Slider(value: scalar, in: c.min...max(c.max, c.min + 0.0001), step: step)
                } else {
                    Slider(value: scalar, in: c.min...max(c.max, c.min + 0.0001))
                }
            }
        case .toggle:
            Toggle(c.label, isOn: Binding(get: { value(0) > 0.5 }, set: { set(0, $0 ? 1 : 0) }))
        case .choice:
            Picker(c.label, selection: Binding(get: { Int(value(0)) }, set: { set(0, Float($0)) })) {
                ForEach(c.options.indices, id: \.self) { Text(c.options[$0]).tag($0) }
            }
        case .color:
            ColorPicker(c.label, selection: Binding(
                get: { Color(.sRGB, red: Double(value(0)), green: Double(value(1)), blue: Double(value(2))) },
                set: { color in
                    if let ns = NSColor(color).usingColorSpace(.sRGB) {
                        set(0, Float(ns.redComponent)); set(1, Float(ns.greenComponent)); set(2, Float(ns.blueComponent))
                    }
                }), supportsOpacity: false)
        }
    }

    private func value(_ component: Int) -> Float {
        guard let c = store.controls.first(where: { $0.id == control.id }), c.value.indices.contains(component) else { return 0 }
        return c.value[component]
    }

    private func set(_ component: Int, _ v: Float) {
        guard let i = store.controls.firstIndex(where: { $0.id == control.id }),
              store.controls[i].value.indices.contains(component) else { return }
        store.controls[i].value[component] = v
    }

    private var scalar: Binding<Float> { Binding(get: { value(0) }, set: { set(0, $0) }) }
}

/// GPU time and how the shader is drawn; in words when the app cut something or set it aside.
struct HealthRows: View {
    let store: ShaderStore

    var body: some View {
        switch store.health {
        case .ok:
            LabeledContent("GPU") { Text(String(format: "%.1f ms", store.gpuMilliseconds)).monospacedDigit() }
            LabeledContent("Darstellung") { Text(store.renderInfo).multilineTextAlignment(.trailing) }
        case .slowed(let message):
            LabeledContent("GPU") { Text(String(format: "%.1f ms", store.gpuMilliseconds)).monospacedDigit() }
            Label(message, systemImage: "gauge.with.dots.needle.33percent")
                .foregroundStyle(.orange)
                .font(.callout)
        case .stopped(let title, let detail):
            Label("Angehalten: \(title)", systemImage: "exclamationmark.octagon.fill")
                .foregroundStyle(.red)
                .font(.callout.bold())
            Text(detail).font(.caption).foregroundStyle(.secondary)
            Button("Neu starten") { store.apply(keepValues: true) }
        }
    }
}

/// Drag the dot to tilt the simulated device: right = the right side goes down, up = the top goes down (away).
struct TiltPad: View {
    @Binding var tilt: CGPoint

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary)
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(.secondary.opacity(0.35))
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
        .accessibilityLabel("Neigung")
    }
}
