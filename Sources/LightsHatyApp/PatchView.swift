#if os(macOS)
import SwiftUI
import LightsCore

struct PatchView: View {
    @EnvironmentObject var model: AppModel
    @State private var selection = Set<UUID>()
    @State private var showAdd = false

    var body: some View {
        let _ = model.libraryVersion
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    Button { showAdd = true } label: { Label("Aggiungi fari", systemImage: "plus") }
                    Button { model.autoPatchAll() } label: { Label("Indirizza automaticamente", systemImage: "number") }
                    Button { model.importMVRPanel() } label: { Label("Importa MVR", systemImage: "square.and.arrow.down.on.square") }
                        .help("Importa una scena MVR (Vectorworks, grandMA3, Capture…): fari, profili GDTF, indirizzi e posizioni")
                    Button { createGroup() } label: { Label("Crea gruppo dalla selezione", systemImage: "rectangle.3.group") }
                        .disabled(selection.isEmpty)
                    Spacer()
                    Button(role: .destructive) { model.removeFixtures(selection); selection = [] } label: { Label("Elimina", systemImage: "trash") }
                        .disabled(selection.isEmpty)
                }
                .padding(8)
                let conflicts = Patcher.conflicts(in: model.show.fixtures, library: model.library)
                if !conflicts.isEmpty {
                    Label("\(conflicts.count) sovrapposizioni di indirizzi DMX (es. \(conflicts[0].0.name) e \(conflicts[0].1.name)). Usa \"Indirizza automaticamente\".",
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                }
                Table(model.show.fixtures, selection: $selection) {
                    TableColumn("Nome", value: \.name)
                    TableColumn("Profilo") { f in Text(model.library.profile(id: f.profileID)?.displayName ?? f.profileID) }
                    TableColumn("Modo", value: \.modeName)
                    TableColumn("Universo") { f in Text("\(f.universe)") }.width(70)
                    TableColumn("Indirizzo") { f in Text("\(f.address)") }.width(70)
                    TableColumn("Canali") { f in Text("\(Patcher.footprint(of: f, library: model.library))") }.width(60)
                }
            }
            .frame(minWidth: 520)

            VStack(alignment: .leading, spacing: 12) {
                if selection.count == 1, let id = selection.first, let i = model.show.fixtures.firstIndex(where: { $0.id == id }) {
                    FixtureEditor(fixture: $model.show.fixtures[i])
                } else {
                    Text(selection.isEmpty ? "Seleziona un faro per modificarlo" : "\(selection.count) fari selezionati")
                        .foregroundStyle(.secondary)
                }
                Divider()
                GroupsEditor(selection: $selection)
                Spacer()
            }
            .padding(12)
            .frame(minWidth: 300, maxWidth: 380)
        }
        .sheet(isPresented: $showAdd) { AddFixtureSheet() }
    }

    private func createGroup() {
        let ordered = model.show.fixtures.filter { selection.contains($0.id) }.sorted { $0.position.x < $1.position.x }.map(\.id)
        model.show.groups.append(FixtureGroup(name: "Gruppo \(model.show.groups.count + 1)", fixtureIDs: ordered))
        model.markDirty()
    }
}

struct FixtureEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var fixture: PatchedFixture

    var body: some View {
        let profile = model.library.profile(id: fixture.profileID)
        VStack(alignment: .leading, spacing: 8) {
            Text("Faro").font(.headline)
            TextField("Nome", text: $fixture.name)
            Text(profile?.displayName ?? fixture.profileID).foregroundStyle(.secondary)
            if let profile {
                Picker("Modo", selection: $fixture.modeName) {
                    ForEach(profile.modes) { m in Text("\(m.name) (\(m.footprint) ch)").tag(m.name) }
                }
                Text(profile.mode(named: fixture.modeName)?.capabilities.summary ?? "").font(.caption).foregroundStyle(.secondary)
            }
            Stepper("Universo: \(fixture.universe)", value: $fixture.universe, in: 1...64)
            HStack {
                Text("Indirizzo")
                TextField("", value: $fixture.address, format: .number).frame(width: 60)
                Stepper("", value: $fixture.address, in: 1...512).labelsHidden()
            }
            Text("Posizione sul palco: trascina il faro nella vista \"Timeline e palco\".").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct GroupsEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var selection: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Gruppi").font(.headline)
            if model.show.groups.isEmpty {
                Text("Seleziona più fari e premi \"Crea gruppo dalla selezione\". I gruppi sono i bersagli delle tracce.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach($model.show.groups) { $g in
                HStack {
                    TextField("Nome", text: $g.name)
                    Text("\(g.fixtureIDs.count)").foregroundStyle(.secondary).monospacedDigit()
                    Button { selection = Set(g.fixtureIDs) } label: { Image(systemName: "checklist") }
                        .buttonStyle(.borderless).help("Seleziona i fari del gruppo")
                    Button {
                        let id = g.id
                        DispatchQueue.main.async {
                            model.show.groups.removeAll { $0.id == id }
                            for t in model.show.tracks.indices where model.show.tracks[t].groupID == id { model.show.tracks[t].groupID = nil }
                            model.markDirty()
                        }
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}

struct AddFixtureSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var profileID: String?
    @State private var modeName = ""
    @State private var count = 4
    @State private var universe = 1
    @State private var prefix = ""

    var body: some View {
        let profiles = model.library.search(search)
        VStack(alignment: .leading, spacing: 10) {
            Text("Aggiungi fari").font(.title3.bold())
            TextField("Cerca marca, modello o tipo…", text: $search)
            List(profiles, selection: $profileID) { p in
                VStack(alignment: .leading) {
                    Text(p.displayName)
                    Text("\(p.category.displayName) · \(p.modes.count) modi · \(p.source)").font(.caption).foregroundStyle(.secondary)
                }
                .tag(p.id)
            }
            .frame(minHeight: 260)
            if let id = profileID, let p = model.library.profile(id: id) {
                Picker("Modo", selection: $modeName) {
                    ForEach(p.modes) { m in Text("\(m.name) (\(m.footprint) ch) — \(m.capabilities.summary)").tag(m.name) }
                }
                HStack {
                    Stepper("Quantità: \(count)", value: $count, in: 1...128)
                    Stepper("Universo: \(universe)", value: $universe, in: 1...64)
                }
                TextField("Nome", text: $prefix)
            }
            HStack {
                Text("Non trovi il tuo faro? Importalo dalla Libreria (Open Fixture Library).").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Annulla") { dismiss() }
                Button("Aggiungi") {
                    guard let id = profileID, let p = model.library.profile(id: id) else { return }
                    let mode = p.mode(named: modeName)?.name ?? p.modes[0].name
                    model.addFixtures(profile: p, modeName: mode, count: count, universe: universe,
                                      namePrefix: prefix.isEmpty ? p.model : prefix)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(profileID == nil)
            }
        }
        .padding(16)
        .frame(width: 620, height: 560)
        .onChange(of: profileID) { id in
            if let id, let p = model.library.profile(id: id) {
                modeName = p.modes.last?.name ?? ""
                prefix = p.model
            }
        }
    }
}
#endif
