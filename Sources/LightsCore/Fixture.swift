import Foundation

/// Funzione di un singolo canale DMX.
public enum ChannelKind: String, Codable, CaseIterable, Sendable {
    case intensity, intensityFine
    case red, green, blue, white, warmWhite, coldWhite, amber, uv, lime, indigo
    case cyan, magenta, yellow
    case colorTemperature, colorWheel
    case pan, panFine, tilt, tiltFine, panTiltSpeed
    case strobe, shutter
    case gobo, goboRotation, prism, zoom, focus, iris, frost
    case effect, speed, control, generic

    public var displayName: String {
        switch self {
        case .intensity: return "Dimmer"
        case .intensityFine: return "Dimmer fine"
        case .red: return "Rosso"
        case .green: return "Verde"
        case .blue: return "Blu"
        case .white: return "Bianco"
        case .warmWhite: return "Bianco caldo"
        case .coldWhite: return "Bianco freddo"
        case .amber: return "Ambra"
        case .uv: return "UV"
        case .lime: return "Lime"
        case .indigo: return "Indaco"
        case .cyan: return "Ciano"
        case .magenta: return "Magenta"
        case .yellow: return "Giallo"
        case .colorTemperature: return "Temperatura colore"
        case .colorWheel: return "Ruota colori"
        case .pan: return "Pan"
        case .panFine: return "Pan fine"
        case .tilt: return "Tilt"
        case .tiltFine: return "Tilt fine"
        case .panTiltSpeed: return "Velocità P/T"
        case .strobe: return "Strobo"
        case .shutter: return "Shutter"
        case .gobo: return "Gobo"
        case .goboRotation: return "Rotazione gobo"
        case .prism: return "Prisma"
        case .zoom: return "Zoom"
        case .focus: return "Fuoco"
        case .iris: return "Iride"
        case .frost: return "Frost"
        case .effect: return "Effetto"
        case .speed: return "Velocità"
        case .control: return "Controllo"
        case .generic: return "Generico"
        }
    }
}

/// Una posizione su una ruota (colori o gobo).
public struct WheelSlot: Codable, Hashable, Sendable {
    public var dmxValue: UInt8
    public var name: String
    public var color: RGB?

    public init(dmxValue: UInt8, name: String, color: RGB? = nil) {
        self.dmxValue = dmxValue
        self.name = name
        self.color = color
    }
}

/// Definizione di un canale all'interno di un modo DMX.
public struct ChannelDefinition: Codable, Hashable, Sendable {
    public var name: String
    public var kind: ChannelKind
    /// Valore di riposo quando il programma non controlla questo canale.
    public var defaultValue: UInt8
    /// Per ruote colori/gobo.
    public var slots: [WheelSlot]?
    /// Per canali shutter/strobo: valore "aperto", e intervallo strobo lento→veloce.
    public var strobeOpen: UInt8?
    public var strobeMin: UInt8?
    public var strobeMax: UInt8?
    /// Per i fari a pixel (barre, tubi, matrici): indice della cella a cui appartiene il canale (da 0).
    /// nil = canale dell'intero faro.
    public var cell: Int?

    public init(_ name: String, _ kind: ChannelKind, default defaultValue: UInt8 = 0,
                slots: [WheelSlot]? = nil,
                strobeOpen: UInt8? = nil, strobeMin: UInt8? = nil, strobeMax: UInt8? = nil, cell: Int? = nil) {
        self.name = name
        self.kind = kind
        self.defaultValue = defaultValue
        self.slots = slots
        self.strobeOpen = strobeOpen
        self.strobeMin = strobeMin
        self.strobeMax = strobeMax
        self.cell = cell
    }
}

/// Modo DMX di un faro (es. "8 canali", "16 canali").
public struct FixtureMode: Codable, Hashable, Sendable, Identifiable {
    public var name: String
    public var channels: [ChannelDefinition]
    public var id: String { name }
    public var footprint: Int { channels.count }

    public init(name: String, channels: [ChannelDefinition]) {
        self.name = name
        self.channels = channels
    }

    public func has(_ kind: ChannelKind) -> Bool { channels.contains { $0.kind == kind } }

    /// Numero di celle pixel controllabili separatamente (0 = faro a cella unica).
    public var cellCount: Int {
        let cells = channels.compactMap(\.cell)
        return cells.isEmpty ? 0 : (cells.max() ?? 0) + 1
    }

    public var capabilities: FixtureCapabilities { FixtureCapabilities(mode: self) }
}

public enum FixtureCategory: String, Codable, CaseIterable, Sendable {
    case dimmer, par, wash, spot, beam, movingHead, ledBar, strobe, pixel, smartBulb, laser, effect, atmosphere, other

