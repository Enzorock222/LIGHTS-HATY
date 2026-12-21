import Foundation

// MARK: - Location

/// Tipi di location: ognuno ha un ambiente 3D e misure di palco predefinite.
public enum VenueKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case club, theatre, festival, alley, beachKiosk, beachParty, piazza, rooftop, garden, church
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .club: return "Club"
        case .theatre: return "Teatro"
        case .festival: return "Live / Festival"
        case .alley: return "Angolo di un vicolo"
        case .beachKiosk: return "Chiosco sul mare"
        case .beachParty: return "Festa in spiaggia"
        case .piazza: return "Piazza"
        case .rooftop: return "Rooftop"
        case .garden: return "Giardino / matrimonio"
        case .church: return "Chiesa / auditorium"
        }
    }

    public var icon: String {
        switch self {
        case .club: return "music.mic"
        case .theatre: return "theatermasks"
        case .festival: return "music.note.house"
        case .alley: return "building.2"
        case .beachKiosk: return "beach.umbrella"
        case .beachParty: return "sun.horizon"
        case .piazza: return "building.columns"
        case .rooftop: return "building"
        case .garden: return "leaf"
        case .church: return "building.columns.fill"
        }
    }

    public var isOutdoor: Bool {
        switch self {
        case .club, .theatre, .church: return false
        default: return true
        }
    }

    /// Misure tipiche del palco in questa location.
    public var defaultDimensions: StageDimensions {
        switch self {
        case .club: return StageDimensions(width: 8, depth: 5, deckHeight: 0.6, trussHeight: 3.2)
        case .theatre: return StageDimensions(width: 12, depth: 9, deckHeight: 1.0, trussHeight: 6.5)
        case .festival: return StageDimensions(width: 16, depth: 12, deckHeight: 1.8, trussHeight: 9)
        case .alley: return StageDimensions(width: 4, depth: 3, deckHeight: 0, trussHeight: 2.6)
        case .beachKiosk: return StageDimensions(width: 5, depth: 3, deckHeight: 0.3, trussHeight: 2.7)
        case .beachParty: return StageDimensions(width: 8, depth: 5, deckHeight: 0.6, trussHeight: 4)
        case .piazza: return StageDimensions(width: 10, depth: 7, deckHeight: 1.2, trussHeight: 6)
        case .rooftop: return StageDimensions(width: 6, depth: 4, deckHeight: 0.4, trussHeight: 3.5)
        case .garden: return StageDimensions(width: 7, depth: 5, deckHeight: 0.4, trussHeight: 4)
        case .church: return StageDimensions(width: 8, depth: 5, deckHeight: 0.5, trussHeight: 5)
        }
    }
}

/// Misure del palco in metri.
public struct StageDimensions: Codable, Hashable, Sendable {
    /// Larghezza (sinistra–destra).
    public var width: Double
    /// Profondità (fondo–bordo palco).
    public var depth: Double
    /// Altezza del piano del palco da terra.
    public var deckHeight: Double
    /// Altezza dell'americana sopra il piano del palco.
    public var trussHeight: Double

    public init(width: Double, depth: Double, deckHeight: Double, trussHeight: Double) {
        self.width = max(1, width)
        self.depth = max(1, depth)
        self.deckHeight = max(0, deckHeight)
        self.trussHeight = max(1.5, trussHeight)
    }

    /// Altezza dell'americana da terra.
    public var trussElevation: Double { deckHeight + trussHeight }
}

// MARK: - Oggetti sul palco

public enum PropCategory: String, Codable, CaseIterable, Sendable {
    case musicians, instruments, audio, stage
    public var displayName: String {
        switch self {
        case .musicians: return "Musicisti"
        case .instruments: return "Strumenti"
        case .audio: return "Audio"
        case .stage: return "Palco e scenografia"
        }
    }
}

