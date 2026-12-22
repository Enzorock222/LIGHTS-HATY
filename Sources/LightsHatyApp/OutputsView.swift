#if os(macOS)
import SwiftUI
import LightsCore
import LightsOutput

struct OutputsView: View {
    @EnvironmentObject var model: AppModel
    @State private var serialPorts: [String] = DMXOutputEngine.serialPorts()
    @State private var monitorUniverse = 1

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Uscite") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Art-Net e sACN viaggiano sulla rete (cavo Ethernet o Wi-Fi) verso nodi DMX, console o fari con ingresso di rete: è lo standard in teatri e palazzetti. Le interfacce USB collegano direttamente un universo DMX al Mac.")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach($model.outputConfigs) { $cfg in
                            OutputRow(config: $cfg, serialPorts: serialPorts) {
                                let id = cfg.id
                                DispatchQueue.main.async { model.outputConfigs.removeAll { $0.id == id } }
                            }
                            Divider()
                        }
                        HStack {
                            Menu {
                                ForEach(OutputConfig.Kind.allCases, id: \.self) { k in
                                    Button(k.displayName) {
                                        model.outputConfigs.append(OutputConfig(kind: k, serialPath: serialPorts.first ?? ""))
                                    }
                                }
                            } label: { Label("Aggiungi uscita", systemImage: "plus") }
                            .fixedSize()
                            Button { serialPorts = DMXOutputEngine.serialPorts() } label: { Label("Aggiorna porte USB", systemImage: "arrow.clockwise") }
                            Spacer()
                            Button { model.applyOutputs() } label: { Label("Applica", systemImage: "checkmark.circle") }
                                .keyboardShortcut(.defaultAction)
                        }
                        ForEach(model.outputErrors, id: \.self) { e in
                            Label(e, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        if let e = model.engine.lastError {
                            Text("Ultimo errore di invio: \(e)").font(.caption).foregroundStyle(.orange)
                        }
                    }
                    .padding(6)
                }

                GroupBox("Monitor DMX") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Stepper("Universo \(monitorUniverse)", value: $monitorUniverse, in: 1...256)
                            Spacer()
                            Text("Universi usati: \(model.lastUniverses.keys.sorted().map { "\($0)" }.joined(separator: ", "))")
                                .foregroundStyle(.secondary)
                        }
                        DMXMonitor(values: model.lastUniverses[monitorUniverse] ?? [UInt8](repeating: 0, count: 512))
                    }
                    .padding(6)
                }
            }
            .padding(16)
        }
    }
}

struct OutputRow: View {
    @Binding var config: OutputConfig
    let serialPorts: [String]
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Toggle("", isOn: $config.enabled).labelsHidden()
            Text(config.kind.displayName).frame(width: 260, alignment: .leading)
            switch config.kind {
            case .artNet, .sACN:
                TextField(config.kind == .artNet ? "IP (vuoto = broadcast)" : "IP (vuoto = multicast)", text: $config.host)
                    .frame(width: 180)
                Stepper("Offset universo: \(config.universeOffset)", value: $config.universeOffset, in: -1...100)
                    .help(config.kind == .artNet ? "Art-Net numera gli universi da 0: con offset -1 l'universo 1 dello show diventa l'universo 0 Art-Net." : "Spostamento tra universo dello show e universo sACN.")
                Toggle("Solo universi", isOn: Binding(get: { config.universeFrom != nil },
                                                      set: { on in config.universeFrom = on ? 1 : nil; config.universeTo = on ? 1 : nil }))
                    .help("Per mandare universi diversi a nodi diversi: questa uscita invia solo l'intervallo scelto")
                if config.universeFrom != nil {
                    Stepper("da \(config.universeFrom ?? 1)", value: Binding(get: { config.universeFrom ?? 1 }, set: { config.universeFrom = $0 }), in: 1...256)
                    Stepper("a \(config.universeTo ?? 1)", value: Binding(get: { config.universeTo ?? 1 }, set: { config.universeTo = $0 }), in: 1...256)
                }
            case .enttecPro, .openDMX:
                Picker("", selection: $config.serialPath) {
                    if serialPorts.isEmpty { Text("Nessuna porta USB trovata").tag(config.serialPath) }
                    ForEach(serialPorts, id: \.self) { Text($0).tag($0) }
                }
                .labelsHidden().frame(width: 240)
                Stepper("Universo dello show: \(config.universe)", value: $config.universe, in: 1...64)
            }
            Spacer()
            Button(action: onDelete) { Image(systemName: "trash") }.buttonStyle(.borderless)
        }
    }
}

struct DMXMonitor: View {
    let values: [UInt8]
    var body: some View {
        Canvas { ctx, size in
            let cols = 32, rows = 16
            let w = size.width / CGFloat(cols), h = size.height / CGFloat(rows)
            for i in 0..<min(512, values.count) {
                let r = CGRect(x: CGFloat(i % cols) * w, y: CGFloat(i / cols) * h, width: w - 1, height: h - 1)
                let v = Double(values[i]) / 255
                ctx.fill(Path(r), with: .color(Color(red: 0.1 + 0.9 * v, green: 0.2 + 0.6 * v, blue: 0.15)))
                if w > 22 {
                    ctx.draw(Text("\(values[i])").font(.system(size: 8, design: .monospaced)).foregroundColor(.white.opacity(0.8)),
                             at: CGPoint(x: r.midX, y: r.midY))
                }
            }
        }
        .frame(height: 300)
        .help("Ogni casella è un canale (1–512, 32 per riga)")
    }
}
#endif
