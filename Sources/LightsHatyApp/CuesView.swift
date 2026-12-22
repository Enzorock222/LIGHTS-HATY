#if os(macOS)
import SwiftUI
import AppKit
import LightsCore

/// Sezione "Palette e cue list": playback in stile console, richiamabili da QLab.
struct CuesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HSplitView {
            VStack(spacing: 0) {
                CueListPanel()
                Divider()
                PalettePanel()
            }
            .frame(minWidth: 380, idealWidth: 430)

            ScrollView {
                CueInspectorArea()
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 340, idealWidth: 380)

            StagePreview()
                .frame(minWidth: 320)
        }
    }
}

// MARK: - Cue list

struct CueListPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Cue list").font(.headline)
                Spacer()
                Button { model.addCueList() } label: { Label("Nuova lista", systemImage: "plus") }
                    .controlSize(.small)
            }
            if model.show.cueListList.isEmpty {
                Text("Una cue list è una sequenza di \"quadri\" luce (cue) con tempi di dissolvenza, come sulle console professionali. QLab può mandare GO, BACK e salti con OSC. Crea la prima lista per iniziare.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            } else if let list = model.selectedCueList {
                Picker("Lista", selection: Binding(get: { list.id }, set: { model.selectedCueListID = $0; model.selectedCueID = nil })) {
                    ForEach(model.show.cueListList) { l in Text(l.name).tag(l.id) }
                }
                .labelsHidden()
                transport(list)
                cueTable(list)
            }
        }
        .padding(12)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func transport(_ list: CueList) -> some View {
        let status = playback.cueStatus[list.id]
        let current = list.cues.first { $0.id == status?.currentCueID }
        let next = model.cueEngine.nextCue(of: list)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { model.cueGo(list) } label: {
                    Text("GO").font(.title3.bold()).frame(width: 70, height: 30)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .keyboardShortcut("g", modifiers: [.command])
                .help("GO (⌘G): parte la prossima cue")
                Button { model.cueBack(list) } label: { Label("Back", systemImage: "backward.end") }
                Button { model.cueRelease(list) } label: { Label("Rilascia", systemImage: "stop.circle") }
                    .help("Spegne la lista con una dissolvenza: torna visibile la timeline")
                Spacer()
            }
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Attiva: \(current.map { "\($0.numberText) · \($0.name)" } ?? "—")").font(.caption.weight(.semibold))
                    Text("Prossima: \(next.map { "\($0.numberText) · \($0.name)" } ?? "fine lista")").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if let s = status, s.progress < 1 {
                    ProgressView(value: s.progress).frame(width: 90)
                }
            }
            HStack {
                Text("Livello").font(.caption)
                Slider(value: model.listBinding(list.id).master, in: 0...1)
                Toggle("Tracking", isOn: model.listBinding(list.id).tracking)
                    .help("Con il tracking i valori restano finché una cue successiva non li cambia (standard teatrale)")
                Toggle("Loop", isOn: model.listBinding(list.id).loop)
            }
            .controlSize(.small)
        }
    }

    private func cueTable(_ list: CueList) -> some View {
        let status = playback.cueStatus[list.id]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("N°").frame(width: 34, alignment: .leading)
                Text("Nome")
                Spacer()
                Text("Fade").frame(width: 44, alignment: .trailing)
                Text("Avvio").frame(width: 60, alignment: .trailing)
            }
            .font(.caption2).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(list.sortedCues) { cue in
                        cueRow(cue, list: list, active: cue.id == status?.currentCueID)
                    }
                }
            }
            .frame(minHeight: 120)
            HStack {
                Button { model.addCue(to: list.id) } label: { Label("Cue", systemImage: "plus") }
                Button { model.recordCueFromStage(to: list.id) } label: { Label("Registra dal palco", systemImage: "camera") }
                    .help("Crea una cue con quello che si vede ora (timeline e cue attive)")
                Spacer()
                Menu {
                    Button("Rinomina lista…") { rename(list) }
                    Button("Elimina lista", role: .destructive) { model.deleteCueList(list.id) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .controlSize(.small)
        }
    }

    private func cueRow(_ cue: Cue, list: CueList, active: Bool) -> some View {
        let selected = model.selectedCueID == cue.id
        return HStack {
            Image(systemName: active ? "play.fill" : "circle.fill")
                .font(.system(size: active ? 9 : 4))
                .foregroundStyle(active ? Color.green : Color.secondary)
                .frame(width: 10)
            Text(cue.numberText).font(.caption.monospacedDigit()).frame(width: 22, alignment: .leading)
            Text(cue.name.isEmpty ? "—" : cue.name).lineLimit(1)
            Spacer()
            Text(String(format: "%.1fs", cue.fadeTime)).font(.caption.monospacedDigit()).frame(width: 44, alignment: .trailing)
            Text(cue.trigger == .manual ? "GO" : cue.trigger == .follow ? "follow" : String(format: "+%.1fs", cue.waitTime))
                .font(.caption).foregroundStyle(cue.trigger == .manual ? Color.secondary : Color.orange)
                .frame(width: 60, alignment: .trailing)
        }
        .padding(.vertical, 3).padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 5).fill(selected ? Color.accentColor.opacity(0.3) : (active ? Color.green.opacity(0.12) : Color.clear)))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedCueID = cue.id
            model.selectedPaletteID = nil
            model.selectedEntryID = cue.entries.first?.id
        }
        .contextMenu {
            Button("Vai a questa cue") { model.cueJump(list, number: cue.number) }
            Button("Duplica") { model.duplicateCue(listID: list.id, cueID: cue.id) }
            Button("Elimina", role: .destructive) { model.deleteCue(listID: list.id, cueID: cue.id) }
        }
    }

    private func rename(_ list: CueList) {
        let a = NSAlert()
        a.messageText = "Nome della cue list"
        a.informativeText = "QLab la richiama con /haty/list/go \"nome\"."
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        f.stringValue = list.name
        a.accessoryView = f
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Annulla")
        if a.runModal() == .alertFirstButtonReturn, !f.stringValue.isEmpty {
            model.listBinding(list.id).wrappedValue.name = f.stringValue
        }
    }
}

