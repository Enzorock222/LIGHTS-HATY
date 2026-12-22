#if os(macOS)
import SwiftUI
import LightsCore

/// Editor dei parametri di un effetto: usato dai clip della timeline e dalle righe delle cue.
struct EffectParamsEditor: View {
    @Binding var effect: Effect

    private let periods: [(Double, String)] = [(0.25, "1/4 di battito"), (0.5, "1/2 battito"), (1, "1 battito"), (2, "2 battiti"),
                                               (4, "1 battuta"), (8, "2 battute"), (16, "4 battute"), (32, "8 battute")]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Effetto", selection: $effect.kind) {
                ForEach(EffectKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            let kind = effect.kind
            let moving = effect.affectsMovement
            if !moving {
                if kind != .rainbow && !(kind == .pixel && pixelUsesHue) {
                    ColorPicker("Colore", selection: colorBinding(\.color), supportsOpacity: false)
                }
                if kind == .fade || kind == .alternate || kind == .shape || (kind == .pixel && !pixelUsesHue) {
                    ColorPicker(kind == .pixel ? "Colore di sfondo" : "Colore 2", selection: colorBinding(\.color2), supportsOpacity: false)
                }
                paletteRow
                slider("Intensità", $effect.intensity, 0...1)
            }
            if kind != .staticLook && kind != .fade && kind != .position && kind != .strobe && kind != .flicker {
                Picker(kind == .pixel ? "Velocità (un ciclo ogni)" : "Periodo", selection: $effect.periodBeats) {
                    ForEach(periods.indices, id: \.self) { i in Text(periods[i].1).tag(periods[i].0) }
                }
                if kind != .shape && kind != .pixel {
                    slider("Sfasamento tra fari", $effect.spread, 0...1)
                }
            }
            if (kind.isMovement || kind == .breathe) && kind != .position {
                slider(kind == .breathe ? "Profondità" : "Ampiezza", $effect.amplitude, 0...0.5)
            }
            if moving {
                slider("Pan (centro)", $effect.pan, 0...1)
                slider("Tilt (centro)", $effect.tilt, 0...1)
            }
            if kind == .strobe { slider("Velocità strobo", $effect.rate, 0...1) }
            if kind == .shape { shapeSection }
            if kind == .pixel { pixelSection }
        }
    }

    // MARK: Shape

    private var shape: Binding<ShapeEffect> {
        Binding(get: { effect.shape ?? ShapeEffect() }, set: { effect.shape = $0 })
    }

    private var shapeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Shape").font(.subheadline.weight(.semibold))
            Picker("Agisce su", selection: shape.attribute) {
                ForEach(ShapeAttribute.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Picker("Forma d'onda", selection: shape.wave) {
                ForEach(ShapeWave.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            slider("Ampiezza (size)", shape.size, 0...1)
            if shape.wrappedValue.attribute == .intensity || shape.wrappedValue.attribute == .zoom {
                slider("Centro (base)", shape.base, 0...1)
            }
            if shape.wrappedValue.wave == .square {
                slider("Durata accesa (duty)", shape.duty, 0.05...0.95)
            }
            slider("Sfasamento (0 = insieme, 1 = 360°)", shape.phaseSpread, 0...1)
            Picker("Verso", selection: shape.direction) {
                ForEach(ShapeDirection.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Stepper("Ali (wings): \(shape.wrappedValue.wings)", value: shape.wings, in: 1...8)
            Stepper("Gruppi: \(shape.wrappedValue.groups)", value: shape.groups, in: 1...16)
            Stepper("Blocchi: \(shape.wrappedValue.blocks)", value: shape.blocks, in: 1...16)
            Text("Ali: divide i fari in parti speculari. Gruppi: il disegno si ripete ogni N fari. Blocchi: N fari vicini si muovono insieme.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Pixel

    private var pixel: Binding<PixelEffect> {
        Binding(get: { effect.pixel ?? PixelEffect() }, set: { effect.pixel = $0 })
    }

    private var pixelUsesHue: Bool {
        let p = (effect.pixel ?? PixelEffect()).pattern
        return p == .rainbow || p == .plasma
    }

    private var pixelSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Pixel mapping").font(.subheadline.weight(.semibold))
            Picker("Disegno", selection: pixel.pattern) {
                ForEach(PixelPattern.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            slider("Direzione (gradi)", pixel.angle, 0...360)
            slider("Ripetizioni sul palco", pixel.scale, 0.25...6)
            let p = pixel.wrappedValue.pattern
            if p == .bars || p == .chase || p == .sparkle {
                slider("Larghezza / densità", pixel.width, 0.02...1)
            }
            slider("Lunghezza barre e tubi (m)", pixel.cellSpanMeters, 0.2...3)
            Text("Il disegno viene proiettato sulla pianta dello stage: ogni faro (e ogni cella di barre e tubi a pixel) prende il colore del punto in cui si trova.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Helper

    private var paletteRow: some View {
        HStack(spacing: 4) {
            ForEach([RGB.red, .orange, .amber, .yellow, .green, .cyan, .blue, .purple, .magenta, .pink, .white, .warmWhite], id: \.self) { c in
                Button { effect.color = c } label: {
                    RoundedRectangle(cornerRadius: 3).fill(c.color).frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.3)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func colorBinding(_ kp: WritableKeyPath<Effect, RGB>) -> Binding<Color> {
        Binding(get: { effect[keyPath: kp].color }, set: { effect[keyPath: kp] = RGB(color: $0) })
    }
}

/// Riga con etichetta, valore e slider.
func valueSlider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
    VStack(alignment: .leading, spacing: 2) {
        HStack {
            Text(title).font(.caption)
            Spacer()
            Text(String(format: "%.2f", value.wrappedValue)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        Slider(value: value, in: range)
    }
}

extension EffectParamsEditor {
    fileprivate func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        valueSlider(title, value, range)
    }
}
#endif
