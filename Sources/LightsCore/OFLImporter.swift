import Foundation

/// Importa i profili dalla Open Fixture Library (https://open-fixture-library.org),
/// il database aperto con migliaia di fari di centinaia di produttori.
/// Formato: https://github.com/OpenLightingProject/open-fixture-library/blob/master/docs/fixture-format.md
public enum OFLImporter {
    public enum ImportError: Error, LocalizedError {
        case invalidJSON
        case noModes
        public var errorDescription: String? {
            switch self {
            case .invalidJSON: return "File non valido: non è un profilo Open Fixture Library."
            case .noModes: return "Il profilo non contiene modi DMX utilizzabili."
            }
        }
    }

    public static let rawBaseURL = "https://raw.githubusercontent.com/OpenLightingProject/open-fixture-library/master/fixtures"
    public static let apiBaseURL = "https://api.github.com/repos/OpenLightingProject/open-fixture-library/contents/fixtures"

    /// URL del file JSON di un faro, es. manufacturerKey "martin", fixtureKey "mac-aura".
    public static func fixtureURL(manufacturerKey: String, fixtureKey: String) -> URL? {
        URL(string: "\(rawBaseURL)/\(manufacturerKey)/\(fixtureKey).json")
    }

    /// Decodifica `manufacturers.json` → [chiave: nome].
    public static func parseManufacturers(_ data: Data) -> [String: String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in obj where !k.hasPrefix("$") {
            if let d = v as? [String: Any], let n = d["name"] as? String { out[k] = n }
        }
        return out
    }

    /// Converte un profilo OFL in un `FixtureProfile`.
    public static func importFixture(data: Data, manufacturerKey: String, manufacturerName: String? = nil,
                                     fixtureKey: String? = nil) throws -> FixtureProfile {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = root["name"] as? String else { throw ImportError.invalidJSON }
        let available = root["availableChannels"] as? [String: Any] ?? [:]
        let wheels = root["wheels"] as? [String: Any] ?? [:]

        // 1. Definizioni dei canali (inclusi gli alias "fine").
        var defs: [String: ChannelDefinition] = [:]
        for (chName, raw) in available {
            guard let ch = raw as? [String: Any] else { continue }
            let def = channelDefinition(name: chName, json: ch, wheels: wheels)
            defs[chName] = def
            for alias in ch["fineChannelAliases"] as? [String] ?? [] {
                defs[alias] = ChannelDefinition(alias, fineKind(of: def.kind))
            }
        }

        // 2. Modi.
        var modes: [FixtureMode] = []
        for raw in root["modes"] as? [[String: Any]] ?? [] {
            let modeName = (raw["name"] as? String) ?? "Modo \(modes.count + 1)"
            var channels: [ChannelDefinition] = []
            for entry in raw["channels"] as? [Any] ?? [] {
                if let key = entry as? String, let d = defs[key] {
                    channels.append(d)
                } else if let key = entry as? String {
                    channels.append(ChannelDefinition(key, .generic))
                } else {
                    // null (canale vuoto) o inserimento di matrice non ancora supportato
                    channels.append(ChannelDefinition("—", .generic))
                }
            }
            if !channels.isEmpty { modes.append(FixtureMode(name: modeName, channels: channels)) }
        }
        guard !modes.isEmpty else { throw ImportError.noModes }

        let categories = root["categories"] as? [String] ?? []
        let physical = root["physical"] as? [String: Any]
        let focus = physical?["focus"] as? [String: Any]
        let panMax = number(focus?["panMax"]) ?? 540
        let tiltMax = number(focus?["tiltMax"]) ?? 270
        let key = fixtureKey ?? slug(name)
        let manName = manufacturerName ?? manufacturerKey.capitalized

        return FixtureProfile(
            id: "ofl/\(manufacturerKey)/\(key)",
            manufacturer: manName,
            model: name,
            category: category(from: categories, modes: modes),
            modes: modes,
            panRange: panMax,
            tiltRange: tiltMax,
            source: "ofl")
    }

    // MARK: - Canali

