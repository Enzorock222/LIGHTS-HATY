import Foundation
import LightsCore

/// Livello di energia di una sezione del brano.
public enum EnergyLevel: String, Codable, Sendable, CaseIterable {
    case low, mid, high
    public var displayName: String {
        switch self {
        case .low: return "Calmo"
        case .mid: return "Medio"
        case .high: return "Alto"
        }
    }
}

public struct Section: Codable, Hashable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval
    /// Energia media normalizzata 0...1.
    public var energy: Double
    public var level: EnergyLevel
}

/// Un colpo forte (cassa, rullante, crash...) utile per gli accenti luminosi.
public struct Accent: Codable, Hashable, Sendable {
    public var time: TimeInterval
    /// Forza relativa 0...1.
    public var strength: Double
}

/// Risultato dell'analisi di un brano.
public struct AudioAnalysis: Codable, Hashable, Sendable {
    public var duration: TimeInterval
    public var bpm: Double
    public var beats: [TimeInterval]
    public var downbeatIndices: [Int]
    public var sections: [Section]
    public var accents: [Accent]
    /// Panoramica della forma d'onda (picchi 0...1) per l'interfaccia.
    public var waveform: [Float]
    /// Energia per banda (bassi / medi / alti) campionata a `envelopeRate` valori al secondo.
    public var lowEnergy: [Float]
    public var midEnergy: [Float]
    public var highEnergy: [Float]
    public var envelopeRate: Double

    public var beatGrid: BeatGrid {
        BeatGrid(bpm: bpm, offset: beats.first ?? 0, beats: beats, downbeatIndices: downbeatIndices, beatsPerBar: 4)
    }
}

/// Analisi del ritmo e della struttura di un brano.
///
/// Algoritmo (ispirato a Ellis 2007, "Beat Tracking by Dynamic Programming", lo stesso approccio di librosa):
/// 1. spettrogramma (STFT) → "spectral flux" con compressione logaritmica = curva degli attacchi;
/// 2. stima del tempo tramite autocorrelazione della curva, pesata attorno a 120 BPM;
/// 3. beat tracking con programmazione dinamica (battiti allineati agli attacchi e regolari);
/// 4. primi battiti di battuta scelti dove l'energia dei bassi è maggiore;
/// 5. sezioni ricavate dall'energia per frasi di 4 battute; accenti = picchi forti degli attacchi.
public struct AudioAnalyzer: Sendable {
    public var minBPM: Double = 70
    public var maxBPM: Double = 180
    public var frameSize = 1024
    public var hopSize = 512

    public init() {}