/// Oggetti posizionabili sul palco (libreria di icone 3D).
public enum PropKind: String, Codable, CaseIterable, Sendable, Identifiable {
    // musicisti
    case singer, guitarist, bassist, drummer, keyboardist, pianist, violinist, cellist
    case saxophonist, trumpeter, percussionist, dj, backingVocalist, musician
    // strumenti
    case drumKit, keyboard, grandPiano, uprightPiano, guitarAmp, bassAmp, congas, micStand, guitarStand, harp, doubleBass
    // audio
    case monitorWedge, paSpeaker, subwoofer, lineArray, djBooth, mixingDesk
    // palco
    case riser, ledWall, backdrop, hazer, fan, plant, barCounter

    public var id: String { rawValue }

    public var category: PropCategory {
        switch self {
        case .singer, .guitarist, .bassist, .drummer, .keyboardist, .pianist, .violinist, .cellist,
             .saxophonist, .trumpeter, .percussionist, .dj, .backingVocalist, .musician: return .musicians
        case .drumKit, .keyboard, .grandPiano, .uprightPiano, .guitarAmp, .bassAmp, .congas, .micStand,
             .guitarStand, .harp, .doubleBass: return .instruments
        case .monitorWedge, .paSpeaker, .subwoofer, .lineArray, .djBooth, .mixingDesk: return .audio
        case .riser, .ledWall, .backdrop, .hazer, .fan, .plant, .barCounter: return .stage
        }
    }

    public var displayName: String {
        switch self {
        case .singer: return "Cantante"
        case .guitarist: return "Chitarrista"
        case .bassist: return "Bassista"
        case .drummer: return "Batterista"
        case .keyboardist: return "Tastierista"
        case .pianist: return "Pianista"
        case .violinist: return "Violinista"
        case .cellist: return "Violoncellista"
        case .saxophonist: return "Sassofonista"
        case .trumpeter: return "Trombettista"
        case .percussionist: return "Percussionista"
        case .dj: return "DJ"
        case .backingVocalist: return "Corista"
        case .musician: return "Musicista generico"
        case .drumKit: return "Batteria"
        case .keyboard: return "Tastiera"
        case .grandPiano: return "Pianoforte a coda"
        case .uprightPiano: return "Pianoforte verticale"
        case .guitarAmp: return "Amplificatore chitarra"
        case .bassAmp: return "Amplificatore basso"
        case .congas: return "Congas / percussioni"
        case .micStand: return "Asta microfono"
        case .guitarStand: return "Supporto chitarre"
        case .harp: return "Arpa"
        case .doubleBass: return "Contrabbasso"
        case .monitorWedge: return "Spia (monitor)"
        case .paSpeaker: return "Cassa PA"
        case .subwoofer: return "Subwoofer"
        case .lineArray: return "Line array"
        case .djBooth: return "Console DJ"
        case .mixingDesk: return "Mixer"
        case .riser: return "Pedana (riser)"
        case .ledWall: return "Ledwall"
        case .backdrop: return "Fondale"
        case .hazer: return "Macchina del fumo"
        case .fan: return "Ventilatore"
        case .plant: return "Pianta"
        case .barCounter: return "Bancone bar"
        }
    }

    /// Ingombro in pianta (larghezza × profondità, metri).
    public var footprint: (width: Double, depth: Double) {
        switch self {
        case .singer, .guitarist, .bassist, .violinist, .saxophonist, .trumpeter, .backingVocalist, .musician: return (0.6, 0.5)
        case .drummer, .keyboardist, .pianist, .cellist, .percussionist, .dj: return (0.6, 0.6)
        case .drumKit: return (2.0, 1.8)
        case .keyboard: return (1.4, 0.5)
        case .grandPiano: return (1.5, 2.1)
        case .uprightPiano: return (1.5, 0.6)
        case .guitarAmp: return (0.7, 0.35)
        case .bassAmp: return (0.6, 0.45)
        case .congas: return (1.0, 0.6)
        case .micStand: return (0.4, 0.4)
        case .guitarStand: return (0.6, 0.4)
        case .harp: return (0.8, 1.0)
        case .doubleBass: return (0.7, 0.5)
        case .monitorWedge: return (0.6, 0.5)
        case .paSpeaker: return (0.6, 0.5)
        case .subwoofer: return (0.8, 0.8)
        case .lineArray: return (1.2, 0.8)
        case .djBooth: return (2.0, 0.8)
        case .mixingDesk: return (1.2, 0.8)
        case .riser: return (2.0, 2.0)
        case .ledWall: return (4.0, 0.3)
        case .backdrop: return (8.0, 0.1)
        case .hazer: return (0.5, 0.3)
        case .fan: return (0.5, 0.3)
        case .plant: return (0.6, 0.6)
        case .barCounter: return (3.0, 0.8)
        }
    }

