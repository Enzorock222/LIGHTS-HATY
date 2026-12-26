#if os(macOS)
import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import LightsCore
import LightsAudio
import LightsOutput
import LightsOSC

/// Stato che cambia molte volte al secondo (tempo, stati dei fari): separato dal modello
/// principale così che solo le viste interessate vengano ridisegnate.
@MainActor
final class PlaybackState: ObservableObject {
    @Published var time: TimeInterval = 0
    @Published var isPlaying = false
    @Published var states: [UUID: FixtureState] = [:]
    /// Stato delle cue list (cue attiva e avanzamento della dissolvenza), per lista.
    @Published var cueStatus: [UUID: CueRuntimeStatus] = [:]
    /// Ultimo timecode MTC ricevuto.
    @Published var timecodeText = ""
}

struct CueRuntimeStatus: Equatable {
    var currentCueID: UUID?
    var progress: Double
}

enum StageSelection: Equatable {
    case fixture(UUID)
    case prop(UUID)
}

enum StagePreviewMode: String, CaseIterable, Identifiable {
    case threeD, plan, flat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .threeD: return "3D"
        case .plan: return "Pianta"
        case .flat: return "2D"
        }
    }
}

struct SelectedClip: Equatable {
    var trackID: UUID
    var clipID: UUID
}

struct SetlistEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var path: String
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case show, cues, stage, patch, library, audio, remap, outputs, qlab
    var id: String { rawValue }
    var title: String {
        switch self {
        case .show: return "Timeline e palco"
        case .cues: return "Palette e cue list"
        case .stage: return "Stage e location"
        case .patch: return "Patch e gruppi"
        case .library: return "Libreria fari"
        case .audio: return "Audio e auto-programmazione"
        case .remap: return "Rimappatura"
        case .outputs: return "Uscite DMX"
        case .qlab: return "QLab / OSC e scaletta"
        }
    }
    var icon: String {
        switch self {
        case .show: return "timeline.selection"
        case .cues: return "list.number"
        case .stage: return "theatermasks"
        case .patch: return "square.grid.3x2"
        case .library: return "books.vertical"
        case .audio: return "waveform"
        case .remap: return "arrow.triangle.swap"
        case .outputs: return "cable.connector"
        case .qlab: return "list.bullet.rectangle"
        }
    }
}

@MainActor
final class AppModel: ObservableObject {
    // MARK: Documento
    @Published var show = Show() { didSet { isDirty = true } }
    @Published var documentURL: URL?
    @Published var isDirty = false
    @Published var libraryVersion = 0
    let library = FixtureLibrary()

    // MARK: Editor
    @Published var sidebar: SidebarItem? = .show
    @Published var selectedClip: SelectedClip?
    @Published var selectedTrackID: UUID?
    @Published var pixelsPerSecond: Double = 40
    @Published var snapToBeat = true

    // MARK: Stage
    @Published var stageSelection: StageSelection?
    @Published var cameraPreset: CameraPreset = .audience
    @Published var cameraToken = 0
    @Published var stagePreviewMode: StagePreviewMode = .threeD

    // MARK: Audio
    @Published var analysis: AudioAnalysis?
    @Published var isAnalyzing = false
    @Published var autoOptions = AutoProgrammer.Options()
    @Published var playAudioLocally = true {
        didSet {
            player?.volume = playAudioLocally ? 1 : 0
            for p in songPlayers.values { p.volume = playAudioLocally ? 1 : 0 }
        }
    }
    var player: AVAudioPlayer?

    // MARK: Brani (più brani sulla timeline)
    @Published var selectedSongID: UUID? { didSet { if selectedSongID != oldValue { songSelectionChanged() } } }
    /// Intermezzo acceso in questo momento (look fisso tra due brani).
    @Published var activeIntermission: IntermissionLook?
    var intermissionStart: Date?
    var intermissionFrom: [UUID: FixtureState] = [:]
    var songPlayers: [UUID: AVAudioPlayer] = [:]
    var activeSongPlayerID: UUID?
    var lastSongID: UUID?
    var songAnalyses: [UUID: AudioAnalysis] = [:]
    /// Brano a cui appartiene `analysis` (forma d'onda e programmazione automatica).
    @Published var analysisSongID: UUID?

    // MARK: Uscite
    @Published var outputConfigs: [OutputConfig] = [] { didSet { saveSettings() } }
    @Published var outputErrors: [String] = []
    @Published var blackout = false
    @Published var master: Double = 1
    let engine = DMXOutputEngine()
    @Published var lastUniverses: [Int: DMXUniverse] = [:]