    public var displayName: String {
        switch self {
        case .dimmer: return "Dimmer / Blinder"
        case .par: return "PAR / Color changer"
        case .wash: return "Wash"
        case .spot: return "Spot"
        case .beam: return "Beam"
        case .movingHead: return "Testa mobile"
        case .ledBar: return "Barra LED"
        case .strobe: return "Strobo"
        case .pixel: return "Pixel / Matrice"
        case .smartBulb: return "Lampadina smart"
        case .laser: return "Laser"
        case .effect: return "Effetto"
        case .atmosphere: return "Fumo / Haze"
        case .other: return "Altro"
        }
    }
}

/// Profilo di un modello di faro (marca, modello, modi DMX, caratteristiche fisiche).
public struct FixtureProfile: Codable, Hashable, Sendable, Identifiable {
    /// Identificativo univoco, es. "generic/rgb-par" o "ofl/martin/mac-aura".
    public var id: String
    public var manufacturer: String
    public var model: String
    public var category: FixtureCategory
    public var modes: [FixtureMode]
    /// Escursione fisica in gradi (per tradurre posizioni astratte).
    public var panRange: Double
    public var tiltRange: Double
    /// Origine: "builtin", "ofl", "user".
    public var source: String

    public init(id: String, manufacturer: String, model: String, category: FixtureCategory,
                modes: [FixtureMode], panRange: Double = 540, tiltRange: Double = 270, source: String = "builtin") {
        self.id = id
        self.manufacturer = manufacturer
        self.model = model
        self.category = category
        self.modes = modes
        self.panRange = panRange
        self.tiltRange = tiltRange
        self.source = source
    }

    public var displayName: String { "\(manufacturer) \(model)" }

    public func mode(named name: String?) -> FixtureMode? {
        if let name, let m = modes.first(where: { $0.name == name }) { return m }
        return modes.first
    }
}

/// Come un faro produce colore.
public enum ColorMixing: String, Codable, Sendable, Comparable {
    case none, whiteOnly, wheel, cmy, rgb, rgbw, rgba, rgbwa
    private var rank: Int {
        switch self {
        case .none: return 0
        case .whiteOnly: return 1
        case .wheel: return 2
        case .cmy: return 3
        case .rgb: return 4
        case .rgba, .rgbw: return 5
        case .rgbwa: return 6
        }
    }
    public static func < (a: ColorMixing, b: ColorMixing) -> Bool { a.rank < b.rank }
    public var mixesFreely: Bool { self >= .cmy }
}

/// Riassunto delle capacità di un faro in un dato modo: è la base del rimappaggio.
public struct FixtureCapabilities: Codable, Hashable, Sendable {
    public var hasIntensity: Bool
    public var colorMixing: ColorMixing
    public var hasPanTilt: Bool
    public var hasStrobe: Bool
    public var hasZoom: Bool
    public var hasGobo: Bool
    public var hasFinePosition: Bool

    public init(mode: FixtureMode) {
        let k = Set(mode.channels.map(\.kind))
        hasIntensity = k.contains(.intensity)
        let rgb = k.contains(.red) && k.contains(.green) && k.contains(.blue)
        let w = k.contains(.white) || k.contains(.warmWhite) || k.contains(.coldWhite)
        let a = k.contains(.amber)
        if rgb && w && a { colorMixing = .rgbwa }
        else if rgb && w { colorMixing = .rgbw }
        else if rgb && a { colorMixing = .rgba }
        else if rgb { colorMixing = .rgb }
        else if k.contains(.cyan) && k.contains(.magenta) && k.contains(.yellow) { colorMixing = .cmy }
        else if k.contains(.colorWheel) { colorMixing = .wheel }
        else if w || k.contains(.colorTemperature) { colorMixing = .whiteOnly }
        else { colorMixing = .none }
        hasPanTilt = k.contains(.pan) || k.contains(.tilt)
        hasStrobe = k.contains(.strobe) || k.contains(.shutter)
        hasZoom = k.contains(.zoom)
        hasGobo = k.contains(.gobo)
        hasFinePosition = k.contains(.panFine) || k.contains(.tiltFine)
    }

    public var summary: String {
        var parts: [String] = []
        if hasIntensity { parts.append("Dimmer") }
        switch colorMixing {
        case .none: break
        case .whiteOnly: parts.append("Bianco")
        case .wheel: parts.append("Ruota colori")
        case .cmy: parts.append("CMY")
        case .rgb: parts.append("RGB")
        case .rgbw: parts.append("RGBW")
        case .rgba: parts.append("RGBA")
        case .rgbwa: parts.append("RGBWA")
        }
        if hasPanTilt { parts.append("Pan/Tilt") }
        if hasStrobe { parts.append("Strobo") }
        if hasZoom { parts.append("Zoom") }
        if hasGobo { parts.append("Gobo") }
        return parts.joined(separator: " · ")
    }
}
