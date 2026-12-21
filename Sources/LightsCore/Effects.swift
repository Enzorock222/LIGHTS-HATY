import Foundation

/// Stato astratto di un faro in un istante: indipendente dall'hardware.
public struct FixtureState: Codable, Hashable, Sendable {
    public var intensity: Double
    public var color: RGB
    /// 0...1 sull'escursione del faro; 0.5 = centro.
    public var pan: Double
    public var tilt: Double
    /// 0 = spento, 0...1 = velocità strobo.
    public var strobe: Double
    public var zoom: Double

    public init(intensity: Double = 0, color: RGB = .white, pan: Double = 0.5, tilt: Double = 0.5,
                strobe: Double = 0, zoom: Double = 0.5) {
        self.intensity = intensity
        self.color = color
        self.pan = pan
        self.tilt = tilt
        self.strobe = strobe
        self.zoom = zoom
    }

    public static let off = FixtureState()

    /// Colore effettivamente emesso (colore × intensità): utile per la visualizzazione.
    public var emitted: RGB { color.scaled(intensity) }
}

/// Contributo parziale di un effetto: solo gli attributi impostati vengono applicati.
public struct PartialState: Sendable {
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

    /// Applica sopra uno stato esistente con peso `w` (dissolvenze).
    public func apply(to s: inout FixtureState, weight w: Double) {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * w }
        if let v = intensity { s.intensity = mix(s.intensity, v).clamped01 }
        if let v = color { s.color = s.color.lerp(to: v, w) }
        if let v = pan { s.pan = mix(s.pan, v).clamped01 }
        if let v = tilt { s.tilt = mix(s.tilt, v).clamped01 }
        if let v = strobe { s.strobe = w >= 0.5 ? v.clamped01 : s.strobe }
        if let v = zoom { s.zoom = mix(s.zoom, v).clamped01 }
    }
}

public enum EffectKind: String, Codable, CaseIterable, Sendable {
    case staticLook, fade, pulse, chase, alternate, rainbow, strobe, sweep, circle, breathe, flicker, position

    public var displayName: String {
        switch self {
        case .staticLook: return "Colore fisso"
        case .fade: return "Dissolvenza colore"
        case .pulse: return "Pulse sul beat"
        case .chase: return "Chase"
        case .alternate: return "Alternato pari/dispari"
        case .rainbow: return "Arcobaleno"
        case .strobe: return "Strobo"
        case .sweep: return "Sweep (movimento)"
        case .circle: return "Cerchio (movimento)"
        case .breathe: return "Respiro"
        case .flicker: return "Flicker"
        case .position: return "Posizione fissa"
        }
    }

    /// true se l'effetto agisce sul movimento e non su intensità/colore.
    public var isMovement: Bool { self == .sweep || self == .circle || self == .position }
}

/// Parametri di un effetto. Tutti i tempi musicali sono espressi in battiti.
public struct Effect: Codable, Hashable, Sendable {
    public var kind: EffectKind
    public var color: RGB
    public var color2: RGB
    public var intensity: Double
    /// Periodo dell'effetto in battiti (1 = ogni battito, 4 = ogni battuta in 4/4).
    public var periodBeats: Double
    /// Sfasamento tra fari successivi (0 = tutti insieme, 1 = distribuiti sull'intero periodo).
    public var spread: Double
    /// Ampiezza movimento (0...0.5) o profondità della modulazione.
    public var amplitude: Double
    public var pan: Double
    public var tilt: Double
    /// Velocità strobo 0...1.
    public var rate: Double

    public init(kind: EffectKind, color: RGB = .white, color2: RGB = .blue, intensity: Double = 1,
                periodBeats: Double = 1, spread: Double = 0, amplitude: Double = 0.25,
                pan: Double = 0.5, tilt: Double = 0.5, rate: Double = 0.7) {
        self.kind = kind
        self.color = color
        self.color2 = color2
        self.intensity = intensity
        self.periodBeats = max(0.0625, periodBeats)
        self.spread = spread
        self.amplitude = amplitude
        self.pan = pan
        self.tilt = tilt
        self.rate = rate
    }

