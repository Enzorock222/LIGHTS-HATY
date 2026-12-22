#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import LightsCore

/// Funzioni professionali: palette, cue list, timecode MTC, import GDTF/MVR, backup.
extension AppModel {
    /// Orologio del motore delle cue (secondi dall'avvio dell'app).
    var engineNow: TimeInterval { Date().timeIntervalSince(appClock) }

    // MARK: - Cue list: comandi

    func withList(_ name: String?, _ action: (CueList) -> Void) {
        guard let list = show.cueList(named: name) else {
            log("Cue list \"\(name ?? "")\" non trovata")
            return
        }
        action(list)
    }

    func cueGo(_ list: CueList) {
        cueEngine.go(list, show: show, now: engineNow)
        publishCueStatus(now: engineNow)
    }

    func cueBack(_ list: CueList) {
        cueEngine.back(list, show: show, now: engineNow)
        publishCueStatus(now: engineNow)
    }

    func cueRelease(_ list: CueList) {
        cueEngine.release(list, now: engineNow)
        publishCueStatus(now: engineNow)
    }

    func cueJump(_ list: CueList, number: Double) {
        cueEngine.jump(list, number: number, show: show, now: engineNow)
        publishCueStatus(now: engineNow)
    }

    func releaseAllCues() {
        cueEngine.releaseAll(show, now: engineNow)
        publishCueStatus(now: engineNow)
    }

    func publishCueStatus(now: TimeInterval) {
        var out: [UUID: CueRuntimeStatus] = [:]
        for l in show.cueListList {
            guard let pb = cueEngine.playback(l.id) else { continue }
            out[l.id] = CueRuntimeStatus(currentCueID: cueEngine.currentCue(of: l)?.id, progress: pb.progress(at: now))
        }
        if out != playback.cueStatus { playback.cueStatus = out }
    }

    // MARK: - Cue list: modifica

    var selectedCueList: CueList? {
        show.cueListList.first { $0.id == selectedCueListID } ?? show.cueListList.first
    }

    func addCueList() {
        let l = CueList(name: "Lista \(show.cueListList.count + 1)")
        show.cueListList.append(l)
        selectedCueListID = l.id
        selectedCueID = nil
    }

    func deleteCueList(_ id: UUID) {
        if let l = show.cueListList.first(where: { $0.id == id }) { cueEngine.release(l, now: engineNow, fade: 0) }
        show.cueListList.removeAll { $0.id == id }
        selectedCueListID = show.cueListList.first?.id
        selectedCueID = nil
    }

    /// Nuova cue vuota (o con una riga "tutti i fari" al 100%).
    func addCue(to listID: UUID) {
        guard let li = show.cueListList.firstIndex(where: { $0.id == listID }) else { return }
        let n = show.cueListList[li].nextNumber
        let cue = Cue(number: n, name: "Cue \(Int(n))", entries: [CueEntry(target: .all, values: AttributeValues(intensity: 1))])
        show.cueListList[li].cues.append(cue)
        selectedCueID = cue.id
        selectedPaletteID = nil
        selectedEntryID = cue.entries.first?.id
    }

    /// Nuova cue che "fotografa" ciò che si vede ora sul palco (timeline + cue attive).
    func recordCueFromStage(to listID: UUID) {
        guard let li = show.cueListList.firstIndex(where: { $0.id == listID }) else { return }
        let states = playback.states
        let entries = show.fixtures.compactMap { f -> CueEntry? in
            guard let st = states[f.id] else { return nil }
            return CueEntry(target: .fixtures([f.id]), values: AttributeValues(state: st))
        }
        let n = show.cueListList[li].nextNumber
        let cue = Cue(number: n, name: "Dal palco \(Int(n))", entries: entries)
        show.cueListList[li].cues.append(cue)
        selectedCueID = cue.id
        selectedPaletteID = nil
        statusMessage = "Cue \(Int(n)) registrata dallo stato attuale (\(entries.count) fari)"
    }

