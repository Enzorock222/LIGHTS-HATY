import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

// MARK: - XML minimale

/// Nodo XML semplice (nome, attributi, figli) costruito con XMLParser.
public final class XNode: @unchecked Sendable {
    public let name: String
    public let attributes: [String: String]
    public var children: [XNode] = []
    public var text = ""

    init(name: String, attributes: [String: String]) {
        self.name = name
        self.attributes = attributes
    }

    public subscript(_ key: String) -> String? { attributes[key] }

    public func child(_ name: String) -> XNode? { children.first { $0.name == name } }
    public func children(_ name: String) -> [XNode] { children.filter { $0.name == name } }

    /// Tutti i discendenti con quel nome (in ordine di documento).
    public func descendants(_ name: String) -> [XNode] {
        var out: [XNode] = []
        for c in children {
            if c.name == name { out.append(c) }
            out += c.descendants(name)
        }
        return out
    }

    public static func parse(_ data: Data) -> XNode? {
        let d = Builder()
        let p = XMLParser(data: data)
        p.delegate = d
        guard p.parse() else { return nil }
        return d.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: XNode?
        var stack: [XNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let n = XNode(name: elementName, attributes: attributeDict)
            if let parent = stack.last { parent.children.append(n) } else { root = n }
            stack.append(n)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            _ = stack.popLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.text += string
        }
    }
}

// MARK: - GDTF

/// Importa i profili GDTF (General Device Type Format, DIN SPEC 15800): il formato aperto
/// con cui i produttori pubblicano i propri fari (gdtf-share.com), usato da grandMA3, Vectorworks, Capture ecc.
public enum GDTFImporter {
    public enum ImportError: Error, LocalizedError {
        case noDescription, invalidXML, noModes
        public var errorDescription: String? {
            switch self {
            case .noDescription: return "Il file GDTF non contiene description.xml."
            case .invalidXML: return "description.xml non è leggibile."
            case .noModes: return "Il faro non ha modi DMX utilizzabili."
            }
        }
    }

    /// Importa un file .gdtf (archivio zip).
    public static func importFile(data: Data) throws -> FixtureProfile {
        let zip = try ZipArchive(data: data)
        guard let xml = try zip.file("description.xml") else { throw ImportError.noDescription }
        return try importDescription(xml)
    }