    // MARK: OSC / QLab
    @Published var oscEnabled = false
    @Published var oscPort: Int = 7700 { didSet { saveSettings() } }
    @Published var oscLog: [String] = []
    @Published var oscError: String?
    @Published var qlabHost = "127.0.0.1" { didSet { saveSettings(); restartFollowIfNeeded(oldValue != qlabHost) } }
    @Published var qlabPasscode = "" { didSet { saveSettings(); restartFollowIfNeeded(oldValue != qlabPasscode) } }
    @Published var setlist: [SetlistEntry] = [] { didSet { saveSettings() } }
    let oscServer = OSCServer()

    // MARK: Segui QLab
    @Published var followQLab = false
    @Published var followStatus = "Spento"
    @Published var followOK = false
    @Published var followCueName = ""
    var follower: QLabFollower?
    var followedCueID: String?
    var followedSongID: UUID?
    var lastElapsedRequest = Date.distantPast

    @Published var statusMessage = "Pronto"

    // MARK: Palette e cue list
    var cueEngine = CueEngine()
    let appClock = Date()
    @Published var selectedCueListID: UUID?
    @Published var selectedCueID: UUID?
    @Published var selectedPaletteID: UUID?
    @Published var selectedEntryID: UUID?

    // MARK: Timecode MTC
    @Published var mtcEnabled = false
    @Published var mtcSourceName = "" { didSet { saveSettings() } }
    @Published var mtcStatus = "Spento"
    @Published var mtcSources: [String] = []
    var mtcInput: MIDITimecodeInput?
    var lastMTC: Date?
    var mtcDriving = false

    // MARK: Backup
    var autosaveTimer: Timer?

    let playback = PlaybackState()
    private var timer: Timer?
    var clockStart: Date?
    var clockStartTime: TimeInterval = 0
    private let renderer = DMXRenderer()
    private var loadingSettings = false
    private var uiTick = 0
    private var keyMonitor: Any?

    init() {
        library.loadUserProfiles(from: Self.fixturesDirectory)
        loadSettings()
        if outputConfigs.isEmpty { outputConfigs = [OutputConfig(kind: .artNet, enabled: false)] }
        show = Self.demoShow(library: library)
        isDirty = false
        applyOutputs()
        engine.start()
        let t = Timer(timeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        oscServer.onMessage = { [weak self] msg, from in
            Task { @MainActor in self?.handleOSC(msg, from: from) }
        }
        oscServer.onUnrecognized = { [weak self] preview, from in
            Task { @MainActor in self?.log("← \(from)  pacchetto non OSC ricevuto (\(preview)): controlla che in QLab il patch sia di tipo \"OSC Message\"") }
        }
        if oscEnabled { startOSC() }
        if mtcEnabled { startMTC() }
        if followQLab { startFollowQLab() }
        startAutosave()
        // Barra spaziatrice = play/pausa, tranne quando si sta scrivendo in un campo di testo.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard e.keyCode == 49, e.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty else { return e }
            if NSApp.keyWindow?.firstResponder is NSText { return e }
            Task { @MainActor in self?.togglePlay() }
            return nil
        }
    }

    // MARK: - Percorsi e impostazioni