    public func analyze(samples input: [Float], sampleRate inputRate: Double) -> AudioAnalysis {
        // Sottocampionamento a ~22 kHz: basta per il ritmo e dimezza i calcoli.
        let factor = max(1, Int(inputRate / 22050))
        let sr = inputRate / Double(factor)
        let samples: [Float]
        if factor > 1 {
            samples = stride(from: 0, to: input.count - factor + 1, by: factor).map { i in
                var s: Float = 0
                for k in 0..<factor { s += input[i + k] }
                return s / Float(factor)
            }
        } else {
            samples = input
        }
        let duration = Double(input.count) / inputRate
        let fps = sr / Double(hopSize)
        let waveform = Self.overview(input, buckets: 1200)

        guard samples.count > frameSize * 4 else {
            return AudioAnalysis(duration: duration, bpm: 120, beats: [], downbeatIndices: [], sections: [
                Section(start: 0, end: duration, energy: 0.5, level: .mid)], accents: [], waveform: waveform,
                lowEnergy: [], midEnergy: [], highEnergy: [], envelopeRate: fps)
        }

        // 1. STFT, flux e bande.
        let fft = FFT(size: frameSize)
        let binHz = sr / Double(frameSize)
        let lowBin = max(1, Int(150 / binHz)), midBin = max(lowBin + 1, Int(2000 / binHz))
        let frames = (samples.count - frameSize) / hopSize + 1
        var flux = [Double](repeating: 0, count: frames)
        var low = [Float](repeating: 0, count: frames)
        var mid = [Float](repeating: 0, count: frames)
        var high = [Float](repeating: 0, count: frames)
        var prev = [Double](repeating: 0, count: frameSize / 2)
        for f in 0..<frames {
            let start = f * hopSize
            let mags = fft.magnitudes(samples[start..<(start + frameSize)])
            var fl = 0.0, l = 0.0, m = 0.0, h = 0.0
            for k in 1..<mags.count {
                let v = log(1 + 100 * mags[k])
                let d = v - prev[k]
                if d > 0 { fl += d }
                prev[k] = v
                let e = mags[k] * mags[k]
                if k < lowBin { l += e } else if k < midBin { m += e } else { h += e }
            }
            flux[f] = fl
            low[f] = Float(l.squareRoot()); mid[f] = Float(m.squareRoot()); high[f] = Float(h.squareRoot())
        }
        if frames > 1 { flux[0] = flux[1] }

        // Curva degli attacchi: sottrae la media locale, rettifica e normalizza.
        let localWin = max(1, Int(0.4 * fps))
        let localMean = Self.movingAverage(flux, radius: localWin)
        var env = zip(flux, localMean).map { max(0, $0 - $1) }
        let sd = Self.std(env)
        if sd > 0 { env = env.map { $0 / sd } }

        // 2. Tempo.
        let period = estimatePeriod(env, fps: fps) // in frame
        // 3. Beat tracking.
        let beatFrames = trackBeats(env, period: period)
        let frameTime = { (f: Double) -> TimeInterval in (f * Double(self.hopSize) + Double(self.frameSize) / 2) / sr }
        let beats = beatFrames.map { frameTime(Double($0)) }

        var bpm = 60 * fps / period
        if beats.count > 4 {
            // Regressione lineare tempo~indice: media precisa del periodo, oltre la risoluzione dei frame.
            let n = Double(beats.count)
            let mx = (n - 1) / 2
            let my = beats.reduce(0, +) / n
            var sxy = 0.0, sxx = 0.0
            for (i, t) in beats.enumerated() {
                let dx = Double(i) - mx
                sxy += dx * (t - my); sxx += dx * dx
            }
            let slope = sxy / sxx
            if slope > 0 { bpm = 60 / slope }
        }

        // 4. Downbeat: fase (0...3) con più energia nei bassi.
        var bestPhase = 0, bestScore = -1.0
        for phase in 0..<4 {
            var s = 0.0
            for (i, bf) in beatFrames.enumerated() where i % 4 == phase {
                s += Double(low[min(bf, frames - 1)]) + 0.5 * env[min(bf, frames - 1)]
            }
            if s > bestScore { bestScore = s; bestPhase = phase }
        }
        let downbeats = Array(stride(from: bestPhase, to: beats.count, by: 4))

        // 5. Sezioni e accenti.
        let rms = (0..<frames).map { Double(low[$0]) * 1.2 + Double(mid[$0]) + Double(high[$0]) * 0.8 }
        let sections = detectSections(energy: rms, fps: fps, beats: beats, downbeats: downbeats, duration: duration)
        let accents = detectAccents(env, fps: fps, frameTime: frameTime)

        return AudioAnalysis(duration: duration, bpm: (bpm * 10).rounded() / 10, beats: beats, downbeatIndices: downbeats,
                             sections: sections, accents: accents, waveform: waveform,
                             lowEnergy: Self.normalized(low), midEnergy: Self.normalized(mid), highEnergy: Self.normalized(high),
                             envelopeRate: fps)
    }

    // MARK: - Tempo

    func estimatePeriod(_ env: [Double], fps: Double) -> Double {
        func acf(_ lag: Double) -> Double {
            let l0 = Int(lag), frac = lag - Double(l0)
            guard l0 + 1 < env.count else { return 0 }
            var s = 0.0
            for t in (l0 + 1)..<env.count {
                let shifted = env[t - l0] * (1 - frac) + env[t - l0 - 1] * frac
                s += env[t] * shifted
            }
            return s / Double(env.count - l0)
        }
        var bestBPM = 120.0, best = -Double.infinity
        var bpm = minBPM
        while bpm <= maxBPM {
            let lag = 60 * fps / bpm
            // peso log-gaussiano centrato su 120 BPM (preferenza percettiva)
            let w = exp(-0.5 * pow(log2(bpm / 120) / 0.9, 2))
            let score = w * (acf(lag) + 0.5 * acf(lag * 2) + 0.25 * acf(lag / 2))
            if score > best { best = score; bestBPM = bpm }
            bpm += 0.25
        }
        return 60 * fps / bestBPM
    }

    // MARK: - Beat tracking (programmazione dinamica)

    func trackBeats(_ env: [Double], period: Double, tightness: Double = 100) -> [Int] {
        let n = env.count
        guard n > Int(period * 2) else { return [] }
        var cum = env
        var back = [Int](repeating: -1, count: n)
        let minPrev = max(1, Int((period / 2).rounded()))
        let maxPrev = Int((period * 2).rounded())
        for t in 0..<n {
            var bestV = -Double.infinity, bestI = -1
            let lo = max(0, t - maxPrev), hi = t - minPrev
            if hi >= lo {
                for p in lo...hi {
                    let d = log(Double(t - p) / period)
                    let v = cum[p] - tightness * d * d
                    if v > bestV { bestV = v; bestI = p }
                }
            }
            if bestI >= 0 {
                cum[t] = env[t] + bestV
                back[t] = bestI
            }
        }
        // Ultimo battito: massimo del punteggio nell'ultimo periodo.
        let tailStart = max(0, n - Int(period.rounded()) - 1)
        var last = tailStart
        for t in tailStart..<n where cum[t] > cum[last] { last = t }
        var beats: [Int] = []
        var t = last
        while t >= 0 {
            beats.append(t)
            t = back[t]
        }
        beats.reverse()
        // Rimuove eventuali battiti iniziali nel silenzio.
        let threshold = 0.05
        while let f = beats.first, env[f] < threshold, beats.count > 4 {
            let localMax = beats.prefix(8).map { env[$0] }.max() ?? 0
            if localMax < threshold { beats.removeFirst() } else { break }
        }
        return beats
    }

