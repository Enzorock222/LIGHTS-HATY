import Foundation

/// Frequenza fotogrammi del timecode SMPTE.
public enum TimecodeRate: Int, Codable, CaseIterable, Sendable {
    case fps24 = 0, fps25 = 1, fps2997drop = 2, fps30 = 3

    public var fps: Double {
        switch self {
        case .fps24: return 24
        case .fps25: return 25
        case .fps2997drop: return 29.97
        case .fps30: return 30
        }
    }

    /// Fotogrammi interi per secondo nella numerazione.
    public var nominal: Int {
        switch self {
        case .fps24: return 24
        case .fps25: return 25
        case .fps2997drop, .fps30: return 30
        }
    }

    public var displayName: String {
        switch self {
        case .fps24: return "24 fps"
        case .fps25: return "25 fps"
        case .fps2997drop: return "29.97 drop"
        case .fps30: return "30 fps"
        }
    }
}

/// Un timecode SMPTE hh:mm:ss:ff.
public struct Timecode: Hashable, Sendable {
    public var hours: Int
    public var minutes: Int
    public var seconds: Int
    public var frames: Int
    public var rate: TimecodeRate

    public init(hours: Int, minutes: Int, seconds: Int, frames: Int, rate: TimecodeRate = .fps25) {
        self.hours = hours
        self.minutes = minutes
        self.seconds = seconds
        self.frames = frames
        self.rate = rate
    }

    /// Secondi dall'inizio (00:00:00:00), compresa la compensazione drop-frame.
    public var totalSeconds: Double {
        if rate == .fps2997drop {
            // Numerazione drop-frame: si saltano i fotogrammi 0 e 1 a ogni minuto, tranne ogni 10 minuti.
            let totalMinutes = hours * 60 + minutes
            let dropped = 2 * (totalMinutes - totalMinutes / 10)
            let frameNumber = ((hours * 3600 + minutes * 60 + seconds) * 30 + frames) - dropped
            return Double(frameNumber) / rate.fps
        }
        return Double(hours * 3600 + minutes * 60 + seconds) + Double(frames) / rate.fps
    }

    public var text: String {
        String(format: "%02d:%02d:%02d%@%02d", hours, minutes, seconds, rate == .fps2997drop ? ";" : ":", frames)
    }

    /// Timecode corrispondente a un tempo in secondi (senza drop-frame).
    public init(seconds total: Double, rate: TimecodeRate = .fps25) {
        let t = max(0, total)
        let whole = Int(floor(t))
        self.hours = whole / 3600
        self.minutes = (whole / 60) % 60
        self.seconds = whole % 60
        self.frames = min(rate.nominal - 1, Int((t - floor(t)) * rate.fps))
        self.rate = rate
    }

    /// Interpreta "hh:mm:ss:ff" (anche "hh:mm:ss" o con ';').
    public static func parse(_ s: String, rate: TimecodeRate = .fps25) -> Timecode? {
        let parts = s.split(whereSeparator: { $0 == ":" || $0 == ";" || $0 == "." }).map { Int($0) }
        guard parts.count >= 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let p = parts.map { $0! }
        return Timecode(hours: p[0], minutes: p[1], seconds: p[2], frames: p.count > 3 ? p[3] : 0, rate: rate)
    }
}

/// Decodifica il MIDI Timecode (MTC): quarter frame (0xF1) durante la riproduzione
/// e messaggi full frame (SysEx) quando ci si posiziona.
public struct MTCDecoder: Sendable {
    public enum Event: Equatable, Sendable {
        /// Timecode in corsa (già compensato dei 2 fotogrammi di ritardo del quarter frame).
        case running(Timecode, seconds: Double)
        /// Posizionamento (full frame): il trasporto è fermo su questo punto.
        case locate(Timecode, seconds: Double)
    }

    private var pieces = [Int](repeating: 0, count: 8)
    private var received: UInt8 = 0
    private var lastPiece = -1
    private var expectingQF = false
    private var sysex: [UInt8] = []
    private var inSysex = false

