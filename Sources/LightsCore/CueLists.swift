import Foundation

// MARK: - Valori memorizzati

/// Valori di attributo memorizzati in una palette o in una cue: solo quelli impostati vengono applicati.
public struct AttributeValues: Codable, Hashable, Sendable {
    public var intensity: Double?
    public var color: RGB?
    public var pan: Double?
    public var tilt: Double?
    public var strobe: Double?
    public var zoom: Double?

    public init(intensity: Double? = nil, color: RGB? = nil, pan: Double? = nil, tilt: Double? = nil,
                strobe: Double? = nil, zoom: Double? = nil) {
        self.intensity = intensity
        self.color = color
        self.pan = pan
        self.tilt = tilt
        self.strobe = strobe
        self.zoom = zoom
    }

    public var isEmpty: Bool {
        intensity == nil && color == nil && pan == nil && tilt == nil && strobe == nil && zoom == nil
    }

    /// I valori impostati in `o` sostituiscono quelli presenti.
    public func merged(with o: AttributeValues) -> AttributeValues {
        AttributeValues(intensity: o.intensity ?? intensity, color: o.color ?? color, pan: o.pan ?? pan,
                        tilt: o.tilt ?? tilt, strobe: o.strobe ?? strobe, zoom: o.zoom ?? zoom)
    }

    /// Solo gli attributi che appartengono a un tipo di palette.
    public func filtered(_ kind: PaletteKind) -> AttributeValues {
        switch kind {
        case .intensity: return AttributeValues(intensity: intensity)
        case .color: return AttributeValues(color: color)
        case .position: return AttributeValues(pan: pan, tilt: tilt)
        case .beam: return AttributeValues(strobe: strobe, zoom: zoom)
        case .all: return self
        }
    }

    public var partial: PartialState {
        PartialState(intensity: intensity, color: color, pan: pan, tilt: tilt, strobe: strobe, zoom: zoom)
    }

    /// Valori presi da uno stato completo.
    public init(state s: FixtureState, kind: PaletteKind = .all) {
        self = AttributeValues(intensity: s.intensity, color: s.color, pan: s.pan, tilt: s.tilt,
                               strobe: s.strobe, zoom: s.zoom).filtered(kind)
    }
}

// MARK: - LookPalette

public enum PaletteKind: String, Codable, CaseIterable, Sendable {
    case intensity, color, position, beam, all

    public var displayName: String {
        switch self {
        case .intensity: return "Intensità"
        case .color: return "Colore"
        case .position: return "Posizione"
        case .beam: return "Beam (zoom/strobo)"
        case .all: return "Completa"
        }
    }

    public var icon: String {
        switch self {
        case .intensity: return "sun.max"
        case .color: return "paintpalette"
        case .position: return "scope"
        case .beam: return "light.max"
        case .all: return "square.stack.3d.up"
        }
    }
}

/// Una palette: un "look" con nome riutilizzabile in più cue (es. "Rosso", "Pubblico", "Batterista").
/// Se si modifica la palette, tutte le cue che la usano si aggiornano.
public struct LookPalette: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var kind: PaletteKind
    /// Valori validi per tutti i fari.
    public var values: AttributeValues
    /// Valori specifici per singolo faro (es. posizioni diverse per ogni testa mobile).
    public var perFixture: [UUID: AttributeValues]

    public init(id: UUID = UUID(), name: String, kind: PaletteKind, values: AttributeValues = .init(),
                perFixture: [UUID: AttributeValues] = [:]) {
        self.id = id
        self.name = name
        self.kind = kind
        self.values = values
        self.perFixture = perFixture
    }

    public func values(for fixture: UUID) -> AttributeValues {
        (perFixture[fixture].map { values.merged(with: $0) } ?? values).filtered(kind)
    }
}

// MARK: - Cue

/// A chi si applica una riga di cue.
public enum CueTarget: Codable, Hashable, Sendable {
    case all
    case group(UUID)
    case fixtures([UUID])
}