// MARK: - Palette

struct PalettePanel: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Palette").font(.headline)
                Spacer()
                Menu {
                    ForEach(PaletteKind.allCases, id: \.self) { k in
                        Button { model.addPalette(k) } label: { Label(k.displayName, systemImage: k.icon) }
                    }
                } label: { Label("Nuova", systemImage: "plus") }
                .fixedSize()
                .controlSize(.small)
            }
            if model.show.paletteList.isEmpty {
                Text("Le palette sono look con un nome (\"Rosso\", \"Pubblico\", \"Su batterista\") da usare nelle cue: se modifichi la palette, cambiano tutte le cue che la usano.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6)], spacing: 6) {
                    ForEach(model.show.paletteList) { p in
                        paletteTile(p)
                    }
                }
            }
        }
        .padding(12)
        .frame(minHeight: 160, maxHeight: 280, alignment: .top)
    }

    private func paletteTile(_ p: LookPalette) -> some View {
        let selected = model.selectedPaletteID == p.id
        let swatch = p.values.color?.color ?? Color.gray.opacity(0.4)
        return VStack(spacing: 3) {
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(p.kind == .color ? swatch : Color.gray.opacity(0.25))
                Image(systemName: p.kind.icon).foregroundStyle(.white.opacity(0.85))
            }
            .frame(height: 30)
            Text(p.name).font(.caption2).lineLimit(1)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 7).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectedPaletteID = p.id
            model.selectedCueID = nil
        }
    }
}

// MARK: - Inspector