    /// Strumento tenuto in mano dal musicista (per il disegno 3D).
    public var isMusician: Bool { category == .musicians }
}

/// Un oggetto posizionato sul palco.
public struct StageProp: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: PropKind
    public var name: String
    /// Posizione in pianta (stesse coordinate normalizzate dei fari).
    public var position: StagePosition
    /// Rotazione in gradi (0 = rivolto verso il pubblico).
    public var rotation: Double
    /// Colore principale (abiti del musicista, finitura dello strumento).
    public var color: RGB

    public init(id: UUID = UUID(), kind: PropKind, name: String? = nil, position: StagePosition,
                rotation: Double = 0, color: RGB? = nil) {
        self.id = id
        self.kind = kind
        self.name = name ?? kind.displayName
        self.position = position
        self.rotation = rotation
        self.color = color ?? StageProp.defaultColor(for: kind)
    }

    public static func defaultColor(for kind: PropKind) -> RGB {
        switch kind.category {
        case .musicians: return RGB(0.15, 0.15, 0.18)
        case .instruments:
            switch kind {
            case .drumKit: return RGB(0.6, 0.1, 0.1)
            case .grandPiano, .uprightPiano, .keyboard: return RGB(0.05, 0.05, 0.05)
            case .harp, .doubleBass, .congas: return RGB(0.55, 0.32, 0.15)
            default: return RGB(0.12, 0.12, 0.12)
            }
        case .audio: return RGB(0.08, 0.08, 0.08)
        case .stage:
            switch kind {
            case .plant: return RGB(0.15, 0.45, 0.2)
            case .barCounter: return RGB(0.45, 0.28, 0.15)
            default: return RGB(0.1, 0.1, 0.12)
            }
        }
    }
}

/// Location + misure + oggetti sul palco.
public struct StageLayout: Codable, Hashable, Sendable {
    public var venue: VenueKind
    public var dimensions: StageDimensions
    public var props: [StageProp]

    public init(venue: VenueKind = .club, dimensions: StageDimensions? = nil, props: [StageProp] = []) {
        self.venue = venue
        self.dimensions = dimensions ?? venue.defaultDimensions
        self.props = props
    }

    /// Una formazione rock di partenza (voce, chitarra, basso, batteria, tastiera).
    public static func band(venue: VenueKind) -> StageLayout {
        var l = StageLayout(venue: venue)
        l.props = [
            StageProp(kind: .riser, position: .init(x: 0.5, y: 0.22)),
            StageProp(kind: .drumKit, position: .init(x: 0.5, y: 0.22), rotation: 0),
            StageProp(kind: .drummer, position: .init(x: 0.5, y: 0.12), color: RGB(0.2, 0.2, 0.25)),
            StageProp(kind: .singer, position: .init(x: 0.5, y: 0.78), color: RGB(0.55, 0.1, 0.15)),
            StageProp(kind: .micStand, position: .init(x: 0.5, y: 0.85)),
            StageProp(kind: .guitarist, position: .init(x: 0.22, y: 0.6), color: RGB(0.15, 0.2, 0.4)),
            StageProp(kind: .guitarAmp, position: .init(x: 0.18, y: 0.18)),
            StageProp(kind: .bassist, position: .init(x: 0.78, y: 0.6), color: RGB(0.2, 0.35, 0.2)),
            StageProp(kind: .bassAmp, position: .init(x: 0.82, y: 0.18)),
            StageProp(kind: .keyboard, position: .init(x: 0.8, y: 0.42), rotation: -20),
            StageProp(kind: .monitorWedge, position: .init(x: 0.5, y: 0.95), rotation: 180),
            StageProp(kind: .monitorWedge, position: .init(x: 0.22, y: 0.82), rotation: 180),
            StageProp(kind: .monitorWedge, position: .init(x: 0.78, y: 0.82), rotation: 180),
        ]
        return l
    }
}