/// Una riga di una cue: un insieme di fari con valori diretti, palette e, se serve, un effetto.
public struct CueEntry: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var target: CueTarget
    public var paletteIDs: [UUID]
    public var values: AttributeValues
    public var effect: Effect?

    public init(id: UUID = UUID(), target: CueTarget = .all, paletteIDs: [UUID] = [], values: AttributeValues = .init(),
                effect: Effect? = nil) {
        self.id = id
        self.target = target
        self.paletteIDs = paletteIDs
        self.values = values
        self.effect = effect
    }
}

/// Come parte una cue.
public enum CueTrigger: String, Codable, CaseIterable, Sendable {
    /// Con GO (da QLab, dal pulsante o dalla tastiera).
    case manual
    /// Appena la cue precedente ha finito la dissolvenza.
    case follow
    /// Dopo `waitTime` secondi dal GO della cue precedente.
    case wait

    public var displayName: String {
        switch self {
        case .manual: return "Con GO"
        case .follow: return "Dopo la precedente (follow)"
        case .wait: return "Automatica dopo attesa"
        }
    }
}

public struct Cue: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// Numero della cue (anche decimale, es. 2.5 inserita tra 2 e 3).
    public var number: Double
    public var name: String
    public var entries: [CueEntry]
    /// Dissolvenza in secondi.
    public var fadeTime: Double
    /// Ritardo prima della dissolvenza.
    public var delay: Double
    public var trigger: CueTrigger
    /// Per `.wait`: secondi dopo il GO della cue precedente.
    public var waitTime: Double

    public init(id: UUID = UUID(), number: Double, name: String = "", entries: [CueEntry] = [],
                fadeTime: Double = 2, delay: Double = 0, trigger: CueTrigger = .manual, waitTime: Double = 0) {
        self.id = id
        self.number = number
        self.name = name
        self.entries = entries
        self.fadeTime = max(0, fadeTime)
        self.delay = max(0, delay)
        self.trigger = trigger
        self.waitTime = max(0, waitTime)
    }

    public var numberText: String {
        number == floor(number) ? String(Int(number)) : String(format: "%g", number)
    }
}

/// Una lista di cue (come un playback di console), richiamabile con GO da QLab o dall'app.
public struct CueList: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var cues: [Cue]
    /// Tracking: i valori restano finché una cue successiva non li cambia (standard teatrale).
    /// Senza tracking ogni cue contiene solo ciò che è scritto in essa.
    public var tracking: Bool
    /// Dopo l'ultima cue, GO riparte dalla prima.
    public var loop: Bool
    /// Livello della lista (0...1): dosa quanto la lista prevale sulla timeline.
    public var master: Double

    public init(id: UUID = UUID(), name: String, cues: [Cue] = [], tracking: Bool = true, loop: Bool = false,
                master: Double = 1) {
        self.id = id
        self.name = name
        self.cues = cues
        self.tracking = tracking
        self.loop = loop
        self.master = master
    }

    public var sortedCues: [Cue] { cues.sorted { $0.number < $1.number } }

    public var nextNumber: Double { (cues.map(\.number).max() ?? 0).rounded(.down) + 1 }
}

extension Show {
    /// LookPalette dello show (vuoto per i file delle versioni precedenti).
    public var paletteList: [LookPalette] {
        get { palettes ?? [] }
        set { palettes = newValue }
    }

    public var cueListList: [CueList] {
        get { cueLists ?? [] }
        set { cueLists = newValue }
    }

    public func palette(_ id: UUID) -> LookPalette? { palettes?.first { $0.id == id } }

    public func targets(of target: CueTarget) -> [UUID] {
        switch target {
        case .all: return fixtures.map(\.id)
        case .group(let g): return group(g)?.fixtureIDs.filter { fixture($0) != nil } ?? []
        case .fixtures(let ids): return ids.filter { fixture($0) != nil }
        }
    }

    public func targetName(_ target: CueTarget) -> String {
        switch target {
        case .all: return "Tutti i fari"
        case .group(let g): return group(g)?.name ?? "Gruppo eliminato"
        case .fixtures(let ids):
            if ids.count == 1, let f = fixture(ids[0]) { return f.name }
            return "\(ids.count) fari"
        }
    }