struct CueInspectorArea: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if let pid = model.selectedPaletteID, model.show.palette(pid) != nil {
            PaletteInspector(paletteID: pid)
        } else if let list = model.selectedCueList, let cid = model.selectedCueID, list.cues.contains(where: { $0.id == cid }) {
            CueInspector(listID: list.id, cueID: cid)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Come si usa").font(.headline)
                Text("""
                1. Crea le palette (colori, posizioni, beam) e una cue list.
                2. Aggiungi le cue: per ognuna scegli i fari, le palette o i valori, un effetto se vuoi, e il tempo di dissolvenza.
                3. Premi GO (o ⌘G) per provarle: il risultato si vede nella vista a destra.
                4. Da QLab: Network Cue con /haty/list/go (prossima cue), /haty/list/cue "Lista" 5 (salta alla cue 5), /haty/list/release.

                Le cue list stanno sopra la timeline: dove una cue imposta un faro, vince la cue. Rilasciando la lista torna la timeline.
                """)
                .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct CueInspector: View {
    @EnvironmentObject var model: AppModel
    let listID: UUID
    let cueID: UUID

    var body: some View {
        let cue = model.cueBinding(listID: listID, cueID: cueID)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Cue").font(.headline)
                Spacer()
                Button(role: .destructive) { model.deleteCue(listID: listID, cueID: cueID) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            HStack {
                Text("Numero").font(.caption)
                TextField("", value: cue.number, format: .number).frame(width: 60)
                TextField("Nome", text: cue.name)
            }
            numberRow("Dissolvenza (s)", cue.fadeTime)
            numberRow("Ritardo (s)", cue.delay)
            Picker("Avvio", selection: cue.trigger) {
                ForEach(CueTrigger.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            if cue.wrappedValue.trigger == .wait {
                numberRow("Attesa dopo la precedente (s)", cue.waitTime)
            }
            Divider()
            HStack {
                Text("Contenuto").font(.subheadline.weight(.semibold))
                Spacer()
                Button { addEntry(cue) } label: { Label("Riga", systemImage: "plus") }.controlSize(.small)
            }
            ForEach(cue.wrappedValue.entries) { entry in
                CueEntryEditor(cue: cue, entryID: entry.id)
            }
        }
    }

    private func addEntry(_ cue: Binding<Cue>) {
        let e = CueEntry(target: .all, values: AttributeValues(intensity: 1))
        cue.wrappedValue.entries.append(e)
        model.selectedEntryID = e.id
    }

    private func numberRow(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.caption)
            Spacer()
            TextField("", value: value, format: .number.precision(.fractionLength(1))).frame(width: 70).multilineTextAlignment(.trailing)
        }
    }
}

/// Una riga di cue: a chi si applica, palette, valori ed effetto.
struct CueEntryEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var cue: Cue
    let entryID: UUID

    private var entry: Binding<CueEntry> {
        Binding(get: { cue.entries.first { $0.id == entryID } ?? CueEntry() },
                set: { v in if let i = cue.entries.firstIndex(where: { $0.id == entryID }) { cue.entries[i] = v } })
    }

    var body: some View {
        let expanded = model.selectedEntryID == entryID
        let e = entry.wrappedValue
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.caption)
                Text(model.show.targetName(e.target)).font(.callout.weight(.semibold))
                Text(summary(e)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Button { cue.entries.removeAll { $0.id == entryID } } label: { Image(systemName: "xmark.circle") }
                    .buttonStyle(.borderless)
            }
            .contentShape(Rectangle())
            .onTapGesture { model.selectedEntryID = expanded ? nil : entryID }

            if expanded {
                targetMenu
                paletteChips
                AttributeValuesEditor(values: entry.values)
                Toggle("Effetto", isOn: Binding(get: { entry.wrappedValue.effect != nil },
                                                set: { entry.wrappedValue.effect = $0 ? Effect(kind: .shape, periodBeats: 2) : nil }))
                if entry.wrappedValue.effect != nil {
                    EffectParamsEditor(effect: Binding(get: { entry.wrappedValue.effect ?? Effect(kind: .shape) },
                                                       set: { entry.wrappedValue.effect = $0 }))
                        .padding(.leading, 8)
                    Text("Gli effetti nelle cue seguono il BPM dello show (\(Int(model.show.beatGrid.bpm.rounded())) BPM).")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.gray.opacity(expanded ? 0.16 : 0.08)))
    }

    private var targetMenu: some View {
        Menu("Fari: \(model.show.targetName(entry.wrappedValue.target))") {
            Button("Tutti i fari") { entry.wrappedValue.target = .all }
            if !model.show.groups.isEmpty {
                Section("Gruppi") {
                    ForEach(model.show.groups) { g in
                        Button(g.name) { entry.wrappedValue.target = .group(g.id) }
                    }
                }
            }
            Section("Faro singolo") {
                ForEach(model.show.fixtures) { f in
                    Button(f.name) { entry.wrappedValue.target = .fixtures([f.id]) }
                }
            }
        }
    }

    private var paletteChips: some View {
        let ids = entry.wrappedValue.paletteIDs
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Palette").font(.caption)
                Spacer()
                Menu("Aggiungi") {
                    ForEach(model.show.paletteList) { p in
                        Button(p.name) {
                            if !entry.wrappedValue.paletteIDs.contains(p.id) { entry.wrappedValue.paletteIDs.append(p.id) }
                        }
                    }
                }
                .fixedSize()
                .disabled(model.show.paletteList.isEmpty)
            }
            if !ids.isEmpty {
                HStack {
                    ForEach(ids, id: \.self) { pid in
                        HStack(spacing: 3) {
                            Text(model.show.palette(pid)?.name ?? "?").font(.caption)
                            Button { entry.wrappedValue.paletteIDs.removeAll { $0 == pid } } label: { Image(systemName: "xmark") }
                                .buttonStyle(.borderless).font(.caption2)
                        }
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.25)))
                    }
                }
            }
        }
    }

    private func summary(_ e: CueEntry) -> String {
        var parts: [String] = []
        if let i = e.values.intensity { parts.append("\(Int((i * 100).rounded()))%") }
        if e.values.color != nil { parts.append("colore") }
        if e.values.pan != nil || e.values.tilt != nil { parts.append("posizione") }
        if !e.paletteIDs.isEmpty { parts.append("\(e.paletteIDs.count) palette") }
        if let fx = e.effect { parts.append(fx.kind.displayName) }
        return parts.joined(separator: " · ")
    }
}

