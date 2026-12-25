import Foundation

/// Posizione sul palco nella vista 2D (0...1 su entrambi gli assi; y=0 fondo palco).
public struct StagePosition: Codable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

/// Un faro "logico" dello show: ha un nome, un profilo e un indirizzo DMX.
/// Lo show programma i fari logici: cambiando profilo/indirizzo (rimappatura) la programmazione resta valida.
public struct PatchedFixture: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var profileID: String
    public var modeName: String
    /// Universo DMX (da 1).
    public var universe: Int
    /// Indirizzo di partenza (1...512).
    public var address: Int
    /// Posizione in pianta, normalizzata sul palco: x 0 = sinistra, 1 = destra (vista dal pubblico);
    /// y 0 = fondo palco, 1 = bordo del palco, > 1 = zona pubblico (es. americana FOH).
    public var position: StagePosition
    /// Forma 3D (nil = dedotta dal profilo).
    public var shape: FixtureShape?
    /// Montaggio (nil = americana).
    public var mount: FixtureMount?
    /// Altezza in metri dal pavimento della sala (nil = automatica secondo il montaggio).
    public var height: Double?
    /// Puntamento di base (nil = automatico secondo il tipo di faro).
    public var aim: FixtureAim?

    public init(id: UUID = UUID(), name: String, profileID: String, modeName: String,
                universe: Int = 1, address: Int = 1, position: StagePosition = .init(x: 0.5, y: 0.5),
                shape: FixtureShape? = nil, mount: FixtureMount? = nil, height: Double? = nil, aim: FixtureAim? = nil) {
        self.id = id
        self.name = name
        self.profileID = profileID
        self.modeName = modeName
        self.universe = universe
        self.address = address
        self.position = position
        self.shape = shape
        self.mount = mount
        self.height = height
        self.aim = aim
    }
}

public struct FixtureGroup: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// Ordine significativo: chase e "spread" seguono quest'ordine.
    public var fixtureIDs: [UUID]

    public init(id: UUID = UUID(), name: String, fixtureIDs: [UUID]) {
        self.id = id
        self.name = name
        self.fixtureIDs = fixtureIDs
    }
}

/// Un blocco sulla timeline: un effetto applicato per un intervallo di tempo.
public struct Clip: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var start: TimeInterval
    public var duration: TimeInterval
    public var fadeIn: TimeInterval
    public var fadeOut: TimeInterval
    public var effect: Effect

    public init(id: UUID = UUID(), start: TimeInterval, duration: TimeInterval,
                fadeIn: TimeInterval = 0, fadeOut: TimeInterval = 0, effect: Effect) {
        self.id = id
        self.start = start
        self.duration = max(0.01, duration)
        self.fadeIn = fadeIn
        self.fadeOut = fadeOut
        self.effect = effect
    }

    public var end: TimeInterval { start + duration }

    public func contains(_ t: TimeInterval) -> Bool { t >= start && t < end }

    /// Peso 0...1 dovuto alle dissolvenze in entrata/uscita.
    public func weight(at t: TimeInterval) -> Double {
        guard contains(t) else { return 0 }
        var w = 1.0
        if fadeIn > 0 { w = min(w, (t - start) / fadeIn) }
        if fadeOut > 0 { w = min(w, (end - t) / fadeOut) }
        return w.clamped01
    }
}

/// Una traccia della timeline: agisce su un gruppo di fari (o su tutti).
public struct Track: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// nil = tutti i fari dello show.
    public var groupID: UUID?
    public var clips: [Clip]
    public var muted: Bool

    public init(id: UUID = UUID(), name: String, groupID: UUID? = nil, clips: [Clip] = [], muted: Bool = false) {
        self.id = id
        self.name = name
        self.groupID = groupID
        self.clips = clips
        self.muted = muted
    }
}

/// Un marcatore con nome sulla timeline, richiamabile da QLab (es. "/haty/cue ritornello").
public struct CueMarker: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var time: TimeInterval
    public init(id: UUID = UUID(), name: String, time: TimeInterval) {
        self.id = id
        self.name = name
        self.time = time
    }
}

/// Griglia ritmica del brano: BPM e posizione dei battiti.
public struct BeatGrid: Codable, Hashable, Sendable {
    public var bpm: Double
    /// Istante del primo battito.
    public var offset: TimeInterval
    /// Battiti rilevati (opzionale): se presenti si seguono esattamente, anche con tempo variabile.
    public var beats: [TimeInterval]
    /// Indici (in `beats`) dei primi battiti di battuta.
    public var downbeatIndices: [Int]
    public var beatsPerBar: Int