    public func cueList(named name: String?) -> CueList? {
        let lists = cueListList
        guard let name, !name.isEmpty else { return lists.first }
        if let n = Int(name), n >= 1, n <= lists.count { return lists[n - 1] }
        return lists.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
            ?? lists.first { $0.name.localizedCaseInsensitiveContains(name) }
    }
}

// MARK: - Riproduzione delle cue

/// Il "look" di un faro calcolato da una cue: valori fissi più un eventuale effetto.
public struct LookEntry: Hashable, Sendable {
    public var values: AttributeValues
    public var effect: Effect?
    public var index: Int
    public var count: Int

    public init(values: AttributeValues = .init(), effect: Effect? = nil, index: Int = 0, count: Int = 1) {
        self.values = values
        self.effect = effect
        self.index = index
        self.count = count
    }
}

public typealias CueLook = [UUID: LookEntry]

/// Stato di riproduzione di una lista.
public struct CueListPlayback: Hashable, Sendable {
    public var listID: UUID
    /// Indice (in `sortedCues`) della cue attiva; nil = lista rilasciata.
    public var currentIndex: Int?
    public var fromLook: CueLook
    public var toLook: CueLook
    public var goTime: TimeInterval
    public var fadeTime: Double
    public var delay: Double

    public func progress(at now: TimeInterval) -> Double {
        let t = now - goTime - delay
        if t <= 0 { return 0 }
        if fadeTime <= 0 { return 1 }
        return min(1, t / fadeTime)
    }

    public func isFading(at now: TimeInterval) -> Bool { progress(at: now) < 1 }
}

/// Motore delle cue list: GO, BACK, salto, rilascio, follow/wait automatici e dissolvenze.
/// Il risultato si sovrappone alla timeline (le liste hanno la precedenza, nell'ordine in cui sono elencate).
public struct CueEngine: Sendable {
    public private(set) var playbacks: [UUID: CueListPlayback] = [:]

    public init() {}

    public func playback(_ listID: UUID) -> CueListPlayback? { playbacks[listID] }

    public func currentCue(of list: CueList) -> Cue? {
        guard let i = playbacks[list.id]?.currentIndex else { return nil }
        let cues = list.sortedCues
        return i < cues.count ? cues[i] : nil
    }

    public func nextCue(of list: CueList) -> Cue? {
        let cues = list.sortedCues
        guard !cues.isEmpty else { return nil }
        guard let i = playbacks[list.id]?.currentIndex else { return cues.first }
        if i + 1 < cues.count { return cues[i + 1] }
        return list.loop ? cues.first : nil
    }

    // MARK: Comandi

    public mutating func go(_ list: CueList, show: Show, now: TimeInterval) {
        let cues = list.sortedCues
        guard !cues.isEmpty else { return }
        var next = 0
        if let i = playbacks[list.id]?.currentIndex {
            next = i + 1
            if next >= cues.count {
                guard list.loop else { return }
                next = 0
            }
        }
        start(list, index: next, show: show, now: now)
    }

    public mutating func back(_ list: CueList, show: Show, now: TimeInterval) {
        guard let i = playbacks[list.id]?.currentIndex, i > 0 else { return }
        start(list, index: i - 1, show: show, now: now, fadeOverride: 0.5)
    }

    /// Salta alla cue con quel numero.
    public mutating func jump(_ list: CueList, number: Double, show: Show, now: TimeInterval) {
        let cues = list.sortedCues
        guard let i = cues.firstIndex(where: { abs($0.number - number) < 0.0001 }) else { return }
        start(list, index: i, show: show, now: now)
    }

    public mutating func release(_ list: CueList, now: TimeInterval, fade: Double = 2) {
        guard let pb = playbacks[list.id] else { return }
        playbacks[list.id] = CueListPlayback(listID: list.id, currentIndex: nil, fromLook: pb.toLook, toLook: [:],
                                             goTime: now, fadeTime: fade, delay: 0)
    }

    public mutating func releaseAll(_ show: Show, now: TimeInterval, fade: Double = 2) {
        for l in show.cueListList { release(l, now: now, fade: fade) }
    }