/// Valori facoltativi: ogni attributo si attiva con la sua casella.
struct AttributeValuesEditor: View {
    @Binding var values: AttributeValues
    var kinds: Set<PaletteKind> = [.intensity, .color, .position, .beam]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if kinds.contains(.intensity) {
                Toggle("Intensità", isOn: isSet(\.intensity, 1.0))
                if values.intensity != nil { valueSlider("Livello", bind(\.intensity, 1), 0...1).padding(.leading, 18) }
            }
            if kinds.contains(.color) {
                Toggle("Colore", isOn: isSet(\.color, RGB.white))
                if let c = values.color {
                    ColorPicker("Colore", selection: Binding(get: { c.color }, set: { values.color = RGB(color: $0) }), supportsOpacity: false)
                        .padding(.leading, 18)
                }
            }
            if kinds.contains(.position) {
                Toggle("Posizione (teste mobili)", isOn: Binding(get: { values.pan != nil || values.tilt != nil },
                                                                 set: { on in values.pan = on ? 0.5 : nil; values.tilt = on ? 0.5 : nil }))
                if values.pan != nil || values.tilt != nil {
                    valueSlider("Pan", bind(\.pan, 0.5), 0...1).padding(.leading, 18)
                    valueSlider("Tilt", bind(\.tilt, 0.5), 0...1).padding(.leading, 18)
                }
            }
            if kinds.contains(.beam) {
                Toggle("Zoom", isOn: isSet(\.zoom, 0.5))
                if values.zoom != nil { valueSlider("Zoom", bind(\.zoom, 0.5), 0...1).padding(.leading, 18) }
                Toggle("Strobo", isOn: isSet(\.strobe, 0.6))
                if values.strobe != nil { valueSlider("Velocità strobo (0 = spento)", bind(\.strobe, 0.6), 0...1).padding(.leading, 18) }
            }
        }
    }

    private func isSet<T>(_ kp: WritableKeyPath<AttributeValues, T?>, _ def: T) -> Binding<Bool> {
        Binding(get: { values[keyPath: kp] != nil }, set: { values[keyPath: kp] = $0 ? def : nil })
    }

    private func bind(_ kp: WritableKeyPath<AttributeValues, Double?>, _ def: Double) -> Binding<Double> {
        Binding(get: { values[keyPath: kp] ?? def }, set: { values[keyPath: kp] = $0 })
    }
}

struct PaletteInspector: View {
    @EnvironmentObject var model: AppModel
    let paletteID: UUID

    var body: some View {
        let p = model.paletteBinding(paletteID)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Palette", systemImage: p.wrappedValue.kind.icon).font(.headline)
                Spacer()
                Button(role: .destructive) { model.deletePalette(paletteID) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            TextField("Nome", text: p.name)
            Picker("Tipo", selection: p.kind) {
                ForEach(PaletteKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            Text("Valori per tutti i fari").font(.subheadline.weight(.semibold))
            AttributeValuesEditor(values: p.values, kinds: p.wrappedValue.kind == .all ? [.intensity, .color, .position, .beam] : [p.wrappedValue.kind])
            Divider()
            Text("Valori per singolo faro").font(.subheadline.weight(.semibold))
            Text(p.wrappedValue.perFixture.isEmpty
                 ? "Nessuno. Usa \"Registra dal palco\" per memorizzare i valori attuali di ogni faro (utile per le posizioni delle teste mobili: ognuna punta nel suo punto)."
                 : "\(p.wrappedValue.perFixture.count) fari hanno valori propri, che prevalgono su quelli generali.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button { model.recordPalette(paletteID) } label: { Label("Registra dal palco", systemImage: "camera") }
                if !p.wrappedValue.perFixture.isEmpty {
                    Button("Cancella valori per faro") { p.wrappedValue.perFixture = [:] }
                }
            }
            .controlSize(.small)
        }
    }
}
#endif
