import Foundation

/// Look fisso che si accende tra un brano e l'altro (intermezzo).
public struct IntermissionLook: Codable, Hashable, Sendable {
    /// Nome con cui QLab lo richiama, es. `/haty/play "INTERMEZZO"`.
    public var name: String
    public var color: RGB
    public var intensity: Double
    /// Secondi di dissolvenza dal brano all'intermezzo.
    public var fade: Double
    /// Fari coinvolti (nil = tutti). Gli altri restano spenti.
    public var groupID: UUID?

    public init(name: String = "INTERMEZZO", color: RGB = RGB(1, 0.62, 0.3), intensity: Double = 0.3,
                fade: Double = 2, groupID: UUID? = nil) {
        self.name = name
        self.color = color
        self.intensity = intensity
        self.fade = fade
        self.groupID = groupID
    }
}

/// Un brano sulla timeline dello show: ha un nome (lo stesso usato da QLab), una posizione e una durata.
/// Tutti i clip e i marcatori che cadono dentro il brano si spostano con lui.
public struct SongBlock: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var start: TimeInterval
    public var duration: TimeInterval
    /// File audio del brano (per ascoltarlo da Lights Haty e per l'analisi).
    public var audioFilePath: String?
    public var bpm: Double?
    /// Look acceso automaticamente alla fine del brano.
    public var intermission: IntermissionLook

    public init(id: UUID = UUID(), name: String, start: TimeInterval, duration: TimeInterval,
                audioFilePath: String? = nil, bpm: Double? = nil, intermission: IntermissionLook = IntermissionLook()) {
        self.id = id
        self.name = name
        self.start = max(0, start)
        self.duration = max(1, duration)
        self.audioFilePath = audioFilePath
        self.bpm = bpm
        self.intermission = intermission
    }

    public var end: TimeInterval { start + duration }
    public func contains(_ t: TimeInterval) -> Bool { t >= start && t < end }
}

extension Show {
    /// Brani in ordine di tempo.
    public var songList: [SongBlock] {
        get { (songs ?? []).sorted { $0.start < $1.start } }
        set { songs = newValue.isEmpty ? nil : newValue.sorted { $0.start < $1.start } }
    }

    public func song(_ id: UUID?) -> SongBlock? {
        guard let id else { return nil }
        return songs?.first { $0.id == id }
    }

    /// Brano che contiene l'istante t.
    public func song(at t: TimeInterval) -> SongBlock? { songList.last { $0.contains(t) } }

    /// Brano per nome (maiuscole, spazi e accenti ignorati; poi corrispondenza parziale).
    public func song(named name: String) -> SongBlock? {
        let key = Self.matchKey(name)
        guard !key.isEmpty else { return nil }
        let list = songList
        return list.first { Self.matchKey($0.name) == key } ?? list.first { Self.matchKey($0.name).contains(key) }
    }

