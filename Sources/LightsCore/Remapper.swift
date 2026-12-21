import Foundation

/// Assegnazione automatica degli indirizzi DMX.
public enum Patcher {
    /// Riassegna gli indirizzi in sequenza a partire da (universo, indirizzo), senza sovrapposizioni
    /// e senza spezzare un faro a cavallo di due universi.
    public static func autoPatch(_ fixtures: inout [PatchedFixture], library: FixtureLibrary,
                                 startUniverse: Int = 1, startAddress: Int = 1) {
        var u = startUniverse
        var a = startAddress
        for i in fixtures.indices {
            let fp = footprint(of: fixtures[i], library: library)
            if a + fp - 1 > 512 { u += 1; a = 1 }
            fixtures[i].universe = u
            fixtures[i].address = a
            a += fp
        }
    }

    public static func footprint(of f: PatchedFixture, library: FixtureLibrary) -> Int {
        library.profile(id: f.profileID)?.mode(named: f.modeName)?.footprint ?? 1
    }

    /// Restituisce le coppie di fari che si sovrappongono negli indirizzi.
    public static func conflicts(in fixtures: [PatchedFixture], library: FixtureLibrary) -> [(PatchedFixture, PatchedFixture)] {
        var out: [(PatchedFixture, PatchedFixture)] = []
        for i in fixtures.indices {
            for j in fixtures.indices where j > i && fixtures[i].universe == fixtures[j].universe {
                let a = fixtures[i], b = fixtures[j]
                let aEnd = a.address + footprint(of: a, library: library) - 1
                let bEnd = b.address + footprint(of: b, library: library) - 1
                if a.address <= bEnd && b.address <= aEnd { out.append((a, b)) }
            }
        }
        return out
    }

    /// Primo indirizzo libero in un universo per un faro di `footprint` canali.
    public static func nextFreeAddress(in fixtures: [PatchedFixture], universe: Int, footprint: Int, library: FixtureLibrary) -> Int? {
        var used = [Bool](repeating: false, count: 513)
        for f in fixtures where f.universe == universe {
            let fp = Patcher.footprint(of: f, library: library)
            for c in f.address..<(f.address + fp) where c >= 1 && c <= 512 { used[c] = true }
        }
        var start = 1
        while start + footprint - 1 <= 512 {
            if !(start..<(start + footprint)).contains(where: { used[$0] }) { return start }
            start += 1
        }
        return nil
    }
}

/// Un tipo di faro disponibile nella location (es. "12 × Robe LEDBeam 150 in modo 15ch").
public struct InventoryItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var profileID: String
    public var modeName: String
    public var quantity: Int

    public init(id: UUID = UUID(), profileID: String, modeName: String, quantity: Int) {
        self.id = id
        self.profileID = profileID
        self.modeName = modeName
        self.quantity = quantity
    }
}

/// Esito della rimappatura di un singolo faro.
public struct RemapAssignment: Sendable, Identifiable {
    public var id: UUID { fixtureID }
    public var fixtureID: UUID
    public var fixtureName: String
    public var fromProfileID: String
    public var toProfileID: String?
    public var toModeName: String?
    /// 0...1: quanto il nuovo faro sa riprodurre la programmazione originale.
    public var score: Double
    public var warnings: [String]
}

public struct RemapResult: Sendable {
    public var show: Show
    public var assignments: [RemapAssignment]
    /// Fari dello show originale per cui non c'era hardware disponibile.
    public var unassigned: [RemapAssignment] { assignments.filter { $0.toProfileID == nil } }
}

/// Rimappatura: porta uno show programmato su un parco luci A su un parco luci B.
/// La programmazione è astratta (intensità, colore, posizione...), quindi basta cambiare profili
/// e indirizzi: il renderer DMX si occupa del resto.
public enum Remapper {
    /// Compatibilità tra un faro sorgente e uno di destinazione (0...1) con eventuali avvisi.
    public static func compatibility(from src: FixtureProfile, mode srcMode: FixtureMode,
                                     to dst: FixtureProfile, mode dstMode: FixtureMode) -> (Double, [String]) {
        let a = srcMode.capabilities, b = dstMode.capabilities
        var score = 1.0
        var warnings: [String] = []
        if a.hasPanTilt && !b.hasPanTilt { score -= 0.45; warnings.append("perde il movimento pan/tilt") }
        if !a.hasPanTilt && b.hasPanTilt { score -= 0.15 } // una testa mobile al posto di un PAR va bene ma è "sprecata"
        if a.colorMixing.mixesFreely && !b.colorMixing.mixesFreely {
            if b.colorMixing == .wheel { score -= 0.2; warnings.append("colori approssimati dalla ruota colori") }
            else { score -= 0.35; warnings.append("non riproduce i colori (solo intensità)") }
        } else if a.colorMixing == .wheel && b.colorMixing == .none {
            score -= 0.3; warnings.append("non riproduce i colori")
        }
        if a.hasStrobe && !b.hasStrobe { score -= 0.05; warnings.append("strobo emulato via dimmer") }
        if a.hasZoom && !b.hasZoom { score -= 0.03 }
        if !a.hasIntensity && !b.hasIntensity && b.colorMixing == .none { score -= 0.5 }
        if src.category == dst.category { score += 0.05 }
        return (min(1, max(0, score)), warnings)
    }