    static func channelDefinition(name: String, json ch: [String: Any], wheels: [String: Any]) -> ChannelDefinition {
        let caps: [[String: Any]]
        if let one = ch["capability"] as? [String: Any] { caps = [one] }
        else { caps = ch["capabilities"] as? [[String: Any]] ?? [] }
        let defaultValue = UInt8(clamping: Int(number(ch["defaultValue"]) ?? 0))
        guard let first = caps.first, let type = first["type"] as? String else {
            return ChannelDefinition(name, .generic, default: defaultValue)
        }
        // Il tipo prevalente è quello della maggior parte delle capacità (escluse quelle "nulle").
        let types = caps.compactMap { $0["type"] as? String }.filter { $0 != "NoFunction" }
        let main = mostCommon(types) ?? type

        switch main {
        case "Intensity":
            return ChannelDefinition(name, .intensity, default: defaultValue)
        case "ColorIntensity":
            let color = (caps.first { $0["type"] as? String == "ColorIntensity" }?["color"] as? String) ?? ""
            return ChannelDefinition(name, colorKind(color), default: defaultValue)
        case "Pan": return ChannelDefinition(name, .pan, default: ch["defaultValue"] == nil ? 128 : defaultValue)
        case "Tilt": return ChannelDefinition(name, .tilt, default: ch["defaultValue"] == nil ? 128 : defaultValue)
        case "PanTiltSpeed": return ChannelDefinition(name, .panTiltSpeed, default: defaultValue)
        case "ColorTemperature": return ChannelDefinition(name, .colorTemperature, default: defaultValue)
        case "Zoom": return ChannelDefinition(name, .zoom, default: ch["defaultValue"] == nil ? 128 : defaultValue)
        case "Focus": return ChannelDefinition(name, .focus, default: ch["defaultValue"] == nil ? 128 : defaultValue)
        case "Iris": return ChannelDefinition(name, .iris, default: defaultValue)
        case "Frost": return ChannelDefinition(name, .frost, default: defaultValue)
        case "Prism", "PrismRotation": return ChannelDefinition(name, .prism, default: defaultValue)
        case "WheelSlotRotation", "WheelRotation": return ChannelDefinition(name, .goboRotation, default: defaultValue)
        case "StrobeSpeed", "StrobeDuration": return ChannelDefinition(name, .strobe, default: defaultValue)
        case "EffectSpeed", "Speed": return ChannelDefinition(name, .speed, default: defaultValue)
        case "Effect", "EffectParameter", "ColorPreset", "BeamAngle", "BeamPosition": return ChannelDefinition(name, .effect, default: defaultValue)
        case "Maintenance", "Generic": return ChannelDefinition(name, .control, default: defaultValue)
        case "ShutterStrobe":
            return shutterDefinition(name: name, caps: caps, defaultValue: defaultValue)
        case "WheelSlot", "WheelShake":
            return wheelDefinition(name: name, caps: caps, wheels: wheels, defaultValue: defaultValue)
        default:
            return ChannelDefinition(name, .generic, default: defaultValue)
        }
    }

    static func shutterDefinition(name: String, caps: [[String: Any]], defaultValue: UInt8) -> ChannelDefinition {
        func range(_ c: [String: Any]) -> (UInt8, UInt8) {
            let r = c["dmxRange"] as? [Any] ?? []
            let lo = UInt8(clamping: Int(number(r.first) ?? 0))
            let hi = UInt8(clamping: Int(number(r.last) ?? 255))
            return (lo, hi)
        }
        let shutter = caps.filter { $0["type"] as? String == "ShutterStrobe" }
        let open = shutter.first { $0["shutterEffect"] as? String == "Open" }
        let strobe = shutter.first { ($0["shutterEffect"] as? String) == "Strobe" && $0["randomTiming"] == nil }
            ?? shutter.first { ($0["shutterEffect"] as? String) == "Strobe" }
        var sMin: UInt8 = 1, sMax: UInt8 = 255
        if let strobe {
            let (lo, hi) = range(strobe)
            // In OFL la velocità può andare da veloce a lenta: noi vogliamo min=lento, max=veloce.
            let startsFast = (strobe["speedStart"] as? String)?.lowercased().contains("fast") == true
                || (strobe["speedStart"] as? String).map { hzValue($0) > hzValue(strobe["speedEnd"] as? String ?? "") } == true
            if startsFast { sMin = hi; sMax = lo } else { sMin = lo; sMax = hi }
        }
        if let open {
            // Canale shutter vero e proprio (aperto/chiuso/strobo).
            let (lo, hi) = range(open)
            let openValue = UInt8((Int(lo) + Int(hi)) / 2)
            return ChannelDefinition(name, .shutter, default: openValue, strobeOpen: openValue, strobeMin: sMin, strobeMax: sMax)
        }
        // Canale strobo semplice: 0 = nessuno strobo.
        return ChannelDefinition(name, .strobe, default: 0, strobeOpen: 0, strobeMin: max(1, sMin), strobeMax: sMax)
    }

