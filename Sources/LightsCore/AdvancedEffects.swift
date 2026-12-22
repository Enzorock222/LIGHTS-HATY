import Foundation

// MARK: - Motore "shape" (stile console professionali)

/// Forma d'onda di un effetto shape.
public enum ShapeWave: String, Codable, CaseIterable, Sendable {
    case sine, triangle, square, sawUp, sawDown, pulse, random

    public var displayName: String {
        switch self {
        case .sine: return "Sinusoide"
        case .triangle: return "Triangolo"
        case .square: return "Quadra (on/off)"
        case .sawUp: return "Dente di sega ↑"
        case .sawDown: return "Dente di sega ↓"
        case .pulse: return "Impulso"
        case .random: return "Casuale"
        }
    }
}

/// Attributo su cui agisce lo shape.
public enum ShapeAttribute: String, Codable, CaseIterable, Sendable {
    case intensity, color, pan, tilt, circle, figureEight, zoom

    public var displayName: String {
        switch self {
        case .intensity: return "Intensità"
        case .color: return "Colore (tra colore 1 e 2)"
        case .pan: return "Pan"
        case .tilt: return "Tilt"
        case .circle: return "Cerchio (pan + tilt)"
        case .figureEight: return "Otto (pan + tilt)"
        case .zoom: return "Zoom"
        }
    }

    public var isMovement: Bool { self == .pan || self == .tilt || self == .circle || self == .figureEight }
}

/// Verso di scorrimento dell'effetto lungo i fari.
public enum ShapeDirection: String, Codable, CaseIterable, Sendable {
    case forward, reverse, bounce

    public var displayName: String {
        switch self {
        case .forward: return "Avanti"
        case .reverse: return "Indietro"
        case .bounce: return "Avanti e indietro"
        }
    }
}

/// Effetto parametrico: un'onda applicata a un attributo e distribuita sui fari
/// con fase, ali (wings), gruppi e blocchi, come nei motori effetti delle console.
public struct ShapeEffect: Codable, Hashable, Sendable {
    public var attribute: ShapeAttribute
    public var wave: ShapeWave
    /// Ampiezza dell'onda (0...1).
    public var size: Double
    /// Valore centrale per intensità e zoom (0...1). Per pan/tilt si usa la posizione dell'effetto.
    public var base: Double
    /// Sfasamento distribuito sui fari: 0 = tutti insieme, 1 = un ciclo completo (360°).
    public var phaseSpread: Double
    /// Numero di ali: i fari vengono divisi in parti speculari (1 = nessuna).
    public var wings: Int
    /// Ogni quanti fari il disegno si ripete (1 = mai).
    public var groups: Int
    /// Quanti fari consecutivi hanno la stessa fase.
    public var blocks: Int
    public var direction: ShapeDirection
    /// Per onda quadra: frazione del ciclo "accesa".
    public var duty: Double

    public init(attribute: ShapeAttribute = .intensity, wave: ShapeWave = .sine, size: Double = 1, base: Double = 0.5,
                phaseSpread: Double = 1, wings: Int = 1, groups: Int = 1, blocks: Int = 1,
                direction: ShapeDirection = .forward, duty: Double = 0.5) {
        self.attribute = attribute
        self.wave = wave
        self.size = size
        self.base = base
        self.phaseSpread = phaseSpread
        self.wings = max(1, wings)
        self.groups = max(1, groups)
        self.blocks = max(1, blocks)
        self.direction = direction
        self.duty = duty
    }

    /// Posizione effettiva del faro `index` (su `count`) dopo ali, gruppi, blocchi e verso: (indice, totale).
    public func effectiveIndex(_ index: Int, of count: Int) -> (Int, Int) {
        var i = max(0, index)
        var n = max(1, count)
        if wings > 1 {
            let wingLen = max(1, Int((Double(n) / Double(wings)).rounded(.up)))
            let wing = i / wingLen
            var local = i % wingLen
            if wing % 2 == 1 { local = wingLen - 1 - local }
            i = local
            n = wingLen
        }
        if groups > 1 {
            i = i % groups
            n = min(groups, n)
        }
        if blocks > 1 {
            i = i / blocks
            n = max(1, Int((Double(n) / Double(blocks)).rounded(.up)))
        }
        if direction == .reverse { i = n - 1 - i }
        return (i, n)
    }