    nonisolated static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("LightsHaty", isDirectory: true)
    }
    nonisolated static var fixturesDirectory: URL { supportDirectory.appendingPathComponent("Fixtures", isDirectory: true) }

    private struct Settings: Codable {
        var outputs: [OutputConfig]
        var oscEnabled: Bool
        var oscPort: Int
        var qlabHost: String
        var qlabPasscode: String
        var setlist: [SetlistEntry]
        var mtcEnabled: Bool?
        var mtcSourceName: String?
        var followQLab: Bool?
    }

    func saveSettings() {
        guard !loadingSettings else { return }
        let s = Settings(outputs: outputConfigs, oscEnabled: oscEnabled, oscPort: oscPort, qlabHost: qlabHost,
                         qlabPasscode: qlabPasscode, setlist: setlist, mtcEnabled: mtcEnabled, mtcSourceName: mtcSourceName,
                         followQLab: followQLab)
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: "settings.v1") }
    }

    private func loadSettings() {
        guard let d = UserDefaults.standard.data(forKey: "settings.v1"),
              let s = try? JSONDecoder().decode(Settings.self, from: d) else { return }
        loadingSettings = true
        outputConfigs = s.outputs
        oscEnabled = s.oscEnabled
        oscPort = s.oscPort
        qlabHost = s.qlabHost
        qlabPasscode = s.qlabPasscode
        setlist = s.setlist
        mtcEnabled = s.mtcEnabled ?? false
        mtcSourceName = s.mtcSourceName ?? ""
        followQLab = s.followQLab ?? false
        loadingSettings = false
    }

    func persistLibrary() {
        try? library.saveUserProfiles(to: Self.fixturesDirectory)
        libraryVersion += 1
    }

    // MARK: - Motore di riproduzione

    private func tick() {
        if playback.isPlaying {
            let previous = playback.time
            var t: TimeInterval
            if let pair = activeSongPlayer(), pair.player.isPlaying {
                t = pair.song.start + pair.player.currentTime
                clockStart = Date()
                clockStartTime = t
            } else if show.songList.isEmpty, let p = player, p.isPlaying {
                t = p.currentTime
            } else if let start = clockStart {
                t = clockStartTime + Date().timeIntervalSince(start)
            } else {
                t = playback.time
            }
            if let song = show.song(at: previous), t >= song.end {
                // Fine del brano: ci si ferma e si accende l'intermezzo finché QLab non avvia il successivo.
                playback.time = song.end
                pause()
                startIntermission(song.intermission, after: song)
                t = song.end
            } else if t >= show.duration {
                t = show.duration
                pause()
            }
            playback.time = t
            if playback.isPlaying { syncSongAudio() }
        }
        var states = ShowEvaluator.evaluate(show, at: playback.time, blackout: false, library: library)
        if !show.cueListList.isEmpty {
            let now = engineNow
            cueEngine.tick(show: show, now: now)
            let needsContext = show.cueListList.contains { l in l.cues.contains { c in c.entries.contains { $0.effect?.kind == .pixel } } }
            states = cueEngine.apply(to: states, show: show, now: now,
                                     contexts: needsContext ? ShowEvaluator.effectContexts(show, library: library) : [:])
            if uiTick % 4 == 0 { publishCueStatus(now: now) }
        }
        states = applyIntermission(to: states)
        if blackout { for k in states.keys { states[k] = .off } }
        if master < 1 { for k in states.keys { states[k]?.intensity *= master } }
        playback.states = states
        checkTimecodeTimeout()
        let universes = renderer.render(show: show, states: states, library: library, time: playback.time)
        engine.update(universes)
        uiTick += 1
        if uiTick % 8 == 0 { lastUniverses = universes }
    }

    func play(from time: TimeInterval? = nil) {
        clearIntermission()
        if let time { seek(time) }
        if playback.time >= show.duration { seek(0) }
        if show.songList.isEmpty, let p = player {
            p.currentTime = playback.time
            p.volume = playAudioLocally ? 1 : 0
            p.play()
        }
        clockStart = Date()
        clockStartTime = playback.time
        playback.isPlaying = true
        syncSongAudio(force: true)
    }

    func pause() {
        player?.pause()
        stopSongAudio()
        playback.isPlaying = false
        clockStart = nil
    }

    func stop() {
        pause()
        clearIntermission()
        seek(0)
    }

    func togglePlay() { playback.isPlaying ? pause() : play() }

    func seek(_ t: TimeInterval) {
        let t = min(max(0, t), show.duration)
        playback.time = t
        player?.currentTime = t
        clockStart = playback.isPlaying ? Date() : nil
        clockStartTime = t
        if playback.isPlaying { syncSongAudio(force: true) }
    }

    func goNextCue() {
        let next = show.cues.map(\.time).sorted().first { $0 > playback.time + 0.05 }
        if let next { seek(next) }
        if !playback.isPlaying { play() }
    }

    func jump(toCue name: String) {
        let cues = show.cues.sorted { $0.time < $1.time }
        if let n = Int(name), n >= 1, n <= cues.count { seek(cues[n - 1].time); return }
        if let c = cues.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame })
            ?? cues.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
            seek(c.time)
        }
    }

    // MARK: - Documento

    func markDirty() { isDirty = true }

    func newShow() {
        stop()
        show = Show()
        cueEngine.reset()
        documentURL = nil
        analysis = nil
        player = nil
        selectedClip = nil
        resetSongs()
        isDirty = false
    }

    nonisolated static var showType: UTType { UTType(filenameExtension: Show.fileExtension) ?? .json }

    func openShowPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [Self.showType, .json]
        p.canChooseDirectories = false
        guard p.runModal() == .OK, let url = p.url else { return }
        open(url: url)
    }

    func open(url: URL) {
        do {
            let s = try Show.decode(Data(contentsOf: url))
            stop()
            // I profili incorporati permettono di aprire lo show anche dove la libreria non li ha.
            for p in s.embeddedProfiles where library.profile(id: p.id) == nil { library.add(p) }
            libraryVersion += 1
            show = s
            cueEngine.reset()
            documentURL = url
            analysis = nil
            player = nil
            resetSongs()
            if let path = s.audioFilePath { loadAudio(url: URL(fileURLWithPath: path), analyze: false) }
            for song in s.songList { analyzeSong(song, mergeBeats: false) }
            isDirty = false
            statusMessage = "Aperto \(url.lastPathComponent)"
        } catch {
            alert("Impossibile aprire lo show", error.localizedDescription)
        }
    }

    func save() {
        if let url = documentURL { write(to: url) } else { saveAs() }
    }

    func saveAs() {
        let p = NSSavePanel()
        p.allowedContentTypes = [Self.showType]
        p.nameFieldStringValue = show.name + "." + Show.fileExtension
        guard p.runModal() == .OK, let url = p.url else { return }
        write(to: url)
    }

    private func write(to url: URL) {
        show.embedProfiles(from: library)
        backupBeforeSave(url)
        do {
            try show.encoded().write(to: url, options: .atomic)
            documentURL = url
            isDirty = false
            statusMessage = "Salvato \(url.lastPathComponent)"
        } catch {
            alert("Salvataggio non riuscito", error.localizedDescription)
        }
    }

    func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }

    // MARK: - Audio

    func importAudioPanel() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.audio]
        guard p.runModal() == .OK, let url = p.url else { return }
        loadAudio(url: url, analyze: true)
    }

    func loadAudio(url: URL, analyze: Bool) {
        do {
            let p = try AVAudioPlayer(contentsOf: url)
            p.prepareToPlay()
            player = p
            show.audioFilePath = url.path
            if show.duration < p.duration || analyze { show.duration = p.duration }
            markDirty()
        } catch {
            alert("Audio non leggibile", error.localizedDescription)
            return
        }
        isAnalyzing = true
        statusMessage = "Analisi di \(url.lastPathComponent)…"
        Task.detached(priority: .userInitiated) {
            let result = Self.analyzeFile(url)
            await MainActor.run {
                self.isAnalyzing = false
                guard let result else { self.statusMessage = "Analisi non riuscita"; return }
                self.analysis = result
                if analyze {
                    self.show.beatGrid = result.beatGrid
                    self.show.duration = result.duration
                }
                self.statusMessage = String(format: "Analisi completata: %.1f BPM, %d sezioni", result.bpm, result.sections.count)
            }
        }
    }

    nonisolated static func analyzeFile(_ url: URL) -> AudioAnalysis? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let format = file.processingFormat
        let frames = AVAudioFrameCount(file.length)
        guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        do { try file.read(into: buf) } catch { return nil }
        guard let data = buf.floatChannelData else { return nil }
        let n = Int(buf.frameLength), ch = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: n)
        for c in 0..<ch {
            let p = data[c]
            for i in 0..<n { mono[i] += p[i] }
        }
        if ch > 1 { let k = 1 / Float(ch); for i in 0..<n { mono[i] *= k } }
        return AudioAnalyzer().analyze(samples: mono, sampleRate: format.sampleRate)
    }

    func runAutoProgram() {
        guard let a = analysis else { return }
        if show.fixtures.isEmpty {
            alert("Nessun faro nello show", "Aggiungi prima i fari dalla sezione Patch: la programmazione automatica li assegna per ruolo (teste mobili, colore, dimmer, strobo).")
            return
        }
        if !show.songList.isEmpty {
            guard let song = show.song(analysisSongID) else {
                alert("Scegli un brano", "Nella timeline clicca il brano da programmare (deve avere il suo file audio), poi torna qui.")
                return
            }
            show = AutoProgrammer().generate(show: show, analysis: a, library: library, options: autoOptions, into: song)
            selectedClip = nil
            markDirty()
            statusMessage = "Programmazione automatica creata per \"\(song.name)\""
            sidebar = .show
            return
        }
        show = AutoProgrammer().generate(show: show, analysis: a, library: library, options: autoOptions)
        selectedClip = nil
        markDirty()
        statusMessage = "Programmazione automatica creata: \(show.tracks.count) tracce"
        sidebar = .show
    }

    // MARK: - Modifica timeline

    func addTrack(groupID: UUID?) {
        let name = show.group(groupID)?.name ?? "Tutti i fari"
        let t = Track(name: name, groupID: groupID)
        show.tracks.append(t)
        selectedTrackID = t.id
        markDirty()
    }

    func addClip(kind: EffectKind, trackID: UUID? = nil) {
        guard let tid = trackID ?? selectedTrackID ?? show.tracks.first?.id,
              let ti = show.tracks.firstIndex(where: { $0.id == tid }) else {
            addTrack(groupID: nil)
            addClip(kind: kind)
            return
        }
        let bar = show.beatGrid.beatDuration * 4
        var start = playback.time
        if snapToBeat { start = snap(start) }
        let clip = Clip(start: start, duration: bar * 2, effect: Effect(kind: kind, color: .cyan, color2: .magenta))
        show.tracks[ti].clips.append(clip)
        selectedClip = SelectedClip(trackID: tid, clipID: clip.id)
        markDirty()
    }

    func snap(_ t: TimeInterval) -> TimeInterval {
        let g = show.beatGrid
        return g.time(ofBeat: g.beatPosition(at: t).rounded())
    }

    func clipBinding(_ sel: SelectedClip) -> Binding<Clip>? {
        guard let ti = show.tracks.firstIndex(where: { $0.id == sel.trackID }),
              show.tracks[ti].clips.contains(where: { $0.id == sel.clipID }) else { return nil }
        return Binding(
            get: { [weak self] in
                guard let self, let t = self.show.tracks.first(where: { $0.id == sel.trackID }),
                      let c = t.clips.first(where: { $0.id == sel.clipID }) else {
                    return Clip(start: 0, duration: 1, effect: Effect(kind: .staticLook))
                }
                return c
            },
            set: { [weak self] new in
                guard let self, let ti = self.show.tracks.firstIndex(where: { $0.id == sel.trackID }),
                      let ci = self.show.tracks[ti].clips.firstIndex(where: { $0.id == sel.clipID }) else { return }
                self.show.tracks[ti].clips[ci] = new
                self.markDirty()
            })
    }

    func deleteSelectedClip() {
        guard let sel = selectedClip, let ti = show.tracks.firstIndex(where: { $0.id == sel.trackID }) else { return }
        show.tracks[ti].clips.removeAll { $0.id == sel.clipID }
        selectedClip = nil
        markDirty()
    }

    func duplicateSelectedClip() {
        guard let sel = selectedClip, let ti = show.tracks.firstIndex(where: { $0.id == sel.trackID }),
              let c = show.tracks[ti].clips.first(where: { $0.id == sel.clipID }) else { return }
        var copy = c
        copy.id = UUID()
        copy.start = c.end
        show.tracks[ti].clips.append(copy)
        selectedClip = SelectedClip(trackID: sel.trackID, clipID: copy.id)
        markDirty()
    }

    func moveClip(_ sel: SelectedClip, to start: TimeInterval) {
        guard let ti = show.tracks.firstIndex(where: { $0.id == sel.trackID }),
              let ci = show.tracks[ti].clips.firstIndex(where: { $0.id == sel.clipID }) else { return }
        var s = max(0, start)
        if snapToBeat { s = snap(s) }
        show.tracks[ti].clips[ci].start = s
        markDirty()
    }

    func addCueAtPlayhead() {
        show.cues.append(CueMarker(name: "Cue \(show.cues.count + 1)", time: playback.time))
        show.cues.sort { $0.time < $1.time }
        markDirty()
    }

    // MARK: - Stage

    func setVenue(_ v: VenueKind) {
        var l = show.layout
        l.venue = v
        l.dimensions = v.defaultDimensions
        show.layout = l
        cameraToken += 1
    }

    func updateDimensions(_ change: (inout StageDimensions) -> Void) {
        var l = show.layout
        var d = l.dimensions
        change(&d)
        l.dimensions = StageDimensions(width: d.width, depth: d.depth, deckHeight: d.deckHeight, trussHeight: d.trussHeight)
        show.layout = l
    }

    func addProp(_ kind: PropKind) {
        var l = show.layout
        let n = l.props.filter { $0.kind == kind }.count
        let xs = [0.5, 0.35, 0.65, 0.2, 0.8, 0.5, 0.1, 0.9]
        let depth: Double
        switch kind.category {
        case .musicians: depth = 0.6
        case .instruments: depth = 0.45
        case .audio: depth = kind == .monitorWedge ? 0.9 : 0.95
        case .stage: depth = 0.08
        }
        let name = n == 0 ? kind.displayName : "\(kind.displayName) \(n + 1)"
        let prop = StageProp(kind: kind, name: name, position: StagePosition(x: xs[n % xs.count], y: depth),
                             rotation: kind == .monitorWedge ? 180 : 0)
        l.props.append(prop)
        show.layout = l
        stageSelection = .prop(prop.id)
    }

    func applyBandTemplate() {
        let band = StageLayout.band(venue: show.layout.venue)
        var l = show.layout
        l.props += band.props
        show.layout = l
    }

    func addLight(_ preset: LightPreset) {
        guard let profile = library.profile(id: preset.profileID) else { return }
        let mode = profile.mode(named: preset.modeName) ?? profile.modes[0]
        let sameRow = show.fixtures.filter { abs($0.position.y - preset.suggestedDepth) < 0.08 }.count
        let xs = [0.5, 0.3, 0.7, 0.15, 0.85, 0.4, 0.6, 0.05, 0.95, 0.22, 0.78]
        var universe = 1
        var addr = Patcher.nextFreeAddress(in: show.fixtures, universe: universe, footprint: mode.footprint, library: library)
        while addr == nil && universe < 64 {
            universe += 1
            addr = Patcher.nextFreeAddress(in: show.fixtures, universe: universe, footprint: mode.footprint, library: library)
        }
        let count = show.fixtures.filter { $0.name.hasPrefix(preset.name) }.count
        let f = PatchedFixture(name: "\(preset.name) \(count + 1)", profileID: profile.id, modeName: mode.name,
                               universe: universe, address: addr ?? 1,
                               position: StagePosition(x: xs[sameRow % xs.count], y: preset.suggestedDepth),
                               shape: preset.shape, mount: preset.mount, aim: preset.aim)
        show.fixtures.append(f)
        if let gi = show.groups.firstIndex(where: { $0.name == preset.name }) {
            show.groups[gi].fixtureIDs.append(f.id)
        } else {
            show.groups.append(FixtureGroup(name: preset.name, fixtureIDs: [f.id]))
        }
        show.embedProfiles(from: library)
        stageSelection = .fixture(f.id)
    }

    func deleteStageSelection() {
        switch stageSelection {
        case .fixture(let id): removeFixtures([id])
        case .prop(let id):
            var l = show.layout
            l.props.removeAll { $0.id == id }
            show.layout = l
        case .none: break
        }
        stageSelection = nil
    }

    func duplicateStageSelection() {
        switch stageSelection {
        case .prop(let id):
            var l = show.layout
            guard var p = l.props.first(where: { $0.id == id }) else { return }
            p.id = UUID()
            p.position.x = min(1.2, p.position.x + 0.08)
            l.props.append(p)
            show.layout = l
            stageSelection = .prop(p.id)
        case .fixture(let id):
            guard var f = show.fixtures.first(where: { $0.id == id }),
                  let mode = library.profile(id: f.profileID)?.mode(named: f.modeName) else { return }
            f.id = UUID()
            f.position.x = min(1.3, f.position.x + 0.08)
            f.name += " copia"
            f.address = Patcher.nextFreeAddress(in: show.fixtures, universe: f.universe, footprint: mode.footprint, library: library) ?? f.address
            show.fixtures.append(f)
            for g in show.groups.indices where show.groups[g].fixtureIDs.contains(id) { show.groups[g].fixtureIDs.append(f.id) }
            stageSelection = .fixture(f.id)
        case .none: break
        }
    }

    // MARK: - Patch

    func addFixtures(profile: FixtureProfile, modeName: String, count: Int, universe: Int, namePrefix: String) {
        let fp = profile.mode(named: modeName)?.footprint ?? 1
        var newIDs: [UUID] = []
        for i in 0..<count {
            var u = universe
            var addr = Patcher.nextFreeAddress(in: show.fixtures, universe: u, footprint: fp, library: library)
            while addr == nil && u < universe + 64 {
                u += 1
                addr = Patcher.nextFreeAddress(in: show.fixtures, universe: u, footprint: fp, library: library)
            }
            let x = count == 1 ? 0.5 : 0.1 + 0.8 * Double(i) / Double(count - 1)
            let y = profile.modes.first.map { $0.capabilities.hasPanTilt } == true ? 0.25 : 0.7
            let f = PatchedFixture(name: "\(namePrefix) \(i + 1)", profileID: profile.id, modeName: modeName,
                                   universe: u, address: addr ?? 1, position: StagePosition(x: x, y: y))
            show.fixtures.append(f)
            newIDs.append(f.id)
        }
        if count > 1 { show.groups.append(FixtureGroup(name: namePrefix, fixtureIDs: newIDs)) }
        show.embedProfiles(from: library)
        markDirty()
    }

    func removeFixtures(_ ids: Set<UUID>) {
        show.fixtures.removeAll { ids.contains($0.id) }
        for g in show.groups.indices { show.groups[g].fixtureIDs.removeAll { ids.contains($0) } }
        markDirty()
    }

    func autoPatchAll() {
        Patcher.autoPatch(&show.fixtures, library: library)
        markDirty()
    }

    // MARK: - Uscite

    func applyOutputs() {
        outputErrors = engine.configure(outputConfigs)
    }

    // MARK: - OSC

    func startOSC() {
        do {
            try oscServer.start(port: UInt16(clamping: oscPort))
            oscEnabled = true
            oscError = nil
            if let w = oscServer.tcpWarning {
                log("In ascolto OSC sulla porta \(oscPort) (solo UDP). \(w)")
            } else {
                log("In ascolto OSC sulla porta \(oscPort) (UDP e TCP, anche da \"localhost\")")
            }
            verifyOSCReception()
        } catch {
            oscEnabled = false
            oscError = error.localizedDescription
            log("✗ Ricezione OSC non avviata: \(error.localizedDescription)")
        }
        saveSettings()
    }

    /// Autotest: Lights Haty manda un messaggio a se stesso. Se non arriva, un altro programma
    /// sta ricevendo i messaggi su quella porta: lo si cerca e lo si scrive nel registro.
    func verifyOSCReception() {
        let server = oscServer
        let port = oscPort
        Task.detached(priority: .utility) {
            let ok = server.selfTest(timeout: 1.5)
            let culprit = ok ? "" : AppModel.processesUsing(port: port)
            await MainActor.run {
                if ok {
                    self.oscError = nil
                    self.log("✓ Autotest ricezione OK: Lights Haty riceve i messaggi sulla porta \(port)")
                } else {
                    let who = culprit.isEmpty ? "un altro programma" : culprit
                    let msg = "La porta \(port) è aperta ma i messaggi li riceve \(who). Chiudi quel programma oppure scegli qui un'altra porta (es. 9000), premi Avvia e scrivi la stessa porta nel patch di QLab."
                    self.oscError = msg
                    self.log("✗ Autotest ricezione fallito: \(msg)")
                }
            }
        }
    }

    /// Programmi che usano una porta (tramite lsof), escluso Lights Haty.
    nonisolated static func processesUsing(port: Int) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        p.arguments = ["-nP", "-iUDP:\(port)", "-iTCP:\(port)"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return "" }
        p.waitUntilExit()
        let text = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let me = ProcessInfo.processInfo.processIdentifier
        var names: [String] = []
        for line in text.split(separator: "\n").dropFirst() {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            guard cols.count > 1, let pid = Int32(cols[1]), pid != me else { continue }
            let name = String(cols[0]).replacingOccurrences(of: "\\x20", with: " ")
            let label = "\"\(name)\" (pid \(pid))"
            if !names.contains(label) { names.append(label) }
        }
        return names.joined(separator: ", ")
    }

    func stopOSC() {
        oscServer.stop()
        oscEnabled = false
        saveSettings()
        log("OSC fermato")
    }

    func log(_ s: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        oscLog.insert("\(f.string(from: Date()))  \(s)", at: 0)
        if oscLog.count > 200 { oscLog.removeLast(oscLog.count - 200) }
    }

    func handleOSC(_ m: OSCMessage, from: String) {
        guard let cmd = ShowCommand.parse(m) else {
            log("← \(from)  \(m)  (ignorato: indirizzo non riconosciuto. I comandi iniziano con /haty/, es. /haty/play)")
            return
        }
        log("← \(from)  \(m)")
        execute(cmd)
    }

    func execute(_ cmd: ShowCommand) {
        switch cmd {
        case .play(let name):
            if let name, !name.isEmpty, handleSongCommand(name) { return }
            if let name, !name.isEmpty, name.localizedCaseInsensitiveCompare(show.name) != .orderedSame {
                if let e = setlist.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                    open(url: URL(fileURLWithPath: e.path))
                } else {
                    log("Show \"\(name)\" non trovato in scaletta")
                    return
                }
            }
            play(from: 0)
        case .resume: play()
        case .pause: pause()
        case .stop: stop()
        case .go: goNextCue()
        case .seek(let t): seek(t)
        case .cue(let n): jump(toCue: n)
        case .blackout(let b): blackout = b
        case .sync(let t):
            // QLab comunica il tempo trascorso: si corregge solo se lo scarto è percepibile.
            if !playback.isPlaying { play(from: t) }
            else if abs(playback.time - t) > 0.04 { seek(t) }
        case .masterIntensity(let v): master = min(1, max(0, v))
        case .listGo(let name): withList(name) { cueGo($0) }
        case .listBack(let name): withList(name) { cueBack($0) }
        case .listRelease(let name): withList(name) { cueRelease($0) }
        case .listJump(let name, let n): withList(name) { cueJump($0, number: n) }
        case .releaseAll: releaseAllCues()
        }
    }

    func sendToQLab(_ build: (QLabClient) throws -> Void) {
        do {
            let c = try QLabClient(host: qlabHost, passcode: qlabPasscode)
            try c.connect()
            try build(c)
            log("→ QLab \(qlabHost): inviato")
        } catch {
            log("→ QLab errore: \(error.localizedDescription)")
        }
    }

    // MARK: - Show dimostrativo

    static func demoShow(library: FixtureLibrary) -> Show {
        var s = Show(name: "Demo", duration: 64, bpm: 124)
        for i in 0..<6 {
            s.fixtures.append(PatchedFixture(name: "PAR \(i + 1)", profileID: BuiltinFixtures.rgbwPar.id, modeName: "8ch",
                                             position: StagePosition(x: 0.1 + 0.16 * Double(i), y: 0.92)))
        }
        for i in 0..<4 {
            s.fixtures.append(PatchedFixture(name: "Spot \(i + 1)", profileID: BuiltinFixtures.movingHeadSpot.id, modeName: "16ch",
                                             position: StagePosition(x: 0.2 + 0.2 * Double(i), y: 0.25)))
        }
        Patcher.autoPatch(&s.fixtures, library: library)
        let pars = FixtureGroup(name: "PAR", fixtureIDs: Array(s.fixtures.prefix(6).map(\.id)))
        let spots = FixtureGroup(name: "Spot", fixtureIDs: Array(s.fixtures.suffix(4).map(\.id)))
        s.groups = [pars, spots]
        let bar = s.beatGrid.beatDuration * 4
        s.tracks = [
            Track(name: "PAR", groupID: pars.id, clips: [
                Clip(start: 0, duration: bar * 4, fadeIn: bar, effect: Effect(kind: .breathe, color: .blue, periodBeats: 8, spread: 0.5, amplitude: 0.4)),
                Clip(start: bar * 4, duration: bar * 4, effect: Effect(kind: .chase, color: .cyan, periodBeats: 1)),
                Clip(start: bar * 8, duration: bar * 8, effect: Effect(kind: .alternate, color: .magenta, color2: .cyan, periodBeats: 1)),
                Clip(start: bar * 16, duration: bar * 8, fadeOut: bar, effect: Effect(kind: .rainbow, periodBeats: 16, spread: 1)),
            ]),
            Track(name: "Spot · luce", groupID: spots.id, clips: [
                Clip(start: bar * 4, duration: bar * 12, fadeIn: bar, effect: Effect(kind: .pulse, color: .white, periodBeats: 2)),
                Clip(start: bar * 16, duration: bar * 8, effect: Effect(kind: .staticLook, color: .orange)),
            ]),
            Track(name: "Spot · movimento", groupID: spots.id, clips: [
                Clip(start: 0, duration: bar * 8, effect: Effect(kind: .sweep, periodBeats: 8, spread: 0.5, amplitude: 0.2)),
                Clip(start: bar * 8, duration: bar * 16, effect: Effect(kind: .circle, periodBeats: 4, spread: 0.25, amplitude: 0.25)),
            ]),
        ]
        s.stage = StageLayout.band(venue: .club)
        s.cues = [CueMarker(name: "Intro", time: 0), CueMarker(name: "Strofa", time: bar * 4),
                  CueMarker(name: "Ritornello", time: bar * 8), CueMarker(name: "Finale", time: bar * 16)]
        s.embedProfiles(from: library)
        return s
    }
}
#endif