    public init() {}

    /// Elabora i byte MIDI ricevuti e restituisce gli eventi timecode completi.
    public mutating func feed(_ bytes: [UInt8]) -> [Event] {
        var out: [Event] = []
        for b in bytes {
            if inSysex {
                sysex.append(b)
                if b == 0xF7 {
                    inSysex = false
                    if let e = parseFullFrame(sysex) { out.append(e) }
                    sysex = []
                } else if b & 0x80 != 0 && b != 0xF7 && b < 0xF8 {
                    // messaggio interrotto
                    inSysex = false
                    sysex = []
                } else if sysex.count > 64 {
                    inSysex = false
                    sysex = []
                }
                continue
            }
            if expectingQF {
                expectingQF = false
                if b & 0x80 == 0, let e = quarterFrame(b) { out.append(e) }
                continue
            }
            switch b {
            case 0xF1: expectingQF = true
            case 0xF0: inSysex = true; sysex = [0xF0]
            default: break
            }
        }
        return out
    }

    private mutating func quarterFrame(_ data: UInt8) -> Event? {
        let piece = Int(data >> 4) & 0x07
        pieces[piece] = Int(data & 0x0F)
        // ricomincia se la sequenza si interrompe (o va all'indietro)
        if piece == 0 || piece != lastPiece + 1 { received = 0 }
        received |= 1 << UInt8(piece)
        lastPiece = piece
        guard piece == 7, received == 0xFF else { return nil }
        received = 0
        let frames = pieces[0] | (pieces[1] & 0x01) << 4
        let seconds = pieces[2] | (pieces[3] & 0x03) << 4
        let minutes = pieces[4] | (pieces[5] & 0x03) << 4
        let hours = pieces[6] | (pieces[7] & 0x01) << 4
        let rate = TimecodeRate(rawValue: (pieces[7] >> 1) & 0x03) ?? .fps25
        let tc = Timecode(hours: hours, minutes: minutes, seconds: seconds, frames: frames, rate: rate)
        // Gli 8 quarter frame occupano 2 fotogrammi: il tempo reale è 2 fotogrammi avanti.
        return .running(tc, seconds: tc.totalSeconds + 2 / rate.fps)
    }

    private func parseFullFrame(_ m: [UInt8]) -> Event? {
        // F0 7F <device> 01 01 hr mn sc fr F7
        guard m.count >= 10, m[1] == 0x7F, m[3] == 0x01, m[4] == 0x01 else { return nil }
        let hr = Int(m[5])
        let rate = TimecodeRate(rawValue: (hr >> 5) & 0x03) ?? .fps25
        let tc = Timecode(hours: hr & 0x1F, minutes: Int(m[6]) & 0x3F, seconds: Int(m[7]) & 0x3F,
                          frames: Int(m[8]) & 0x1F, rate: rate)
        return .locate(tc, seconds: tc.totalSeconds)
    }

    /// Genera gli 8 quarter frame di un timecode (utile per i test e per inviare MTC).
    public static func quarterFrames(_ tc: Timecode) -> [UInt8] {
        let values = [tc.frames & 0x0F, tc.frames >> 4,
                      tc.seconds & 0x0F, tc.seconds >> 4,
                      tc.minutes & 0x0F, tc.minutes >> 4,
                      tc.hours & 0x0F, (tc.hours >> 4) & 0x01 | tc.rate.rawValue << 1]
        var out: [UInt8] = []
        for (i, v) in values.enumerated() { out += [0xF1, UInt8(i << 4 | (v & 0x0F))] }
        return out
    }

    public static func fullFrame(_ tc: Timecode) -> [UInt8] {
        [0xF0, 0x7F, 0x7F, 0x01, 0x01, UInt8(tc.rate.rawValue << 5 | tc.hours), UInt8(tc.minutes),
         UInt8(tc.seconds), UInt8(tc.frames), 0xF7]
    }
}