    static func wheelDefinition(name: String, caps: [[String: Any]], wheels: [String: Any], defaultValue: UInt8) -> ChannelDefinition {
        let wheelName = (caps.first?["wheel"] as? String) ?? name
        let wheel = (wheels[wheelName] as? [String: Any]) ?? (wheels.first { name.hasPrefix($0.key) }?.value as? [String: Any])
        let slots = wheel?["slots"] as? [[String: Any]] ?? []
        let isColorWheel = slots.contains { $0["type"] as? String == "Color" } || name.lowercased().contains("color")
        guard isColorWheel else { return ChannelDefinition(name, .gobo, default: defaultValue) }

        var out: [WheelSlot] = []
        for c in caps where c["type"] as? String == "WheelSlot" {
            guard let n = number(c["slotNumber"]), n >= 1 else { continue } // salta posizioni intermedie (split)
            guard n == n.rounded() else { continue }
            let idx = Int(n) - 1
            let r = c["dmxRange"] as? [Any] ?? []
            let lo = Int(number(r.first) ?? 0), hi = Int(number(r.last) ?? Double(lo))
            let value = UInt8(clamping: (lo + hi) / 2)
            guard idx < slots.count else { continue }
            let slot = slots[idx]
            let type = slot["type"] as? String ?? ""
            if type == "Open" {
                out.append(WheelSlot(dmxValue: value, name: "Aperto", color: .white))
            } else if type == "Color" {
                let hex = (slot["colors"] as? [String])?.first
                let color = hex.flatMap { RGB(hex: $0) } ?? .white
                out.append(WheelSlot(dmxValue: value, name: slot["name"] as? String ?? "Colore \(idx + 1)", color: color))
            }
        }
        return ChannelDefinition(name, .colorWheel, default: defaultValue, slots: out.isEmpty ? nil : out)
    }

    // MARK: - Utilità

    static func colorKind(_ c: String) -> ChannelKind {
        switch c {
        case "Red": return .red
        case "Green": return .green
        case "Blue": return .blue
        case "White": return .white
        case "Warm White": return .warmWhite
        case "Cold White": return .coldWhite
        case "Amber": return .amber
        case "UV": return .uv
        case "Lime": return .lime
        case "Indigo": return .indigo
        case "Cyan": return .cyan
        case "Magenta": return .magenta
        case "Yellow": return .yellow
        default: return .generic
        }
    }

    static func fineKind(of k: ChannelKind) -> ChannelKind {
        switch k {
        case .pan: return .panFine
        case .tilt: return .tiltFine
        case .intensity: return .intensityFine
        default: return .generic
        }
    }

    static func category(from cats: [String], modes: [FixtureMode]) -> FixtureCategory {
        let caps = modes.map(\.capabilities)
        let hasPT = caps.contains { $0.hasPanTilt }
        if cats.contains("Moving Head") || cats.contains("Scanner") || cats.contains("Barrel Scanner") {
            if caps.contains(where: { $0.hasGobo }) { return .spot }
            return caps.contains(where: { $0.colorMixing.mixesFreely }) ? .wash : .movingHead
        }
        if hasPT { return .movingHead }
        if cats.contains("Pixel Bar") || cats.contains("Matrix") { return .pixel }
        if cats.contains("Strobe") && !cats.contains("Color Changer") { return .strobe }
        if cats.contains("Laser") { return .laser }
        if cats.contains("Smoke") || cats.contains("Hazer") || cats.contains("Fan") { return .atmosphere }
        if cats.contains("Color Changer") { return .par }
        if cats.contains("Dimmer") || cats.contains("Blinder") { return .dimmer }
        if cats.contains("Effect") || cats.contains("Flower") { return .effect }
        return .other
    }

    static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) }
        return nil
    }

    static func hzValue(_ s: String) -> Double {
        let t = s.lowercased()
        if t.hasSuffix("hz"), let v = Double(t.dropLast(2)) { return v }
        if t.contains("fast") { return 1000 }
        if t.contains("slow") { return 0 }
        return 0
    }

    static func mostCommon(_ a: [String]) -> String? {
        var counts: [String: Int] = [:]
        for s in a { counts[s, default: 0] += 1 }
        return counts.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }

    static func slug(_ s: String) -> String {
        s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }.reduce(into: "") { r, c in
            if !(c == "-" && r.last == "-") { r.append(c) }
        }
    }
}
