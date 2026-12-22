import Foundation

/// Un universo DMX: 512 canali.
public typealias DMXUniverse = [UInt8]

/// Traduce gli stati astratti dei fari nei valori DMX reali, in base al profilo di ciascun faro.
/// È qui che avviene la "magia" della rimappatura: lo stesso stato produce canali diversi
/// su hardware diversi (RGB, RGBW, CMY, ruota colori, solo dimmer...).
public struct DMXRenderer: Sendable {
    public init() {}

    /// Restituisce i dati DMX per ogni universo usato (chiave = numero universo, da 1).
    public func render(show: Show, states: [UUID: FixtureState], library: FixtureLibrary, time: TimeInterval) -> [Int: DMXUniverse] {
        var universes: [Int: DMXUniverse] = [:]
        for f in show.fixtures {
            guard let profile = library.profile(id: f.profileID) ?? show.embeddedProfiles.first(where: { $0.id == f.profileID }),
                  let mode = profile.mode(named: f.modeName) else { continue }
            let state = states[f.id] ?? .off
            let values = channelValues(mode: mode, state: state, time: time)
            var u = universes[f.universe] ?? DMXUniverse(repeating: 0, count: 512)
            for (i, v) in values.enumerated() {
                let addr = f.address - 1 + i
                if addr >= 0 && addr < 512 { u[addr] = v }
            }
            universes[f.universe] = u
        }
        return universes
    }

    /// Valori dei canali di un singolo faro.
    public func channelValues(mode: FixtureMode, state: FixtureState, time: TimeInterval) -> [UInt8] {
        let caps = mode.capabilities
        var intensity = state.intensity.clamped01

        // Strobo emulato via intensità se il faro non ha un canale strobo.
        if state.strobe > 0 && !caps.hasStrobe {
            let hz = 2 + state.strobe * 18
            let phase = (time * hz) - floor(time * hz)
            if phase > 0.3 { intensity = 0 }
        }

        // Se non c'è un canale dimmer, il colore porta anche l'intensità.
        let colorScale = caps.hasIntensity ? 1.0 : intensity
        let mix = ColorMixer.mix(state.color.scaled(colorScale), for: mode)
        // Fari a pixel: ogni cella riceve il proprio colore, miscelato sui canali di quella cella.
        var cellMixes: [Int: [ChannelKind: Double]] = [:]
        let cellCount = mode.cellCount
        if cellCount > 0 {
            for c in 0..<cellCount {
                let cellChannels = mode.channels.filter { $0.cell == c }
                let cellMode = FixtureMode(name: "cella", channels: cellChannels)
                cellMixes[c] = ColorMixer.mix(state.cellColor(c).scaled(colorScale), for: cellMode)
            }
        }

        let pan16 = UInt16((state.pan.clamped01 * 65535).rounded())
        let tilt16 = UInt16((state.tilt.clamped01 * 65535).rounded())
        let dim16 = UInt16((intensity * 65535).rounded())

        return mode.channels.map { ch -> UInt8 in
            switch ch.kind {
            case .intensity: return UInt8(dim16 >> 8)
            case .intensityFine: return UInt8(dim16 & 0xFF)
            case .red, .green, .blue, .white, .warmWhite, .coldWhite, .amber, .uv, .lime, .indigo, .cyan, .magenta, .yellow, .colorTemperature:
                if let c = ch.cell, let m = cellMixes[c] { return byte(m[ch.kind] ?? 0) }
                return byte(mix[ch.kind] ?? 0)
            case .colorWheel:
                guard let slots = ch.slots, !slots.isEmpty else { return ch.defaultValue }
                let best = slots.min { ($0.color ?? .white).distance(to: state.color) < ($1.color ?? .white).distance(to: state.color) }
                return best?.dmxValue ?? ch.defaultValue
            case .pan: return UInt8(pan16 >> 8)
            case .panFine: return UInt8(pan16 & 0xFF)
            case .tilt: return UInt8(tilt16 >> 8)
            case .tiltFine: return UInt8(tilt16 & 0xFF)
            case .strobe:
                if state.strobe <= 0 { return ch.strobeOpen ?? 0 }
                let lo = Double(ch.strobeMin ?? 1), hi = Double(ch.strobeMax ?? 255)
                return UInt8(lo + (hi - lo) * state.strobe.clamped01)
            case .shutter:
                let open = ch.strobeOpen ?? 255
                if intensity <= 0 && !caps.hasIntensity { return 0 }
                if state.strobe <= 0 { return open }
                let lo = Double(ch.strobeMin ?? 64), hi = Double(ch.strobeMax ?? 95)
                return UInt8(lo + (hi - lo) * state.strobe.clamped01)
            case .zoom: return byte(state.zoom)
            default: return ch.defaultValue
            }
        }
    }

    private func byte(_ v: Double) -> UInt8 { UInt8((v.clamped01 * 255).rounded()) }
}

/// Conversione di un colore RGB astratto nei canali colore disponibili su un faro.
public enum ColorMixer {
    public static func mix(_ c: RGB, for mode: FixtureMode) -> [ChannelKind: Double] {
        var out: [ChannelKind: Double] = [:]
        let has = Set(mode.channels.map(\.kind))
        var r = c.r, g = c.g, b = c.b

        if has.contains(.red) && has.contains(.green) && has.contains(.blue) {
            // Ambra ≈ (1, 0.75, 0): estrae la componente calda comune a rosso e verde.
            if has.contains(.amber) {
                let a = max(0, min(r, g / 0.75) - b)
                out[.amber] = a
                r -= a; g -= a * 0.75
            }
            // Bianco: componente comune a tutti e tre.
            if has.contains(.white) {
                let w = min(r, g, b)
                out[.white] = w
                r -= w; g -= w; b -= w
            }
            if has.contains(.warmWhite) || has.contains(.coldWhite) {
                let w = min(r, g, b)
                out[.warmWhite] = w * 0.5
                out[.coldWhite] = w * 0.5
                r -= w; g -= w; b -= w
            }
            out[.red] = r; out[.green] = g; out[.blue] = b
            return out
        }

        if has.contains(.cyan) && has.contains(.magenta) && has.contains(.yellow) {
            // sottrattivo: CMY parte da luce bianca
            let maxc = max(c.r, c.g, c.b, 0.0001)
            out[.cyan] = 1 - c.r / maxc
            out[.magenta] = 1 - c.g / maxc
            out[.yellow] = 1 - c.b / maxc
            out[.colorTemperature] = 0
            return out
        }

        // Fari solo bianchi: luminanza + temperatura dedotta dal rapporto rosso/blu.
        let lum = max(c.r, c.g, c.b)
        let warmth = (c.r + 0.0001) / (c.r + c.b + 0.0002)
        if has.contains(.warmWhite) || has.contains(.coldWhite) {
            out[.warmWhite] = lum * warmth
            out[.coldWhite] = lum * (1 - warmth)
        }
        if has.contains(.white) { out[.white] = lum }
        if has.contains(.colorTemperature) { out[.colorTemperature] = 1 - warmth }
        return out
    }
}