    func deleteCue(listID: UUID, cueID: UUID) {
        guard let li = show.cueListList.firstIndex(where: { $0.id == listID }) else { return }
        show.cueListList[li].cues.removeAll { $0.id == cueID }
        if selectedCueID == cueID { selectedCueID = nil }
    }

    func duplicateCue(listID: UUID, cueID: UUID) {
        guard let li = show.cueListList.firstIndex(where: { $0.id == listID }),
              var c = show.cueListList[li].cues.first(where: { $0.id == cueID }) else { return }
        c.id = UUID()
        c.number = show.cueListList[li].nextNumber
        c.name += " (copia)"
        c.entries = c.entries.map { var e = $0; e.id = UUID(); return e }
        show.cueListList[li].cues.append(c)
        selectedCueID = c.id
    }

    func listBinding(_ id: UUID) -> Binding<CueList> {
        Binding(get: { [unowned self] in self.show.cueListList.first { $0.id == id } ?? CueList(name: "") },
                set: { [unowned self] v in
                    if let i = self.show.cueListList.firstIndex(where: { $0.id == id }) { self.show.cueListList[i] = v }
                })
    }

    func cueBinding(listID: UUID, cueID: UUID) -> Binding<Cue> {
        Binding(get: { [unowned self] in
                    self.show.cueListList.first { $0.id == listID }?.cues.first { $0.id == cueID } ?? Cue(number: 0)
                },
                set: { [unowned self] v in
                    guard let li = self.show.cueListList.firstIndex(where: { $0.id == listID }),
                          let ci = self.show.cueListList[li].cues.firstIndex(where: { $0.id == cueID }) else { return }
                    self.show.cueListList[li].cues[ci] = v
                })
    }

    // MARK: - Palette

    func addPalette(_ kind: PaletteKind) {
        let values: AttributeValues
        switch kind {
        case .intensity: values = AttributeValues(intensity: 1)
        case .color: values = AttributeValues(color: .red)
        case .position: values = AttributeValues(pan: 0.5, tilt: 0.5)
        case .beam: values = AttributeValues(strobe: 0, zoom: 0.5)
        case .all: values = AttributeValues(intensity: 1, color: .white)
        }
        let count = show.paletteList.filter { $0.kind == kind }.count
        let p = LookPalette(name: "\(kind.displayName) \(count + 1)", kind: kind, values: values)
        show.paletteList.append(p)
        selectedPaletteID = p.id
        selectedCueID = nil
    }

    /// Memorizza nella palette i valori attuali di ogni faro (es. le posizioni delle teste mobili).
    func recordPalette(_ id: UUID) {
        guard let i = show.paletteList.firstIndex(where: { $0.id == id }) else { return }
        let kind = show.paletteList[i].kind
        var per: [UUID: AttributeValues] = [:]
        for f in show.fixtures {
            if let st = playback.states[f.id] { per[f.id] = AttributeValues(state: st, kind: kind) }
        }
        show.paletteList[i].perFixture = per
        statusMessage = "Palette \"\(show.paletteList[i].name)\" registrata da \(per.count) fari"
    }

    func deletePalette(_ id: UUID) {
        show.paletteList.removeAll { $0.id == id }
        for li in show.cueListList.indices {
            for ci in show.cueListList[li].cues.indices {
                for ei in show.cueListList[li].cues[ci].entries.indices {
                    show.cueListList[li].cues[ci].entries[ei].paletteIDs.removeAll { $0 == id }
                }
            }
        }
        if selectedPaletteID == id { selectedPaletteID = nil }
    }

    func paletteBinding(_ id: UUID) -> Binding<LookPalette> {
        Binding(get: { [unowned self] in self.show.paletteList.first { $0.id == id } ?? LookPalette(name: "", kind: .color) },
                set: { [unowned self] v in
                    if let i = self.show.paletteList.firstIndex(where: { $0.id == id }) { self.show.paletteList[i] = v }
                })
    }

