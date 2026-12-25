import Foundation
import LightsCore

/// Genera automaticamente una programmazione luci a partire dall'analisi del brano.
/// Il risultato è una normale timeline: si può poi modificare a mano clip per clip.
public struct AutoProgrammer: Sendable {
    public struct Options: Codable, Hashable, Sendable {
        public var palette: Palette = .neon
        /// 0...1: quanto è "aggressivo" lo show (intensità, velocità, accenti).
        public var energy: Double = 0.7
        public var useStrobe = true
        public var useMovement = true
        /// Aggiunge marcatori (cue) all'inizio di ogni sezione.
        public var addCueMarkers = true
        public init() {}
    }

    public static let autoPrefix = "Auto · "

    public init() {}

    /// Ruoli dei fari dedotti dalle capacità del profilo.
    public struct Roles {
        public var movers: [UUID] = []
        public var color: [UUID] = []
        public var dimmers: [UUID] = []
        public var strobes: [UUID] = []
    }

    public func roles(for show: Show, library: FixtureLibrary) -> Roles {
        var r = Roles()
        for f in show.fixtures {
            guard let p = library.profile(id: f.profileID) ?? show.embeddedProfiles.first(where: { $0.id == f.profileID }),
                  let m = p.mode(named: f.modeName) else { continue }
            let c = m.capabilities
            if p.category == .strobe { r.strobes.append(f.id) }
            else if c.hasPanTilt { r.movers.append(f.id) }
            else if c.colorMixing.mixesFreely || c.colorMixing == .wheel { r.color.append(f.id) }
            else { r.dimmers.append(f.id) }
        }
        // ordine spaziale da sinistra a destra: rende i chase leggibili sul palco
        let pos = Dictionary(uniqueKeysWithValues: show.fixtures.map { ($0.id, $0.position.x) })
        let byX: (UUID, UUID) -> Bool = { (pos[$0] ?? 0) < (pos[$1] ?? 0) }
        r.movers.sort(by: byX); r.color.sort(by: byX); r.dimmers.sort(by: byX); r.strobes.sort(by: byX)
        return r
    }

    public func generate(show input: Show, analysis: AudioAnalysis, library: FixtureLibrary, options: Options = Options()) -> Show {
        var show = input
        show.duration = analysis.duration
        show.beatGrid = analysis.beatGrid

        // Rimuove la precedente programmazione automatica.
        show.tracks.removeAll { $0.name.hasPrefix(Self.autoPrefix) }
        show.groups.removeAll { $0.name.hasPrefix(Self.autoPrefix) }
        if options.addCueMarkers { show.cues.removeAll { $0.name.hasPrefix(Self.autoPrefix) } }

        let r = roles(for: show, library: library)
        func makeGroup(_ name: String, _ ids: [UUID]) -> UUID? {
            guard !ids.isEmpty else { return nil }
            let g = FixtureGroup(name: Self.autoPrefix + name, fixtureIDs: ids)
            show.groups.append(g)
            return g.id
        }
        let allID = makeGroup("Tutti", show.fixtures.map(\.id))
        let colorID = makeGroup("Colore", r.color)
        let moversID = makeGroup("Teste mobili", r.movers)
        let dimmerID = makeGroup("Dimmer", r.dimmers)
        let strobeID = makeGroup("Strobo", r.strobes)

        let grid = show.beatGrid
        let beat = grid.beatDuration
        let palette = options.palette.colors
        let e = options.energy.clamped01

        var colorTrack = Track(name: Self.autoPrefix + "Colore", groupID: colorID)
        var moverLight = Track(name: Self.autoPrefix + "Teste mobili · luce", groupID: moversID)
        var moverMove = Track(name: Self.autoPrefix + "Teste mobili · movimento", groupID: moversID)
        var dimTrack = Track(name: Self.autoPrefix + "Dimmer", groupID: dimmerID)
        var accentTrack = Track(name: Self.autoPrefix + "Accenti", groupID: strobeID ?? allID)

        for (i, sec) in analysis.sections.enumerated() {
            let start = sec.start, dur = max(0.1, sec.end - sec.start)
            let c1 = palette[i % palette.count]
            let c2 = palette[(i + 1) % palette.count]
            let fade = min(beat, dur / 4)
            func clip(_ eff: Effect, fadeIn: Double = fade) -> Clip {
                Clip(start: start, duration: dur, fadeIn: fadeIn, fadeOut: min(0.2, dur / 8), effect: eff)
            }
            let previous = i > 0 ? analysis.sections[i - 1].level : .low
            let isDrop = sec.level == .high && previous != .high
            let dropFade = isDrop ? 0 : fade

            switch sec.level {
            case .low:
                colorTrack.clips.append(clip(Effect(kind: .breathe, color: c1, intensity: 0.45 + 0.2 * e, periodBeats: 8, spread: 0.5, amplitude: 0.35)))
                moverLight.clips.append(clip(Effect(kind: .staticLook, color: c2, intensity: 0.4 + 0.2 * e)))
                dimTrack.clips.append(clip(Effect(kind: .staticLook, color: .warmWhite, intensity: 0.25)))
                if options.useMovement {
                    moverMove.clips.append(clip(Effect(kind: .sweep, periodBeats: 16, spread: 0.3, amplitude: 0.12, tilt: 0.55)))
                }
            case .mid:
                if r.color.count >= 3 && i % 2 == 1 {
                    colorTrack.clips.append(clip(Effect(kind: .chase, color: c1, intensity: 0.9, periodBeats: 1)))
                } else {
                    colorTrack.clips.append(clip(Effect(kind: .pulse, color: c1, intensity: 0.7 + 0.3 * e, periodBeats: 1)))
                }
                moverLight.clips.append(clip(Effect(kind: .pulse, color: c2, intensity: 0.8, periodBeats: 2)))
                dimTrack.clips.append(clip(Effect(kind: .pulse, color: .white, intensity: 0.6, periodBeats: 4)))
                if options.useMovement {
                    moverMove.clips.append(clip(Effect(kind: .sweep, periodBeats: 8, spread: 0.5, amplitude: 0.22, tilt: 0.5)))
                }
            case .high:
                let fast = e > 0.6 ? 0.5 : 1
                if i % 2 == 0 {
                    colorTrack.clips.append(clip(Effect(kind: .alternate, color: c1, color2: c2, intensity: 1, periodBeats: 1), fadeIn: dropFade))
                } else {
                    colorTrack.clips.append(clip(Effect(kind: .pulse, color: c1, intensity: 1, periodBeats: fast, spread: 0.5), fadeIn: dropFade))
                }
                moverLight.clips.append(clip(Effect(kind: .pulse, color: c1, intensity: 1, periodBeats: 1), fadeIn: dropFade))
                dimTrack.clips.append(clip(Effect(kind: .pulse, color: .white, intensity: 1, periodBeats: 1), fadeIn: dropFade))
                if options.useMovement {
                    moverMove.clips.append(clip(Effect(kind: .circle, periodBeats: 4, spread: 0.25, amplitude: 0.28 * (0.6 + 0.4 * e), tilt: 0.45), fadeIn: dropFade))
                }
            }

            // Flash bianco sul "drop".
            if isDrop && i > 0 {
                accentTrack.clips.append(Clip(start: start, duration: beat, fadeOut: beat * 0.8,
                                              effect: Effect(kind: .staticLook, color: .white, intensity: 1)))
            }
            if options.addCueMarkers {
                show.cues.append(CueMarker(name: Self.autoPrefix + "Sezione \(i + 1) · \(sec.level.displayName)", time: start))
            }
        }

        // Strobo sugli accenti più forti nelle sezioni ad alta energia.
        if options.useStrobe && e > 0.3 {
            let highSections = analysis.sections.filter { $0.level == .high }
            let minStrength = 0.75 - 0.3 * e
            var last = -10.0
            for a in analysis.accents where a.strength >= minStrength && a.time - last > beat * 2 {
                guard highSections.contains(where: { a.time >= $0.start && a.time < $0.end }) else { continue }
                accentTrack.clips.append(Clip(start: a.time, duration: min(0.25, beat / 2),
                                              effect: Effect(kind: .strobe, color: .white, intensity: 1, rate: 0.9)))
                last = a.time
            }
        }

        for t in [dimTrack, colorTrack, moverLight, moverMove, accentTrack] where t.groupID != nil && !t.clips.isEmpty {
            show.tracks.append(t)
        }
        show.embedProfiles(from: library)
        return show
    }
}