    /// Sostituzione "con un click": tutti i fari del profilo `fromID` diventano `toID`.
    public static func replaceProfile(in show: Show, fromID: String, to profile: FixtureProfile, modeName: String? = nil,
                                      library: FixtureLibrary, repatch: Bool = true) -> Show {
        var s = show
        let mode = profile.mode(named: modeName)?.name ?? profile.modes.first?.name ?? ""
        for i in s.fixtures.indices where s.fixtures[i].profileID == fromID {
            s.fixtures[i].profileID = profile.id
            s.fixtures[i].modeName = mode
        }
        if library.profile(id: profile.id) == nil { library.add(profile) }
        if repatch { Patcher.autoPatch(&s.fixtures, library: library) }
        s.embedProfiles(from: library)
        return s
    }

    /// Rimappatura automatica su un inventario: ad ogni faro dello show viene assegnato il faro
    /// disponibile più compatibile. I fari con movimento vengono assegnati per primi.
    public static func remap(show: Show, inventory: [InventoryItem], library: FixtureLibrary,
                             startUniverse: Int = 1) -> RemapResult {
        var remaining = inventory.map { ($0, $0.quantity) }
        var s = show
        var assignments: [RemapAssignment] = []

        // Ordine: prima i fari più "esigenti" (movimento, colore), poi gli altri.
        func demand(_ f: PatchedFixture) -> Int {
            guard let m = library.profile(id: f.profileID)?.mode(named: f.modeName)?.capabilities else { return 0 }
            return (m.hasPanTilt ? 4 : 0) + (m.colorMixing.mixesFreely ? 2 : 0) + (m.hasStrobe ? 1 : 0)
        }
        let order = s.fixtures.indices.sorted { demand(s.fixtures[$0]) > demand(s.fixtures[$1]) }

        for i in order {
            let f = s.fixtures[i]
            guard let srcP = library.profile(id: f.profileID), let srcM = srcP.mode(named: f.modeName) else {
                assignments.append(RemapAssignment(fixtureID: f.id, fixtureName: f.name, fromProfileID: f.profileID,
                                                   toProfileID: nil, toModeName: nil, score: 0, warnings: ["profilo sorgente sconosciuto"]))
                continue
            }
            var best: (idx: Int, score: Double, warnings: [String])?
            for (k, item) in remaining.enumerated() where item.1 > 0 {
                guard let p = library.profile(id: item.0.profileID), let m = p.mode(named: item.0.modeName) else { continue }
                let (sc, w) = compatibility(from: srcP, mode: srcM, to: p, mode: m)
                if best == nil || sc > best!.score { best = (k, sc, w) }
            }
            if let best {
                remaining[best.idx].1 -= 1
                let item = remaining[best.idx].0
                s.fixtures[i].profileID = item.profileID
                s.fixtures[i].modeName = item.modeName
                assignments.append(RemapAssignment(fixtureID: f.id, fixtureName: f.name, fromProfileID: f.profileID,
                                                   toProfileID: item.profileID, toModeName: item.modeName,
                                                   score: best.score, warnings: best.warnings))
            } else {
                assignments.append(RemapAssignment(fixtureID: f.id, fixtureName: f.name, fromProfileID: f.profileID,
                                                   toProfileID: nil, toModeName: nil, score: 0,
                                                   warnings: ["nessun faro disponibile: verrà rimosso"]))
            }
        }

        // I fari senza assegnazione vengono rimossi (anche dai gruppi).
        let removed = Set(assignments.filter { $0.toProfileID == nil }.map(\.fixtureID))
        s.fixtures.removeAll { removed.contains($0.id) }
        for g in s.groups.indices { s.groups[g].fixtureIDs.removeAll { removed.contains($0) } }

        Patcher.autoPatch(&s.fixtures, library: library, startUniverse: startUniverse)
        s.embedProfiles(from: library)
        let byOrder = Dictionary(uniqueKeysWithValues: show.fixtures.enumerated().map { ($1.id, $0) })
        assignments.sort { (byOrder[$0.fixtureID] ?? 0) < (byOrder[$1.fixtureID] ?? 0) }
        return RemapResult(show: s, assignments: assignments)
    }
}