    // MARK: - Timecode MTC

    func refreshMIDISources() {
        mtcSources = MIDITimecodeInput.sourceNames()
    }

    func startMTC() {
        refreshMIDISources()
        if mtcInput == nil {
            mtcInput = MIDITimecodeInput()
            mtcInput?.onEvent = { [weak self] e in
                Task { @MainActor in self?.handleMTC(e) }
            }
        }
        guard let input = mtcInput else {
            mtcStatus = "MIDI non disponibile su questo Mac"
            mtcEnabled = false
            return
        }
        let n = input.connect(sourceName: mtcSourceName)
        mtcEnabled = true
        mtcStatus = n == 0 ? "Nessuna sorgente MIDI trovata: attiva il Driver IAC (vedi guida)"
            : "In ascolto su \(mtcSourceName.isEmpty ? "tutte le sorgenti MIDI" : mtcSourceName)"
        saveSettings()
    }

    func stopMTC() {
        mtcInput?.disconnect()
        mtcEnabled = false
        mtcDriving = false
        mtcStatus = "Spento"
        saveSettings()
    }

    func handleMTC(_ e: MTCDecoder.Event) {
        let offset = show.timecodeOffset ?? 0
        switch e {
        case .running(let tc, let secs):
            playback.timecodeText = tc.text
            lastMTC = Date()
            let t = secs - offset
            guard t >= 0, t <= show.duration else { return }
            mtcDriving = true
            if !playback.isPlaying {
                play(from: t)
            } else if abs(playback.time - t) > 0.05 {
                seek(t)
            }
        case .locate(let tc, let secs):
            playback.timecodeText = tc.text
            let t = secs - offset
            if t >= 0 && t <= show.duration {
                if playback.isPlaying { pause() }
                seek(t)
            }
        }
    }

    /// Se il timecode si ferma (QLab in pausa o stop), si ferma anche lo show.
    func checkTimecodeTimeout() {
        guard mtcDriving, let last = lastMTC, Date().timeIntervalSince(last) > 0.3 else { return }
        mtcDriving = false
        if playback.isPlaying { pause() }
    }

    var timecodeOffsetText: String {
        get { Timecode(seconds: show.timecodeOffset ?? 0, rate: .fps25).text }
        set { show.timecodeOffset = Timecode.parse(newValue)?.totalSeconds ?? 0 }
    }

    // MARK: - Import GDTF / MVR