    /// Importa direttamente il contenuto di description.xml.
    public static func importDescription(_ xml: Data) throws -> FixtureProfile {
        guard let root = XNode.parse(xml) else { throw ImportError.invalidXML }
        guard let ft = root.name == "FixtureType" ? root : root.descendants("FixtureType").first else { throw ImportError.invalidXML }
        let manufacturer = ft["Manufacturer"] ?? "Sconosciuto"
        let name = ft["LongName"].flatMap { $0.isEmpty ? nil : $0 } ?? ft["Name"] ?? "Faro GDTF"

        // Ruote (colori dei vetrini).
        var wheels: [String: [RGB?]] = [:]
        for w in ft.descendants("Wheel") {
            wheels[w["Name"] ?? ""] = w.children("Slot").map { s in s["Color"].flatMap(cieToRGB) }
        }

        // Riferimenti di geometria (celle pixel): template → [(offset, indice cella)].
        var references: [String: [Int]] = [:]
        for g in ft.descendants("GeometryReference") {
            guard let template = g["Geometry"] else { continue }
            let brk = g.children("Break").first { ($0["DMXBreak"] ?? "1") == "1" } ?? g.children("Break").first
            references[template, default: []].append(Int(brk?["DMXOffset"] ?? "1") ?? 1)
        }

        var modes: [FixtureMode] = []
        var panRange: Double?
        var tiltRange: Double?
        for m in ft.descendants("DMXMode") {
            var slots: [Int: ChannelDefinition] = [:]
            for ch in m.descendants("DMXChannel") {
                let brk = ch["DMXBreak"] ?? "1"
                guard brk == "1" || brk == "Overwrite" else { continue }
                let offsets = (ch["Offset"] ?? "").split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard let first = offsets.first else { continue }
                guard let logical = ch.child("LogicalChannel") else { continue }
                let attribute = logical["Attribute"] ?? ""
                let functions = logical.children("ChannelFunction")
                let kind = channelKind(attribute)
                var def = ChannelDefinition(attribute.isEmpty ? "Canale" : readable(attribute), kind,
                                            default: defaultValue(ch, functions, bytes: offsets.count))
                if kind == .colorWheel, let f = functions.first(where: { $0["Wheel"] != nil }) {
                    def.slots = wheelSlots(f, wheels[f["Wheel"] ?? ""] ?? [], bytes: offsets.count)
                }
                if kind == .shutter || kind == .strobe { applyStrobe(&def, functions, bytes: offsets.count) }
                if kind == .pan, let r = physicalRange(functions, "Pan") { panRange = r }
                if kind == .tilt, let r = physicalRange(functions, "Tilt") { tiltRange = r }

                let fineKind: ChannelKind = kind == .pan ? .panFine : kind == .tilt ? .tiltFine
                    : kind == .intensity ? .intensityFine : .generic
                // Canali dei pixel (geometria referenziata più volte): uno per cella.
                let geometry = ch["Geometry"] ?? ""
                let instances = references[geometry] ?? []
                if instances.count > 1 {
                    for (cell, base) in instances.enumerated() {
                        var d = def
                        d.cell = cell
                        d.name = "\(def.name) \(cell + 1)"
                        put(&slots, first + base - 1, d)
                        for (k, o) in offsets.dropFirst().enumerated() {
                            put(&slots, o + base - 1, ChannelDefinition("\(d.name) fine\(k > 0 ? "\(k + 1)" : "")", fineKind, cell: cell))
                        }
                    }
                } else {
                    let base = instances.first.map { $0 - 1 } ?? 0
                    put(&slots, first + base, def)
                    for (k, o) in offsets.dropFirst().enumerated() {
                        put(&slots, o + base, ChannelDefinition("\(def.name) fine\(k > 0 ? "\(k + 1)" : "")", fineKind))
                    }
                }
            }
            guard let maxSlot = slots.keys.max(), maxSlot >= 1 else { continue }
            let channels = (1...maxSlot).map { slots[$0] ?? ChannelDefinition("—", .generic) }
            modes.append(FixtureMode(name: m["Name"] ?? "Modo \(modes.count + 1)", channels: channels))
        }
        guard !modes.isEmpty else { throw ImportError.noModes }

        let profile = FixtureProfile(id: "gdtf/\(slug(manufacturer))/\(slug(name))", manufacturer: manufacturer, model: name,
                                     category: category(modes), modes: modes,
                                     panRange: panRange ?? 540, tiltRange: tiltRange ?? 270, source: "gdtf")
        return profile
    }

    private static func put(_ slots: inout [Int: ChannelDefinition], _ i: Int, _ d: ChannelDefinition) {
        guard i >= 1 && i <= 512 else { return }
        if slots[i] == nil { slots[i] = d }
    }

    // MARK: Attributi → canali

    public static func channelKind(_ attribute: String) -> ChannelKind {
        let a = attribute
        switch a {
        case "Dimmer": return .intensity
        case "Pan": return .pan
        case "Tilt": return .tilt
        case "ColorAdd_R", "ColorRGB_Red": return .red
        case "ColorAdd_G", "ColorRGB_Green": return .green
        case "ColorAdd_B", "ColorRGB_Blue": return .blue
        case "ColorAdd_W": return .white
        case "ColorAdd_WW": return .warmWhite
        case "ColorAdd_CW": return .coldWhite
        case "ColorAdd_A", "ColorAdd_RY": return .amber
        case "ColorAdd_UV": return .uv
        case "ColorAdd_GY", "ColorAdd_L": return .lime
        case "ColorAdd_BM", "ColorAdd_I": return .indigo
        case "ColorSub_C", "ColorRGB_Cyan": return .cyan
        case "ColorSub_M", "ColorRGB_Magenta": return .magenta
        case "ColorSub_Y", "ColorRGB_Yellow": return .yellow
        case "CTO", "CTC", "CTB": return .colorTemperature
        case "PanTiltMovementSpeed", "PanTiltSpeed": return .panTiltSpeed
        case "Zoom": return .zoom
        case "Iris": return .iris
        case "Prism1", "Prism2": return .prism
        default: break
        }
        if a.hasPrefix("Shutter") { return a.hasSuffix("Strobe") ? .strobe : .shutter }
        if a.hasPrefix("StrobeFrequency") || a.hasPrefix("StrobeDuration") || a.hasPrefix("StrobeRate") { return .strobe }
        if a.hasPrefix("Color") && !a.contains("Mode") && !a.contains("Macro") && a.dropFirst(5).allSatisfy(\.isNumber) { return .colorWheel }
        if a.hasPrefix("Gobo") { return a.contains("Pos") || a.contains("Rotate") || a.contains("Spin") ? .goboRotation : .gobo }
        if a.hasPrefix("Focus") { return .focus }
        if a.hasPrefix("Frost") { return .frost }
        if a.hasPrefix("Control") || a.hasPrefix("Reset") || a.hasPrefix("Function") || a.hasPrefix("LampControl") { return .control }
        if a.hasPrefix("Effects") || a.hasPrefix("Effect") { return .effect }
        if a.hasSuffix("Speed") || a.hasPrefix("Time") { return .speed }
        return .generic
    }

