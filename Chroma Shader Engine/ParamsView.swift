import SwiftUI
import AppKit

/// A small panel with one control per manifest param.
struct ParamsView: View {
    let store: ShaderStore
    @State private var expanded = true

    var body: some View {
        if !store.controls.isEmpty {
            DisclosureGroup("Parameter", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(store.controls.indices, id: \.self) { i in
                        row(i)
                    }
                }
                .padding(.top, 6)
            }
            .font(.caption.bold())
            .padding(10)
            .frame(width: 230)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    @ViewBuilder
    private func row(_ i: Int) -> some View {
        let c = store.controls[i]
        VStack(alignment: .leading, spacing: 2) {
            switch c.kind {
            case .float:
                Text("\(c.label)  \(String(format: "%.2f", c.value[0]))").font(.caption)
                if let step = c.step, step > 0 {
                    Slider(value: scalar(i), in: c.min...c.max, step: step)
                } else {
                    Slider(value: scalar(i), in: c.min...c.max)
                }
            case .toggle:
                Toggle(c.label, isOn: Binding(
                    get: { store.controls[i].value[0] > 0.5 },
                    set: { store.controls[i].value[0] = $0 ? 1 : 0 }))
                    .font(.caption)
            case .choice:
                Picker(c.label, selection: Binding(
                    get: { Int(store.controls[i].value[0]) },
                    set: { store.controls[i].value[0] = Float($0) })) {
                    ForEach(c.options.indices, id: \.self) { Text(c.options[$0]).tag($0) }
                }
                .font(.caption)
            case .color:
                ColorPicker(c.label, selection: Binding(
                    get: {
                        let v = store.controls[i].value
                        return Color(.sRGB, red: Double(v[0]), green: Double(v[1]), blue: Double(v[2]))
                    },
                    set: { color in
                        if let ns = NSColor(color).usingColorSpace(.sRGB) {
                            store.controls[i].value = [Float(ns.redComponent), Float(ns.greenComponent), Float(ns.blueComponent)]
                        }
                    }), supportsOpacity: false)
                    .font(.caption)
            }
        }
    }

    private func scalar(_ i: Int) -> Binding<Float> {
        Binding(get: { store.controls[i].value[0] }, set: { store.controls[i].value[0] = $0 })
    }
}