    /// Calcola il contributo dell'effetto per il faro `index` su `count`.
    /// - Parameters:
    ///   - progress: avanzamento nel clip 0...1.
    ///   - beat: posizione in battiti nel brano.
    ///   - time: tempo assoluto in secondi.
    public func evaluate(progress: Double, beat: Double, time: TimeInterval, index: Int, count: Int) -> PartialState {
        let n = max(1, count)
        let offset = spread * Double(index) / Double(n)
        let phaseRaw = beat / periodBeats - offset
        let phase = phaseRaw - floor(phaseRaw)
        switch kind {
        case .staticLook:
            return PartialState(intensity: intensity, color: color)
        case .fade:
            return PartialState(intensity: intensity, color: color.lerp(to: color2, progress))
        case .pulse:
            // attacco istantaneo, decadimento esponenziale
            let env = exp(-phase * 5)
            return PartialState(intensity: intensity * env, color: color)
        case .chase:
            let step = Int(floor(beat / periodBeats))
            let active = ((step % n) + n) % n
            return PartialState(intensity: index == active ? intensity : 0, color: color)
        case .alternate:
            let step = Int(floor(beat / periodBeats))
            let on = (index + step) % 2 == 0
            return PartialState(intensity: intensity, color: on ? color : color2)
        case .rainbow:
            return PartialState(intensity: intensity, color: .hsv(phase, 1, 1))
        case .strobe:
            return PartialState(intensity: intensity, color: color, strobe: rate)
        case .sweep:
            let a = sin(2 * .pi * phase)
            return PartialState(pan: pan + amplitude * a, tilt: tilt + amplitude * 0.4 * cos(4 * .pi * phase))
        case .circle:
            return PartialState(pan: pan + amplitude * cos(2 * .pi * phase), tilt: tilt + amplitude * sin(2 * .pi * phase))
        case .position:
            return PartialState(pan: pan, tilt: tilt)
        case .breathe:
            let v = 0.5 - 0.5 * cos(2 * .pi * phase)
            return PartialState(intensity: intensity * (1 - amplitude * 2 * (1 - v)).clamped01, color: color)
        case .flicker:
            // pseudo-casuale deterministico (stesso risultato a ogni riproduzione)
            let slot = Int(floor(time * 20)) &* 31 &+ index &* 7919
            var x = UInt64(bitPattern: Int64(slot)) &* 6364136223846793005 &+ 1442695040888963407
            x ^= x >> 33
            let r = Double(x % 1000) / 1000
            return PartialState(intensity: intensity * (0.3 + 0.7 * r), color: color)
        }
    }
}

/// Calcola lo stato di ogni faro a un dato istante dello show.
public enum ShowEvaluator {
    public static func evaluate(_ show: Show, at time: TimeInterval, blackout: Bool = false) -> [UUID: FixtureState] {
        var states: [UUID: FixtureState] = [:]
        for f in show.fixtures { states[f.id] = .off }
        if blackout { return states }
        let beat = show.beatGrid.beatPosition(at: time)
        for track in show.tracks where !track.muted {
            let targets = track.targets(in: show)
            guard !targets.isEmpty else { continue }
            for clip in track.clips where clip.contains(time) {
                let w = clip.weight(at: time)
                guard w > 0 else { continue }
                let progress = (time - clip.start) / clip.duration
                for (i, fid) in targets.enumerated() {
                    guard var s = states[fid] else { continue }
                    let p = clip.effect.evaluate(progress: progress, beat: beat, time: time, index: i, count: targets.count)
                    p.apply(to: &s, weight: w)
                    states[fid] = s
                }
            }
        }
        return states
    }
}

extension Track {
    public func targets(in show: Show) -> [UUID] { show.targets(of: self) }
}