    /// Valore dell'onda (0...1) alla fase `p` (0...1).
    public func waveValue(_ p: Double, step: Int, seed: Int) -> Double {
        let p = p - floor(p)
        switch wave {
        case .sine: return 0.5 - 0.5 * cos(2 * .pi * p)
        case .triangle: return 1 - abs(2 * p - 1)
        case .square: return p < duty.clamped01 ? 1 : 0
        case .sawUp: return p
        case .sawDown: return 1 - p
        case .pulse: return exp(-p * 6)
        case .random: return Noise.hash(step &* 131 &+ seed &* 7919)
        }
    }

    /// Contributo dello shape per il faro `index` su `count`.
    public func evaluate(effect e: Effect, beat: Double, index: Int, count: Int) -> PartialState {
        let (i, n) = effectiveIndex(index, of: count)
        let offset = phaseSpread * Double(i) / Double(n)
        var raw = beat / e.periodBeats - offset
        if direction == .bounce {
            let cycle = floor(raw / 2)
            let local = raw - cycle * 2
            raw = local < 1 ? local : 2 - local
        }
        let step = Int(floor(beat / e.periodBeats))
        let v = waveValue(raw, step: step, seed: i)
        let p = raw - floor(raw)
        let swing = size.clamped01
        switch attribute {
        case .intensity:
            let lo = (base - swing / 2).clamped01, hi = (base + swing / 2).clamped01
            return PartialState(intensity: (lo + (hi - lo) * v) * e.intensity, color: e.color)
        case .color:
            return PartialState(intensity: e.intensity, color: e.color.lerp(to: e.color2, v))
        case .pan:
            return PartialState(pan: e.pan + swing * 0.5 * (2 * v - 1))
        case .tilt:
            return PartialState(tilt: e.tilt + swing * 0.5 * (2 * v - 1))
        case .circle:
            let r = swing * 0.5
            return PartialState(pan: e.pan + r * cos(2 * .pi * p), tilt: e.tilt + r * sin(2 * .pi * p))
        case .figureEight:
            let r = swing * 0.5
            return PartialState(pan: e.pan + r * sin(2 * .pi * p), tilt: e.tilt + r * 0.5 * sin(4 * .pi * p))
        case .zoom:
            return PartialState(zoom: (base + swing * (v - 0.5)).clamped01)
        }
    }
}

// MARK: - Pixel mapping

/// Disegno generato dal pixel mapper e proiettato sulla pianta del palco.
public enum PixelPattern: String, Codable, CaseIterable, Sendable {
    case rainbow, gradient, bars, chase, wave, radial, plasma, fire, sparkle

    public var displayName: String {
        switch self {
        case .rainbow: return "Arcobaleno che scorre"
        case .gradient: return "Sfumatura colore 1 → 2"
        case .bars: return "Barre"
        case .chase: return "Linea che corre"
        case .wave: return "Onda"
        case .radial: return "Cerchi dal centro"
        case .plasma: return "Plasma"
        case .fire: return "Fuoco"
        case .sparkle: return "Scintille"
        }
    }
}

/// Parametri del pixel mapping. Il disegno viene calcolato sulla pianta del palco (coordinate
/// normalizzate) e ogni faro, o ogni cella di una barra/tubo, ne prende il colore nel suo punto.
public struct PixelEffect: Codable, Hashable, Sendable {
    public var pattern: PixelPattern
    /// Direzione di scorrimento in gradi (0 = da sinistra a destra, 90 = dal fondo verso il pubblico).
    public var angle: Double
    /// Ripetizioni del disegno sulla larghezza del palco.
    public var scale: Double
    /// Larghezza di barre/linee/scintille (0...1).
    public var width: Double
    /// Lunghezza in metri delle barre e dei tubi a pixel (per distribuire le celle).
    public var cellSpanMeters: Double

    public init(pattern: PixelPattern = .rainbow, angle: Double = 0, scale: Double = 1, width: Double = 0.3,
                cellSpanMeters: Double = 1) {
        self.pattern = pattern
        self.angle = angle
        self.scale = scale
        self.width = width
        self.cellSpanMeters = cellSpanMeters
    }