    public init(bpm: Double, offset: TimeInterval = 0, beats: [TimeInterval] = [], downbeatIndices: [Int] = [], beatsPerBar: Int = 4) {
        self.bpm = max(1, bpm)
        self.offset = offset
        self.beats = beats
        self.downbeatIndices = downbeatIndices
        self.beatsPerBar = beatsPerBar
    }

    public var beatDuration: TimeInterval { 60 / bpm }

    /// Posizione in battiti (continua) all'istante t. Es. 4.5 = a metà del quinto battito.
    public func beatPosition(at t: TimeInterval) -> Double {
        guard beats.count >= 2 else { return (t - offset) / beatDuration }
        if t <= beats[0] { return (t - beats[0]) / beatDuration }
        if t >= beats[beats.count - 1] {
            return Double(beats.count - 1) + (t - beats[beats.count - 1]) / beatDuration
        }
        // ricerca binaria
        var lo = 0, hi = beats.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if beats[mid] <= t { lo = mid } else { hi = mid }
        }
        let span = beats[hi] - beats[lo]
        return Double(lo) + (span > 0 ? (t - beats[lo]) / span : 0)
    }

    /// Istante del battito n (anche frazionario).
    public func time(ofBeat n: Double) -> TimeInterval {
        guard beats.count >= 2 else { return offset + n * beatDuration }
        if n <= 0 { return beats[0] + n * beatDuration }
        let i = Int(floor(n))
        if i >= beats.count - 1 { return beats[beats.count - 1] + (n - Double(beats.count - 1)) * beatDuration }
        return beats[i] + (beats[i + 1] - beats[i]) * (n - Double(i))
    }

    /// Istanti di tutti i battiti fino a `duration`.
    public func allBeats(until duration: TimeInterval) -> [TimeInterval] {
        if !beats.isEmpty { return beats.filter { $0 <= duration } }
        var out: [TimeInterval] = []
        var t = offset
        while t <= duration { out.append(t); t += beatDuration }
        return out
    }
}

/// Lo show completo: fari, gruppi, timeline, griglia ritmica e riferimento al brano audio.
public struct Show: Codable, Hashable, Sendable {
    public static let fileExtension = "lightshow"
    public static let currentVersion = 1

    public var version: Int
    public var name: String
    public var audioFilePath: String?
    public var duration: TimeInterval
    public var beatGrid: BeatGrid
    public var fixtures: [PatchedFixture]
    public var groups: [FixtureGroup]
    public var tracks: [Track]
    public var cues: [CueMarker]
    /// Profili usati dallo show, copiati nel file così che si apra anche su un altro Mac.
    public var embeddedProfiles: [FixtureProfile]
    /// Location e composizione del palco (facoltativo nei file delle versioni precedenti).
    public var stage: StageLayout?
    /// Palette (look con nome riutilizzabili) e cue list (facoltative nei file precedenti).
    public var palettes: [LookPalette]?
    public var cueLists: [CueList]?
    /// Timecode (in secondi) che corrisponde all'inizio del brano, es. 3600 = 01:00:00:00.
    public var timecodeOffset: Double?
    /// Brani della serata sulla timeline (facoltativo: nei file precedenti lo show è un brano unico).
    public var songs: [SongBlock]?

    /// Layout del palco, con un valore predefinito se il file non lo contiene.
    public var layout: StageLayout {
        get { stage ?? StageLayout() }
        set { stage = newValue }
    }

    public init(name: String = "Nuovo show", duration: TimeInterval = 180, bpm: Double = 120) {
        self.version = Show.currentVersion
        self.name = name
        self.audioFilePath = nil
        self.duration = duration
        self.beatGrid = BeatGrid(bpm: bpm)
        self.fixtures = []
        self.groups = []
        self.tracks = []
        self.cues = []
        self.embeddedProfiles = []
        self.stage = StageLayout()
    }

    public func fixture(_ id: UUID) -> PatchedFixture? { fixtures.first { $0.id == id } }

    public func group(_ id: UUID?) -> FixtureGroup? {
        guard let id else { return nil }
        return groups.first { $0.id == id }
    }

    /// Fari coinvolti da una traccia, nell'ordine del gruppo.
    public func targets(of track: Track) -> [UUID] {
        if let g = group(track.groupID) { return g.fixtureIDs.filter { fixture($0) != nil } }
        return fixtures.map(\.id)
    }

    // MARK: - File

    public func encoded() throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(self)
    }

    public static func decode(_ data: Data) throws -> Show {
        try JSONDecoder().decode(Show.self, from: data)
    }

    /// Copia nello show i profili usati, prendendoli dalla libreria.
    public mutating func embedProfiles(from library: FixtureLibrary) {
        let ids = Set(fixtures.map(\.profileID))
        embeddedProfiles = ids.compactMap { library.profile(id: $0) }.sorted { $0.id < $1.id }
    }
}