    public static func matchKey(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Istante in cui un nuovo brano andrebbe messo: subito dopo l'ultimo.
    public var nextSongStart: TimeInterval { songList.last.map { $0.end + 2 } ?? 0 }

    /// Aggiunge un brano e allunga lo show se serve.
    @discardableResult
    public mutating func addSong(_ song: SongBlock) -> SongBlock {
        var list = songs ?? []
        list.append(song)
        songs = list
        extendToFitSongs()
        return song
    }

    /// Sposta un brano portandosi dietro i clip, i marcatori e i battiti che contiene.
    public mutating func moveSong(_ id: UUID, to newStart: TimeInterval) {
        guard var list = songs, let i = list.firstIndex(where: { $0.id == id }) else { return }
        let old = list[i]
        let start = max(0, newStart)
        let delta = start - old.start
        guard abs(delta) > 1e-9 else { return }
        for ti in tracks.indices {
            for ci in tracks[ti].clips.indices where old.contains(tracks[ti].clips[ci].start) {
                tracks[ti].clips[ci].start += delta
            }
        }
        for mi in cues.indices where old.contains(cues[mi].time) { cues[mi].time += delta }
        if !beatGrid.beats.isEmpty {
            beatGrid.beats = beatGrid.beats.map { old.contains($0) ? $0 + delta : $0 }.sorted()
            beatGrid.downbeatIndices = []
        }
        list[i].start = start
        songs = list
        extendToFitSongs()
    }

    /// Cambia inizio e/o durata di un brano senza spostare i clip (come allungare un clip).
    public mutating func resizeSong(_ id: UUID, start: TimeInterval? = nil, duration: TimeInterval? = nil) {
        guard var list = songs, let i = list.firstIndex(where: { $0.id == id }) else { return }
        if let start {
            let end = list[i].end
            list[i].start = min(max(0, start), end - 1)
            list[i].duration = end - list[i].start
        }
        if let duration { list[i].duration = max(1, duration) }
        songs = list
        extendToFitSongs()
    }

    public mutating func removeSong(_ id: UUID) {
        songs?.removeAll { $0.id == id }
        if songs?.isEmpty == true { songs = nil }
    }

    /// Inserisce i battiti di un brano (relativi al suo inizio) nella griglia dello show,
    /// sostituendo quelli che c'erano nel suo intervallo.
    public mutating func mergeBeats(_ relativeBeats: [TimeInterval], bpm: Double, into song: SongBlock) {
        let absolute = relativeBeats.map { $0 + song.start }.filter { $0 < song.end }
        var beats = beatGrid.beats
        if beats.isEmpty, songList.count > 1 {
            // Griglia fissa precedente: la si trasforma in battiti espliciti per non perderla negli altri brani.
            beats = beatGrid.allBeats(until: duration)
        }
        beats.removeAll { song.contains($0) }
        beats += absolute
        beatGrid.beats = beats.sorted()
        beatGrid.downbeatIndices = []
        if songList.count <= 1 { beatGrid.bpm = bpm }
    }

    mutating func extendToFitSongs() {
        if let last = songList.map(\.end).max(), last > duration { duration = last + 5 }
    }

    /// Stato dei fari durante un intermezzo.
    public func intermissionStates(_ look: IntermissionLook) -> [UUID: FixtureState] {
        let ids = Set(group(look.groupID)?.fixtureIDs ?? fixtures.map(\.id))
        var out: [UUID: FixtureState] = [:]
        for f in fixtures {
            out[f.id] = ids.contains(f.id) ? FixtureState(intensity: look.intensity, color: look.color) : .off
        }
        return out
    }
}

/// Divide un clip in due nel punto `t`. Restituisce nil se t non cade dentro il clip.
public func splitClip(_ clip: Clip, at t: TimeInterval) -> (Clip, Clip)? {
    guard t > clip.start + 0.05, t < clip.end - 0.05 else { return nil }
    var a = clip, b = clip
    a.duration = t - clip.start
    a.fadeOut = 0
    b.id = UUID()
    b.start = t
    b.duration = clip.end - t
    b.fadeIn = 0
    // le dissolvenze restano alle estremità originali, ridotte se il pezzo è più corto
    a.fadeIn = min(clip.fadeIn, a.duration)
    b.fadeOut = min(clip.fadeOut, b.duration)
    return (a, b)
}

// MARK: - Seguire QLab

/// Cosa accendere in base ai nomi delle cue di QLab in esecuzione.
public enum SongFollowTarget: Equatable, Sendable {
    /// Il brano e l'indice (nell'elenco ricevuto) della cue che lo ha attivato.
    case song(SongBlock, cueIndex: Int)
    /// Una cue con il nome dell'intermezzo del brano indicato.
    case intermission(SongBlock, cueIndex: Int)
}

extension Show {
    /// Sceglie il brano da seguire tra le cue in esecuzione (prima corrispondenza esatta del nome,
    /// poi un nome che contiene quello del brano; tra più cue vince l'ultima della lista, cioè la più
    /// recente). `lastSongID` serve a scegliere quale intermezzo, se più brani ne hanno lo stesso nome.
    public func followTarget(runningCueNames names: [String], lastSongID: UUID? = nil) -> SongFollowTarget? {
        let songs = songList
        guard !songs.isEmpty else { return nil }
        let keys = names.map(Show.matchKey)
        for (i, k) in keys.enumerated().reversed() where !k.isEmpty {
            if let s = songs.first(where: { Show.matchKey($0.name) == k }) { return .song(s, cueIndex: i) }
        }
        for (i, k) in keys.enumerated().reversed() where !k.isEmpty {
            let withLook = songs.filter { Show.matchKey($0.intermission.name) == k }
            if !withLook.isEmpty {
                return .intermission(withLook.first(where: { $0.id == lastSongID }) ?? withLook[0], cueIndex: i)
            }
        }
        // Nome della cue che contiene il nome del brano (es. "01 MADRE MADRE.wav").
        for (i, k) in keys.enumerated().reversed() where !k.isEmpty {
            if let s = songs.filter({ !Show.matchKey($0.name).isEmpty && k.contains(Show.matchKey($0.name)) })
                .max(by: { $0.name.count < $1.name.count }) {
                return .song(s, cueIndex: i)
            }
        }
        return nil
    }
}