    /// Colore del disegno nel punto (x, y) della pianta.
    public func color(x: Double, y: Double, phase: Double, time: Double, seed: Int, effect e: Effect) -> RGB {
        let a = angle * .pi / 180
        let u = x * cos(a) + y * sin(a)
        let s = max(0.05, scale)
        switch pattern {
        case .rainbow:
            return .hsv(u * s - phase, 1, 1)
        case .gradient:
            let t = 0.5 + 0.5 * sin(2 * .pi * (u * s - phase))
            return e.color.lerp(to: e.color2, t)
        case .bars:
            let f = frac(u * s - phase)
            return f < width.clamped01 ? e.color : e.color2
        case .chase:
            let d = abs(frac(u * s - phase) - 0.5)
            let w = max(0.02, width.clamped01 / 2)
            return d < w ? e.color : e.color2.scaled(0.15)
        case .wave:
            let t = 0.5 + 0.5 * sin(2 * .pi * (u * s - phase))
            return e.color2.lerp(to: e.color, t).scaled(0.2 + 0.8 * t)
        case .radial:
            let d = hypot(x - 0.5, y - 0.5)
            let t = 0.5 + 0.5 * sin(2 * .pi * (d * s * 2 - phase))
            return e.color2.lerp(to: e.color, t)
        case .plasma:
            let k = 6.0 * s
            let v = sin(x * k + phase * 2 * .pi) + sin(y * k * 0.8 - phase * 2 * .pi)
                + sin((x + y) * k * 0.6 + phase * 4) + sin(hypot(x - 0.5, y - 0.5) * k * 1.5 - phase * 3)
            return .hsv(v / 8 + 0.5, 0.9, 1)
        case .fire:
            let n = Noise.smooth(x * 6 * s, time * 2.5 + Double(seed % 7) * 0.1)
            let flick = 0.55 + 0.45 * n
            return e.color2.lerp(to: e.color, flick).scaled(0.35 + 0.65 * flick)
        case .sparkle:
            let slot = Int(floor(time * 14))
            let r = Noise.hash(slot &* 92821 &+ seed &* 68917)
            return r > 1 - max(0.02, width.clamped01) * 0.4 ? e.color : e.color2.scaled(0.12)
        }
    }

    /// Contributo per un faro con `cells` celle in posizione (x, y). `stageWidth` serve a distribuire le celle.
    public func evaluate(effect e: Effect, beat: Double, time: Double, x: Double, y: Double,
                         cells: Int, stageWidth: Double, seed: Int) -> PartialState {
        let phase = beat / e.periodBeats
        if cells <= 1 {
            let c = color(x: x, y: y, phase: phase, time: time, seed: seed, effect: e)
            return PartialState(intensity: e.intensity, color: c, cells: cells == 1 ? [c] : nil)
        }
        let span = cellSpanMeters / max(1, stageWidth)
        var out: [RGB] = []
        out.reserveCapacity(cells)
        for i in 0..<cells {
            let cx = x + span * (Double(i) / Double(cells - 1) - 0.5)
            out.append(color(x: cx, y: y, phase: phase, time: time, seed: seed &* 97 &+ i, effect: e))
        }
        return PartialState(intensity: e.intensity, color: RGB.average(out), cells: out)
    }

    private func frac(_ v: Double) -> Double { v - floor(v) }
}

// MARK: - Rumore deterministico

/// Generatori pseudo-casuali deterministici: lo stesso show produce sempre lo stesso risultato.
public enum Noise {
    /// Valore 0...1 da un intero.
    public static func hash(_ n: Int) -> Double {
        var x = UInt64(bitPattern: Int64(n)) &* 6364136223846793005 &+ 1442695040888963407
        x ^= x >> 33
        x = x &* 0xff51afd7ed558ccd
        x ^= x >> 29
        return Double(x % 10_000) / 10_000
    }

    /// Rumore 2D continuo (interpolato) 0...1.
    public static func smooth(_ x: Double, _ y: Double) -> Double {
        let xi = Int(floor(x)), yi = Int(floor(y))
        let xf = x - floor(x), yf = y - floor(y)
        func h(_ a: Int, _ b: Int) -> Double { hash(a &* 73856093 ^ b &* 19349663) }
        func s(_ t: Double) -> Double { t * t * (3 - 2 * t) }
        let a = h(xi, yi), b = h(xi + 1, yi), c = h(xi, yi + 1), d = h(xi + 1, yi + 1)
        let u = s(xf), v = s(yf)
        return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v
    }
}

extension RGB {
    /// Media di più colori (nero se l'elenco è vuoto).
    public static func average(_ colors: [RGB]) -> RGB {
        guard !colors.isEmpty else { return .black }
        var r = 0.0, g = 0.0, b = 0.0
        for c in colors { r += c.r; g += c.g; b += c.b }
        let n = Double(colors.count)
        return RGB(r / n, g / n, b / n)
    }
}

/// Informazioni sul faro utili agli effetti che dipendono dalla posizione (pixel mapping).
public struct EffectContext: Sendable {
    public var x: Double
    public var y: Double
    public var cells: Int
    public var stageWidth: Double
    public var seed: Int

    public init(x: Double, y: Double, cells: Int, stageWidth: Double, seed: Int) {
        self.x = x
        self.y = y
        self.cells = cells
        self.stageWidth = stageWidth
        self.seed = seed
    }
}