// MARK: - Programmazione automatica di un singolo brano in uno show con più brani

extension AutoProgrammer {
    /// Genera la programmazione automatica solo dentro `song`: le tracce "Auto · …" degli altri brani
    /// e le tracce fatte a mano restano intatte.
    public func generate(show input: Show, analysis: AudioAnalysis, library: FixtureLibrary,
                         options: Options = Options(), into song: SongBlock) -> Show {
        // 1. Programmazione su uno show temporaneo che parte da 0 e dura quanto il brano.
        var temp = input
        temp.songs = nil
        temp.tracks = []
        temp.cues = []
        let gen = generate(show: temp, analysis: analysis, library: library, options: options)

        var out = input
        // 2. Gruppi "Auto · …": si riusano quelli esistenti (stesso nome) per non rompere gli altri brani.
        var groupMap: [UUID: UUID] = [:]
        for g in gen.groups where g.name.hasPrefix(Self.autoPrefix) {
            if let i = out.groups.firstIndex(where: { $0.name == g.name }) {
                out.groups[i].fixtureIDs = g.fixtureIDs
                groupMap[g.id] = out.groups[i].id
            } else {
                out.groups.append(g)
                groupMap[g.id] = g.id
            }
        }
        // 3. Clip spostati nel brano; quelli automatici precedenti dentro il brano vengono sostituiti.
        for t in out.tracks.indices where out.tracks[t].name.hasPrefix(Self.autoPrefix) {
            out.tracks[t].clips.removeAll { song.contains($0.start) }
        }
        for gt in gen.tracks {
            let clips: [Clip] = gt.clips.compactMap { c in
                var c = c
                c.id = UUID()
                c.start += song.start
                guard c.start < song.end else { return nil }
                c.duration = min(c.duration, song.end - c.start)
                return c
            }
            if let i = out.tracks.firstIndex(where: { $0.name == gt.name }) {
                out.tracks[i].clips += clips
            } else {
                var nt = Track(name: gt.name, groupID: gt.groupID.flatMap { groupMap[$0] })
                nt.clips = clips
                out.tracks.append(nt)
            }
        }
        // 4. Marcatori e battiti del brano.
        if options.addCueMarkers {
            out.cues.removeAll { $0.name.hasPrefix(Self.autoPrefix) && song.contains($0.time) }
            out.cues += gen.cues.filter { $0.time < song.duration }.map { CueMarker(name: $0.name, time: $0.time + song.start) }
            out.cues.sort { $0.time < $1.time }
        }
        out.mergeBeats(analysis.beats, bpm: analysis.bpm, into: song)
        return out
    }
}
