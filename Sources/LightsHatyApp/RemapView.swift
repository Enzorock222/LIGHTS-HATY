#if os(macOS)
import SwiftUI
import LightsCore

struct RemapView: View {
    @EnvironmentObject var model: AppModel
    @State private var inventory: [InventoryItem] = []
    @State private var result: RemapResult?
    @State private var backup: Show?
    @State private var quickTargets: [String: String] = [:]   // profilo sorgente → profilo destinazione
    @State private var quickModes: [String: String] = [:]

    var body: some View {
        let _ = model.libraryVersion
        let profiles = model.library.all
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("La programmazione è salvata in modo astratto (intensità, colore, posizione, strobo): cambiando i fari, il programma ricalcola i canali DMX per il nuovo hardware. Movimento e colori vengono approssimati quando il nuovo faro ha meno capacità.")
                    .font(.callout).foregroundStyle(.secondary)

                if let backup {
                    HStack {
                        Image(systemName: "arrow.uturn.backward.circle")
                        Text("Rimappatura applicata.")
                        Button("Ripristina lo show precedente") { model.show = backup; self.backup = nil; model.markDirty() }
                    }
                    .padding(8).background(RoundedRectangle(cornerRadius: 6).fill(Color.green.opacity(0.15)))
                }

                GroupBox("Sostituzione rapida (un click)") {
                    VStack(alignment: .leading, spacing: 8) {
                        let used = Dictionary(grouping: model.show.fixtures, by: \.profileID)
                        if used.isEmpty { Text("Nessun faro nello show.").foregroundStyle(.secondary) }
                        ForEach(used.keys.sorted(), id: \.self) { pid in
                            HStack {
                                Text("\(used[pid]?.count ?? 0) × \(model.library.profile(id: pid)?.displayName ?? pid)")
                                    .frame(width: 260, alignment: .leading)
                                Image(systemName: "arrow.right")
                                Picker("", selection: Binding(get: { quickTargets[pid] ?? "" }, set: { quickTargets[pid] = $0; quickModes[pid] = nil })) {
                                    Text("Scegli…").tag("")
                                    ForEach(profiles) { p in Text(p.displayName).tag(p.id) }
                                }
                                .labelsHidden().frame(width: 260)
                                if let tid = quickTargets[pid], let tp = model.library.profile(id: tid) {
                                    Picker("", selection: Binding(get: { quickModes[pid] ?? tp.modes.last!.name }, set: { quickModes[pid] = $0 })) {
                                        ForEach(tp.modes) { m in Text("\(m.name) (\(m.footprint) ch)").tag(m.name) }
                                    }
                                    .labelsHidden().frame(width: 160)
                                    Button("Sostituisci") {
                                        backup = model.show
                                        model.show = Remapper.replaceProfile(in: model.show, fromID: pid, to: tp,
                                                                             modeName: quickModes[pid] ?? tp.modes.last!.name, library: model.library)
                                        model.markDirty()
                                        quickTargets[pid] = nil
                                    }
                                }
                            }
                        }
                        Text("Gli indirizzi DMX vengono riassegnati in sequenza: controlla la Patch dopo la sostituzione.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(6)
                }

                GroupBox("Rimappatura sull'inventario della location") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Elenca i fari disponibili in teatro / palazzetto: il programma assegna a ogni faro dello show quello più compatibile (prima le teste mobili, poi i fari a colori, poi gli altri).")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach($inventory) { $item in
                            HStack {
                                Picker("", selection: $item.profileID) {
                                    ForEach(profiles) { p in Text(p.displayName).tag(p.id) }
                                }
                                .labelsHidden().frame(width: 280)
                                if let p = model.library.profile(id: item.profileID) {
                                    Picker("", selection: $item.modeName) {
                                        ForEach(p.modes) { m in Text("\(m.name) (\(m.footprint) ch)").tag(m.name) }
                                    }
                                    .labelsHidden().frame(width: 170)
                                }
                                Stepper("Quantità: \(item.quantity)", value: $item.quantity, in: 1...500)
                                Button {
                                    let id = item.id
                                    DispatchQueue.main.async { inventory.removeAll { $0.id == id } }
                                } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                            }
                            .onChange(of: item.profileID) { newID in
                                if let p = model.library.profile(id: newID), p.mode(named: item.modeName)?.name != item.modeName {
                                    item.modeName = p.modes.last?.name ?? ""
                                }
                            }
                        }
                        HStack {
                            Button { addItem() } label: { Label("Aggiungi tipo di faro", systemImage: "plus") }
                            Spacer()
                            Button { result = Remapper.remap(show: model.show, inventory: inventory, library: model.library) } label: {
                                Label("Calcola rimappatura", systemImage: "arrow.triangle.swap")
                            }
                            .disabled(inventory.isEmpty)
                        }
                    }
                    .padding(6)
                }

                if let r = result {
                    GroupBox("Anteprima") {
                        VStack(alignment: .leading, spacing: 6) {
                            let avg = r.assignments.isEmpty ? 0 : r.assignments.map(\.score).reduce(0, +) / Double(r.assignments.count)
                            Text("Compatibilità media: \(Int(avg * 100))% · \(r.unassigned.count) fari senza corrispondenza")
                                .font(.headline)
                            ForEach(r.assignments) { a in
                                HStack(alignment: .top) {
                                    Circle().fill(scoreColor(a.score)).frame(width: 8, height: 8).padding(.top, 5)
                                    Text(a.fixtureName).frame(width: 120, alignment: .leading)
                                    Text(model.library.profile(id: a.fromProfileID)?.model ?? a.fromProfileID).frame(width: 180, alignment: .leading)
                                    Image(systemName: "arrow.right")
                                    Text(a.toProfileID.flatMap { model.library.profile(id: $0)?.model } ?? "—").frame(width: 180, alignment: .leading)
                                    Text("\(Int(a.score * 100))%").monospacedDigit().frame(width: 44)
                                    Text(a.warnings.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                                }
                                .font(.callout)
                            }
                            HStack {
                                Spacer()
                                Button("Annulla") { result = nil }
                                Button("Applica allo show") {
                                    backup = model.show
                                    model.show = r.show
                                    model.markDirty()
                                    result = nil
                                }
                                .keyboardShortcut(.defaultAction)
                            }
                        }
                        .padding(6)
                    }
                }
            }
            .padding(16)
        }
    }

    private func addItem() {
        let p = model.library.all.first { $0.id == BuiltinFixtures.rgbwPar.id } ?? model.library.all[0]
        inventory.append(InventoryItem(profileID: p.id, modeName: p.modes.last?.name ?? "", quantity: 4))
    }

    private func scoreColor(_ s: Double) -> Color {
        s >= 0.85 ? .green : (s >= 0.6 ? .yellow : (s > 0 ? .orange : .red))
    }
}
#endif