// MARK: - Forme e montaggio dei fari

/// Forma fisica del faro, per il disegno 2D/3D.
public enum FixtureShape: String, Codable, CaseIterable, Sendable, Identifiable {
    case par, fresnel, profile, movingHead, bar, tube, strobe, blinder, bulb, laser
    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .par: return "PAR (tondo)"
        case .fresnel: return "Fresnel / incandescenza"
        case .profile: return "Sagomatore (profile)"
        case .movingHead: return "Testa mobile"
        case .bar: return "Barra LED"
        case .tube: return "Tubo LED"
        case .strobe: return "Strobo"
        case .blinder: return "Blinder"
        case .bulb: return "Lampadina"
        case .laser: return "Laser"
        }
    }

    /// Apertura del fascio in gradi (0 = nessun fascio visibile, luce diffusa).
    public var beamAngle: Double {
        switch self {
        case .par: return 25
        case .fresnel: return 40
        case .profile: return 18
        case .movingHead: return 16
        case .bar: return 35
        case .tube, .bulb: return 0
        case .strobe: return 0
        case .blinder: return 55
        case .laser: return 1.5
        }
    }

    /// Forma dedotta dal profilo (categoria + canali).
    public static func defaultShape(for profile: FixtureProfile?, mode: FixtureMode?) -> FixtureShape {
        guard let profile else { return .par }
        let caps = mode?.capabilities
        if caps?.hasPanTilt == true { return .movingHead }
        switch profile.category {
        case .movingHead, .spot, .beam: return .movingHead
        case .wash: return .par
        case .ledBar: return .bar
        case .pixel: return .tube
        case .strobe: return .strobe
        case .smartBulb: return .bulb
        case .laser: return .laser
        case .dimmer: return profile.model.lowercased().contains("blinder") ? .blinder : .fresnel
        default: return .par
        }
    }
}

public enum FixtureMount: String, Codable, CaseIterable, Sendable, Identifiable {
    case truss, floor, stand
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .truss: return "Americana (appeso)"
        case .floor: return "A terra / sul palco"
        case .stand: return "Su stativo"
        }
    }
}

/// Puntamento di base: per le teste mobili è la posizione "a riposo" (pan/tilt al centro).
public enum FixtureAim: String, Codable, CaseIterable, Sendable, Identifiable {
    case stageCenter, down, audience, backdrop, up
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .stageCenter: return "Verso il centro del palco"
        case .down: return "Dritto in giù"
        case .audience: return "Verso il pubblico"
        case .backdrop: return "Verso il fondale"
        case .up: return "Verso l'alto"
        }
    }
}

// MARK: - Geometria

/// Vettore 3D in metri. Assi: x = destra, y = alto, z = verso il pubblico (origine al centro del palco, a terra).
public struct Vec3: Hashable, Sendable {
    public var x: Double, y: Double, z: Double
    public init(_ x: Double, _ y: Double, _ z: Double) { self.x = x; self.y = y; self.z = z }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public var length: Double { (x * x + y * y + z * z).squareRoot() }
}

/// Orientamento del fascio: `yaw` attorno all'asse verticale, `tilt` = angolo dalla verticale verso il basso
/// (0 = dritto in giù, π/2 = orizzontale, π = dritto in su). Radianti.
public struct BeamOrientation: Hashable, Sendable {
    public var yaw: Double
    public var tilt: Double
    public init(yaw: Double, tilt: Double) { self.yaw = yaw; self.tilt = tilt }

    /// Direzione del fascio (vettore unitario).
    public var direction: Vec3 {
        // fascio base (0,-1,0); rotazione attorno a X di `tilt` → (0, -cos t, -sin t); poi attorno a Y di `yaw`.
        let y = -cos(tilt)
        let h = -sin(tilt)
        return Vec3(h * sin(yaw), y, h * cos(yaw))
    }