    public mutating func reset() { playbacks = [:] }

    private mutating func start(_ list: CueList, index: Int, show: Show, now: TimeInterval, fadeOverride: Double? = nil) {
        let cues = list.sortedCues
        let cue = cues[index]
        let from = playbacks[list.id]?.toLook ?? [:]
        let to = Self.look(of: list, upTo: index, show: show)
        playbacks[list.id] = CueListPlayback(listID: list.id, currentIndex: index, fromLook: from, toLook: to,
                                             goTime: now, fadeTime: fadeOverride ?? cue.fadeTime,
                                             delay: fadeOverride == nil ? cue.delay : 0)
    }

    /// Avanza le cue automatiche (follow e wait). Da chiamare a ogni ciclo del motore.
    public mutating func tick(show: Show, now: TimeInterval) {
        for list in show.cueListList {
            guard let pb = playbacks[list.id], let i = pb.currentIndex else { continue }
            let cues = list.sortedCues
            let ni = i + 1 < cues.count ? i + 1 : (list.loop && cues.count > 1 ? 0 : nil)
            guard let ni else { continue }
            let next = cues[ni]
            switch next.trigger {
            case .manual: continue
            case .follow:
                if !pb.isFading(at: now) && now - pb.goTime >= pb.delay + pb.fadeTime { start(list, index: ni, show: show, now: now) }
            case .wait:
                if now - pb.goTime >= next.waitTime { start(list, index: ni, show: show, now: now) }
            }
        }
    }

    // MARK: Calcolo

    /// Look completo della lista alla cue `index` (con tracking accumula le cue precedenti).
    public static func look(of list: CueList, upTo index: Int, show: Show) -> CueLook {
        let cues = list.sortedCues
        guard index >= 0, index < cues.count else { return [:] }
        var look: CueLook = [:]
        let first = list.tracking ? 0 : index
        for c in cues[first...index] {
            for entry in c.entries {
                let targets = show.targets(of: entry.target)
                for (i, fid) in targets.enumerated() {
                    var v = AttributeValues()
                    for pid in entry.paletteIDs {
                        if let p = show.palette(pid) { v = v.merged(with: p.values(for: fid)) }
                    }
                    v = v.merged(with: entry.values)
                    var e = look[fid] ?? LookEntry()
                    e.values = e.values.merged(with: v)
                    if let eff = entry.effect {
                        e.effect = eff
                        e.index = i
                        e.count = targets.count
                    }
                    look[fid] = e
                }
            }
        }
        return look
    }

    /// Applica tutte le liste attive sopra gli stati della timeline.
    public func apply(to base: [UUID: FixtureState], show: Show, now: TimeInterval,
                      contexts: [UUID: EffectContext] = [:]) -> [UUID: FixtureState] {
        var states = base
        let beat = now * show.beatGrid.bpm / 60
        for list in show.cueListList {
            guard let pb = playbacks[list.id] else { continue }
            let w = pb.progress(at: now)
            let master = list.master.clamped01
            let ids = Set(pb.fromLook.keys).union(pb.toLook.keys)
            for fid in ids {
                guard let b = states[fid] else { continue }
                let fromState = Self.state(b, pb.fromLook[fid], beat: beat, now: now, context: contexts[fid])
                let toState = Self.state(b, pb.toLook[fid], beat: beat, now: now, context: contexts[fid])
                let mixed = fromState.lerp(to: toState, w)
                states[fid] = master >= 1 ? mixed : b.lerp(to: mixed, master)
            }
        }
        return states
    }

    static func state(_ base: FixtureState, _ entry: LookEntry?, beat: Double, now: TimeInterval,
                      context: EffectContext?) -> FixtureState {
        guard let entry else { return base }
        var p = entry.values.partial
        if let e = entry.effect {
            let ep = e.evaluate(progress: 0, beat: beat, time: now, index: entry.index, count: entry.count,
                                context: e.kind == .pixel ? context : nil)
            p = p.overlaid(by: ep)
        }
        var s = base
        p.apply(to: &s, weight: 1)
        return s
    }
}
