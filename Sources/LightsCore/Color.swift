import Foundation

/// Colore astratto in spazio RGB normalizzato (0...1).
/// Lo show viene programmato con colori astratti: è il renderer a tradurli
/// nei canali reali di ogni faro (RGB, RGBW, RGBA, CMY, ruota colori, bianchi...).
public struct RGB: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double

    public init(_ r: Double, _ g: Double, _ b: Double) {
        self.r = r.clamped01
        self.g = g.clamped01
        self.b = b.clamped01
    }

    public static let black = RGB(0, 0, 0)
    public static let white = RGB(1, 1, 1)
    public static let red = RGB(1, 0, 0)
    public static let green = RGB(0, 1, 0)
    public static let blue = RGB(0, 0, 1)
    public static let cyan = RGB(0, 1, 1)
    public static let magenta = RGB(1, 0, 1)
    public static let yellow = RGB(1, 1, 0)
    public static let amber = RGB(1, 0.75, 0)
    public static let orange = RGB(1, 0.5, 0)
    public static let purple = RGB(0.5, 0, 1)
    public static let pink = RGB(1, 0.3, 0.6)
    public static let warmWhite = RGB(1, 0.85, 0.65)
    public static let coldWhite = RGB(0.85, 0.92, 1)

    /// Crea un colore da tonalità/saturazione/valore (tutti 0...1).
    public static func hsv(_ h: Double, _ s: Double, _ v: Double) -> RGB {
        let h = (h - floor(h)) * 6
        let i = Int(h) % 6
        let f = h - floor(h)
        let p = v * (1 - s)
        let q = v * (1 - s * f)
        let t = v * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(v, t, p)
        case 1: return RGB(q, v, p)
        case 2: return RGB(p, v, t)
        case 3: return RGB(p, q, v)
        case 4: return RGB(t, p, v)
        default: return RGB(v, p, q)
        }
    }

    /// Crea un colore da stringa esadecimale "#RRGGBB".
    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }

    public var hex: String {
        String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }

    public func lerp(to other: RGB, _ t: Double) -> RGB {
        let t = t.clamped01
        return RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }

    public func scaled(_ k: Double) -> RGB { RGB(r * k, g * k, b * k) }

    public func distance(to o: RGB) -> Double {
        let dr = r - o.r, dg = g - o.g, db = b - o.b
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    /// Luminanza percepita (0...1).
    public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}

extension Double {
    @inlinable public var clamped01: Double { Swift.min(1, Swift.max(0, self.isNaN ? 0 : self)) }
}

/// Palette di colori pronte per la programmazione automatica e per l'interfaccia.
public enum Palette: String, Codable, CaseIterable, Sendable {
    case fuoco, oceano, neon, tramonto, ghiaccio, arcobaleno, bianco

    public var displayName: String {
        switch self {
        case .fuoco: return "Fuoco"
        case .oceano: return "Oceano"
        case .neon: return "Neon"
        case .tramonto: return "Tramonto"
        case .ghiaccio: return "Ghiaccio"
        case .arcobaleno: return "Arcobaleno"
        case .bianco: return "Bianchi"
        }
    }

    public var colors: [RGB] {
        switch self {
        case .fuoco: return [.red, .orange, .amber, RGB(1, 0.2, 0)]
        case .oceano: return [.blue, .cyan, RGB(0, 0.5, 1), RGB(0.2, 0.9, 0.7)]
        case .neon: return [.magenta, .cyan, RGB(0.6, 1, 0), .pink]
        case .tramonto: return [.orange, .pink, .purple, .amber]
        case .ghiaccio: return [.coldWhite, .cyan, RGB(0.5, 0.7, 1), .white]
        case .arcobaleno: return [.red, .orange, .yellow, .green, .cyan, .blue, .purple]
        case .bianco: return [.white, .warmWhite, .coldWhite]
        }
    }
}