    // MARK: - Struttura

    func detectSections(energy: [Double], fps: Double, beats: [TimeInterval], downbeats: [Int], duration: TimeInterval) -> [Section] {
        // Confini candidati: inizio di ogni frase di 4 battute (16 battiti in 4/4).
        var boundaries: [TimeInterval] = [0]
        if downbeats.count >= 2 {
            for (k, bi) in downbeats.enumerated() where k % 4 == 0 && bi < beats.count {
                let t = beats[bi]
                if t > 1 { boundaries.append(t) }
            }
        } else {
            var t = 8.0
            while t < duration { boundaries.append(t); t += 8 }
        }
        boundaries.append(duration)

        func meanEnergy(_ a: TimeInterval, _ b: TimeInterval) -> Double {
            let i0 = max(0, Int(a * fps)), i1 = min(energy.count, max(i0 + 1, Int(b * fps)))
            guard i1 > i0 else { return 0 }
            return energy[i0..<i1].reduce(0, +) / Double(i1 - i0)
        }
        var phrases: [(TimeInterval, TimeInterval, Double)] = []
        for i in 0..<(boundaries.count - 1) where boundaries[i + 1] - boundaries[i] > 0.5 {
            phrases.append((boundaries[i], boundaries[i + 1], meanEnergy(boundaries[i], boundaries[i + 1])))
        }
        guard !phrases.isEmpty else { return [Section(start: 0, end: duration, energy: 0.5, level: .mid)] }

        // Normalizzazione robusta (percentili) e quantizzazione in 3 livelli.
        let sorted = phrases.map(\.2).sorted()
        let p10 = sorted[Int(Double(sorted.count - 1) * 0.1)]
        let p90 = sorted[Int(Double(sorted.count - 1) * 0.9)]
        let span = max(p90 - p10, 1e-9)
        var sections: [Section] = []
        for (a, b, e) in phrases {
            let norm = ((e - p10) / span).clamped01
            let level: EnergyLevel = norm < 0.33 ? .low : (norm < 0.72 ? .mid : .high)
            if var last = sections.last, last.level == level {
                let w1 = last.end - last.start, w2 = b - a
                last.energy = (last.energy * w1 + norm * w2) / (w1 + w2)
                last.end = b
                sections[sections.count - 1] = last
            } else {
                sections.append(Section(start: a, end: b, energy: norm, level: level))
            }
        }
        return sections
    }

    func detectAccents(_ env: [Double], fps: Double, frameTime: (Double) -> TimeInterval) -> [Accent] {
        guard !env.isEmpty else { return [] }
        let mean = env.reduce(0, +) / Double(env.count)
        let sd = Self.std(env)
        let thr = mean + 2.5 * sd
        let minGap = Int(0.25 * fps)
        let peak = env.max() ?? 1
        var out: [Accent] = []
        var lastIdx = -minGap
        for i in 1..<(env.count - 1) where env[i] > thr && env[i] >= env[i - 1] && env[i] >= env[i + 1] {
            if i - lastIdx >= minGap {
                out.append(Accent(time: frameTime(Double(i)), strength: (env[i] / peak).clamped01))
                lastIdx = i
            }
        }
        return out
    }

    // MARK: - Utilità numeriche

    static func movingAverage(_ x: [Double], radius: Int) -> [Double] {
        var prefix = [Double](repeating: 0, count: x.count + 1)
        for i in 0..<x.count { prefix[i + 1] = prefix[i] + x[i] }
        return (0..<x.count).map { i in
            let a = max(0, i - radius), b = min(x.count, i + radius + 1)
            return (prefix[b] - prefix[a]) / Double(b - a)
        }
    }

    static func std(_ x: [Double]) -> Double {
        guard x.count > 1 else { return 0 }
        let m = x.reduce(0, +) / Double(x.count)
        return (x.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(x.count)).squareRoot()
    }

    static func normalized(_ x: [Float]) -> [Float] {
        let m = x.max() ?? 0
        return m > 0 ? x.map { $0 / m } : x
    }

    public static func overview(_ x: [Float], buckets: Int) -> [Float] {
        guard !x.isEmpty, buckets > 0 else { return [] }
        let size = max(1, x.count / buckets)
        var out: [Float] = []
        out.reserveCapacity(buckets)
        var i = 0
        while i < x.count {
            let end = min(x.count, i + size)
            var p: Float = 0
            for k in i..<end { p = max(p, abs(x[k])) }
            out.append(p)
            i = end
        }
        let m = out.max() ?? 0
        return m > 0 ? out.map { $0 / m } : out
    }
}