    private static func readable(_ attribute: String) -> String {
        let kind = channelKind(attribute)
        return kind == .generic ? attribute : kind.displayName
    }

    /// Valore DMX GDTF "v/n" (n = byte) → 8 bit.
    static func dmx8(_ s: String?, bytes: Int = 1) -> UInt8? {
        guard let s else { return nil }
        let parts = s.split(separator: "/")
        guard let v = Int(parts[0]) else { return nil }
        let n = parts.count > 1 ? (Int(parts[1]) ?? 1) : max(1, bytes)
        return UInt8(clamping: v >> (8 * max(0, n - 1)))
    }

    private static func defaultValue(_ ch: XNode, _ functions: [XNode], bytes: Int) -> UInt8 {
        if let v = dmx8(ch["Default"], bytes: bytes) { return v }
        let initial = ch["InitialFunction"]?.split(separator: ".").last.map(String.init)
        let f = functions.first { $0["Name"] == initial } ?? functions.first
        return dmx8(f?["Default"], bytes: bytes) ?? 0
    }

    private static func wheelSlots(_ f: XNode, _ colors: [RGB?], bytes: Int) -> [WheelSlot] {
        f.children("ChannelSet").compactMap { set -> WheelSlot? in
            guard let idx = Int(set["WheelSlotIndex"] ?? ""), let v = dmx8(set["DMXFrom"], bytes: bytes) else { return nil }
            let color = idx >= 1 && idx <= colors.count ? colors[idx - 1] : nil
            return WheelSlot(dmxValue: v, name: set["Name"] ?? "Slot \(idx)", color: color)
        }
    }

    private static func applyStrobe(_ def: inout ChannelDefinition, _ functions: [XNode], bytes: Int) {
        let froms = functions.map { dmx8($0["DMXFrom"], bytes: bytes) ?? 0 }
        for (i, f) in functions.enumerated() {
            let attr = f["Attribute"] ?? ""
            let from = froms[i]
            let to: UInt8 = i + 1 < froms.count && froms[i + 1] > 0 ? froms[i + 1] - 1 : 255
            if attr.hasSuffix("Strobe") || attr.hasPrefix("StrobeFrequency") || attr.hasPrefix("StrobeRate") {
                if def.strobeMin == nil { def.strobeMin = from; def.strobeMax = to }
            } else if attr.hasPrefix("Shutter") {
                if let open = f.children("ChannelSet").first(where: { ($0["Name"] ?? "").lowercased().contains("open") }) {
                    def.strobeOpen = dmx8(open["DMXFrom"], bytes: bytes)
                } else if def.strobeOpen == nil && (f["Name"] ?? "").lowercased().contains("open") {
                    def.strobeOpen = from
                }
            }
        }
        if def.kind == .shutter && def.strobeOpen == nil { def.strobeOpen = 255 }
    }

    private static func physicalRange(_ functions: [XNode], _ attr: String) -> Double? {
        guard let f = functions.first(where: { $0["Attribute"] == attr }),
              let a = Double(f["PhysicalFrom"] ?? ""), let b = Double(f["PhysicalTo"] ?? "") else { return nil }
        let r = abs(b - a)
        return r > 1 ? r : nil
    }

    private static func category(_ modes: [FixtureMode]) -> FixtureCategory {
        let m = modes.first { $0.capabilities.hasPanTilt } ?? modes.max { $0.channels.count < $1.channels.count } ?? modes[0]
        let caps = m.capabilities
        if caps.hasPanTilt { return caps.hasGobo ? .spot : (caps.hasZoom ? .wash : .movingHead) }
        if m.cellCount > 1 { return .pixel }
        if caps.colorMixing != .none && caps.colorMixing != .whiteOnly { return .par }
        if caps.hasStrobe && !caps.hasIntensity { return .strobe }
        return .dimmer
    }