    func importMVRPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [UTType(filenameExtension: "mvr") ?? .zip]
        guard p.runModal() == .OK, let url = p.url else { return }
        importMVR(url)
    }

    func importMVR(_ url: URL) {
        let scene: MVRScene
        do { scene = try MVRImporter.importFile(data: Data(contentsOf: url)) }
        catch { alert("MVR non importato", error.localizedDescription); return }
        for p in scene.profiles.values { library.add(p) }
        persistLibrary()

        let dims = show.layout.dimensions
        let xs = scene.fixtures.map(\.x), ys = scene.fixtures.map(\.y)
        let cx = xs.isEmpty ? 0 : (xs.min()! + xs.max()!) / 2
        let cy = ys.isEmpty ? 0 : (ys.min()! + ys.max()!) / 2
        var added: [PatchedFixture] = []
        var missing: Set<String> = []
        for f in scene.fixtures {
            let profile = scene.profiles[f.gdtfSpec]
                ?? scene.profiles.first { $0.key.lowercased() == f.gdtfSpec.lowercased() }?.value
                ?? library.all.first { $0.source == "gdtf" && f.gdtfSpec.lowercased().contains($0.model.lowercased()) }
            guard let profile else { missing.insert(f.gdtfSpec.isEmpty ? f.name : f.gdtfSpec); continue }
            let mode = profile.mode(named: f.modeName)?.name ?? profile.modes[0].name
            let nx = 0.5 + (f.x - cx) / max(1, dims.width)
            let ny = min(2, max(-0.5, 0.5 - (f.y - cy) / max(1, dims.depth)))
            let high = f.z > dims.deckHeight + 1.5
            added.append(PatchedFixture(name: f.name, profileID: profile.id, modeName: mode, universe: f.universe, address: f.address,
                                        position: StagePosition(x: nx, y: ny), mount: high ? .truss : .floor,
                                        height: f.z > 0.1 ? f.z : nil))
        }
        show.fixtures += added
        var byProfile: [String: [UUID]] = [:]
        for f in added { byProfile[f.profileID, default: []].append(f.id) }
        for (pid, ids) in byProfile.sorted(by: { $0.key < $1.key }) {
            let model = library.profile(id: pid)?.model ?? pid
            show.groups.append(FixtureGroup(name: "MVR · \(model)", fixtureIDs: ids))
        }
        var text = "\(added.count) fari importati con indirizzi e posizioni dal file MVR."
        if !missing.isEmpty { text += "\n\nSenza profilo GDTF (non inclusi nel file): " + missing.sorted().joined(separator: ", ") }
        if !scene.warnings.isEmpty { text += "\n\nAvvisi: " + scene.warnings.joined(separator: "\n") }
        alert("Import MVR completato", text)
    }

    // MARK: - Backup e recupero

    nonisolated static var autosaveURL: URL {
        supportDirectory.appendingPathComponent("Autosave", isDirectory: true).appendingPathComponent("ultimo-show.lightshow")
    }

    nonisolated static var backupDirectory: URL { supportDirectory.appendingPathComponent("Backup", isDirectory: true) }

    func startAutosave() {
        let defaults = UserDefaults.standard
        let cleanExit = defaults.object(forKey: "cleanExit") as? Bool ?? true
        defaults.set(false, forKey: "cleanExit")
        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
            UserDefaults.standard.set(true, forKey: "cleanExit")
        }
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.autosave() }
        }
        RunLoop.main.add(t, forMode: .common)
        autosaveTimer = t
        if !cleanExit && FileManager.default.fileExists(atPath: Self.autosaveURL.path) {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                self?.offerRecovery()
            }
        }
    }

    func autosave() {
        guard isDirty else { return }
        var copy = show
        copy.embedProfiles(from: library)
        do {
            try FileManager.default.createDirectory(at: Self.autosaveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try copy.encoded().write(to: Self.autosaveURL, options: .atomic)
            UserDefaults.standard.set(documentURL?.path, forKey: "autosave.documentPath")
        } catch {
            statusMessage = "Copia automatica non riuscita: \(error.localizedDescription)"
        }
    }

    private func offerRecovery() {
        let a = NSAlert()
        a.messageText = "Lights Haty non è stato chiuso correttamente"
        a.informativeText = "C'è una copia automatica dell'ultimo show (salvata ogni minuto). Vuoi ripristinarla?"
        a.addButton(withTitle: "Ripristina")
        a.addButton(withTitle: "Ignora")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        open(url: Self.autosaveURL)
        if let path = UserDefaults.standard.string(forKey: "autosave.documentPath") {
            documentURL = URL(fileURLWithPath: path)
        } else {
            documentURL = nil
        }
        isDirty = true
        statusMessage = "Show ripristinato dalla copia automatica: salvalo per confermare"
    }

    /// Prima di sovrascrivere un file, ne conserva una copia datata (ultime 30).
    func backupBeforeSave(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let dir = Self.backupDirectory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = url.deletingPathExtension().lastPathComponent + " " + f.string(from: Date()) + "." + Show.fileExtension
        try? fm.copyItem(at: url, to: dir.appendingPathComponent(name))
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) {
            let sorted = files.sorted {
                let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return a > b
            }
            for old in sorted.dropFirst(30) { try? fm.removeItem(at: old) }
        }
    }

    func openBackupFolder() {
        try? FileManager.default.createDirectory(at: Self.backupDirectory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Self.backupDirectory)
    }
}
#endif