    /// Orientamento che punta nella direzione `d`.
    public static func pointing(_ d: Vec3) -> BeamOrientation {
        let horiz = (d.x * d.x + d.z * d.z).squareRoot()
        let tilt = atan2(horiz, -d.y)
        let yaw = horiz < 1e-9 ? 0 : atan2(-d.x, -d.z)
        return BeamOrientation(yaw: yaw, tilt: tilt)
    }
}

/// Converte le coordinate di pianta in metri e calcola puntamenti.
public struct StageGeometry: Sendable {
    public var dimensions: StageDimensions
    public init(_ d: StageDimensions) { dimensions = d }

    /// Posizione in pianta (metri, y = 0).
    public func planPoint(_ p: StagePosition) -> (x: Double, z: Double) {
        ((p.x - 0.5) * dimensions.width, (p.y - 0.5) * dimensions.depth)
    }

    public func normalized(x: Double, z: Double) -> StagePosition {
        StagePosition(x: x / dimensions.width + 0.5, y: z / dimensions.depth + 0.5)
    }

    /// true se il punto è sopra il piano del palco.
    public func isOnStage(_ p: StagePosition) -> Bool { p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1 }

    /// Altezza del pavimento in quel punto (piano del palco o terra).
    public func floorHeight(at p: StagePosition) -> Double { isOnStage(p) ? dimensions.deckHeight : 0 }

    public func resolvedMount(_ f: PatchedFixture) -> FixtureMount { f.mount ?? .truss }

    /// Posizione 3D del faro (metri).
    public func position(of f: PatchedFixture) -> Vec3 {
        let (x, z) = planPoint(f.position)
        let h: Double
        if let custom = f.height { h = custom }
        else {
            switch resolvedMount(f) {
            case .truss: h = dimensions.trussElevation
            case .floor: h = floorHeight(at: f.position) + 0.15
            case .stand: h = floorHeight(at: f.position) + 2.2
            }
        }
        return Vec3(x, h, z)
    }

    public func resolvedAim(_ f: PatchedFixture, shape: FixtureShape) -> FixtureAim {
        if let a = f.aim { return a }
        switch resolvedMount(f) {
        case .floor: return shape == .movingHead ? .up : .backdrop
        case .stand: return .stageCenter
        case .truss: return .stageCenter
        }
    }

    /// Orientamento di base del fascio.
    public func baseOrientation(of f: PatchedFixture, shape: FixtureShape) -> BeamOrientation {
        let pos = position(of: f)
        let deck = dimensions.deckHeight
        switch resolvedAim(f, shape: shape) {
        case .down: return BeamOrientation(yaw: 0, tilt: 0)
        case .up:
            // quasi verticale, leggermente inclinato verso il pubblico (effetto "festival")
            return BeamOrientation(yaw: .pi, tilt: .pi - 0.3)
        case .stageCenter:
            // punta al centro della zona dei musicisti (1,5 m sopra il palco), alla stessa x del faro
            let target = Vec3(pos.x * 0.6, deck + 1.0, 0)
            return .pointing(target - pos)
        case .audience:
            let target = Vec3(pos.x, 1.5, dimensions.depth / 2 + 6)
            return .pointing(target - pos)
        case .backdrop:
            let target = Vec3(pos.x, deck + dimensions.trussHeight * 0.6, -dimensions.depth / 2)
            return .pointing(target - pos)
        }
    }

    /// Orientamento finale: base + pan/tilt dello stato (solo per le teste mobili).
    public func orientation(of f: PatchedFixture, shape: FixtureShape, profile: FixtureProfile?, state: FixtureState) -> BeamOrientation {
        var o = baseOrientation(of: f, shape: shape)
        if shape == .movingHead {
            let panRange = (profile?.panRange ?? 540) * .pi / 180
            let tiltRange = (profile?.tiltRange ?? 270) * .pi / 180
            o.yaw += (state.pan - 0.5) * panRange
            // per i fari a terra (che puntano in su) il tilt va nel verso opposto
            let sign: Double = o.tilt > .pi / 2 ? -1 : 1
            o.tilt += sign * (state.tilt - 0.5) * tiltRange * 0.5
        }
        return o
    }
}