    /// Colore GDTF "x,y,Y" (CIE 1931) → RGB.
    static func cieToRGB(_ s: String) -> RGB? {
        let p = s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard p.count >= 2, p[1] > 0 else { return nil }
        let x = p[0], y = p[1]
        let Y = 1.0
        let X = x * Y / y, Z = (1 - x - y) * Y / y
        var r = 3.2406 * X - 1.5372 * Y - 0.4986 * Z
        var g = -0.9689 * X + 1.8758 * Y + 0.0415 * Z
        var b = 0.0557 * X - 0.2040 * Y + 1.0570 * Z
        let m = max(r, g, b, 0.0001)
        r = max(0, r / m); g = max(0, g / m); b = max(0, b / m)
        return RGB(r, g, b)
    }

    static func slug(_ s: String) -> String {
        let allowed = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(allowed).split(separator: "-").joined(separator: "-")
    }
}

// MARK: - MVR

/// Un faro letto da un file MVR (My Virtual Rig): la scena completa esportata da Vectorworks,
/// grandMA3, Capture, Depence ecc.
public struct MVRFixture: Sendable {
    public var name: String
    public var gdtfSpec: String
    public var modeName: String
    public var universe: Int
    public var address: Int
    /// Posizione in metri (x = destra, y = verso il fondo, z = altezza).
    public var x: Double
    public var y: Double
    public var z: Double
}

public struct MVRScene: Sendable {
    public var fixtures: [MVRFixture]
    /// Profili ricavati dai file GDTF contenuti nell'MVR (chiave = nome del file GDTF).
    public var profiles: [String: FixtureProfile]
    public var warnings: [String]
}

public enum MVRImporter {
    public enum ImportError: Error, LocalizedError {
        case noScene
        public var errorDescription: String? { "Il file MVR non contiene GeneralSceneDescription.xml." }
    }

    public static func importFile(data: Data) throws -> MVRScene {
        let zip = try ZipArchive(data: data)
        guard let xml = try zip.file("GeneralSceneDescription.xml"), let root = XNode.parse(xml) else { throw ImportError.noScene }
        var profiles: [String: FixtureProfile] = [:]
        var warnings: [String] = []
        for name in zip.fileNames where name.lowercased().hasSuffix(".gdtf") {
            do {
                if let d = try zip.file(name) { profiles[name] = try GDTFImporter.importFile(data: d) }
            } catch {
                warnings.append("\(name): \(error.localizedDescription)")
            }
        }
        var fixtures: [MVRFixture] = []
        for f in root.descendants("Fixture") {
            let spec = f.child("GDTFSpec")?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let mode = f.child("GDTFMode")?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let (u, a) = parseAddress(f.child("Addresses")?.children("Address").first?.text ?? "")
            let (x, y, z) = parseMatrix(f.child("Matrix")?.text ?? "")
            fixtures.append(MVRFixture(name: f["name"] ?? f["Name"] ?? "Faro", gdtfSpec: spec, modeName: mode,
                                       universe: u, address: a, x: x / 1000, y: y / 1000, z: z / 1000))
        }
        return MVRScene(fixtures: fixtures, profiles: profiles, warnings: warnings)
    }

    /// Indirizzo MVR: assoluto (es. 1025 = universo 3, canale 1) oppure "universo.indirizzo".
    public static func parseAddress(_ s: String) -> (Int, Int) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains(".") {
            let p = t.split(separator: ".").compactMap { Int($0) }
            if p.count == 2 { return (max(1, p[0]), min(512, max(1, p[1]))) }
        }
        let abs = max(1, Int(t) ?? 1)
        return ((abs - 1) / 512 + 1, (abs - 1) % 512 + 1)
    }

    /// Matrice MVR "{ux,uy,uz}{vx,vy,vz}{wx,wy,wz}{ox,oy,oz}": la posizione è l'ultimo vettore (mm).
    public static func parseMatrix(_ s: String) -> (Double, Double, Double) {
        let groups = s.split(separator: "}").map { $0.replacingOccurrences(of: "{", with: "") }
        guard let last = groups.last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return (0, 0, 0) }
        let v = last.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard v.count >= 3 else { return (0, 0, 0) }
        return (v[0], v[1], v[2])
    }
}
