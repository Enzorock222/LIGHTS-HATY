import Foundation

/// Libreria dei profili disponibili: profili generici integrati + profili importati
/// (Open Fixture Library, file utente).
public final class FixtureLibrary: @unchecked Sendable {
    private var profiles: [String: FixtureProfile] = [:]
    private let lock = NSLock()

    public init(includeBuiltins: Bool = true) {
        if includeBuiltins { BuiltinFixtures.all.forEach { add($0) } }
    }

    public func add(_ p: FixtureProfile) {
        lock.lock(); defer { lock.unlock() }
        profiles[p.id] = p
    }

    public func remove(id: String) {
        lock.lock(); defer { lock.unlock() }
        profiles[id] = nil
    }

    public func profile(id: String) -> FixtureProfile? {
        lock.lock(); defer { lock.unlock() }
        return profiles[id]
    }

    public var all: [FixtureProfile] {
        lock.lock(); defer { lock.unlock() }
        return profiles.values.sorted { ($0.manufacturer, $0.model) < ($1.manufacturer, $1.model) }
    }

    public func search(_ text: String) -> [FixtureProfile] {
        let q = text.lowercased().trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return all }
        return all.filter { $0.displayName.lowercased().contains(q) || $0.category.displayName.lowercased().contains(q) }
    }

    /// Salva i profili non integrati in una cartella (uno per file JSON).
    public func saveUserProfiles(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        for p in all where p.source != "builtin" {
            let name = p.id.replacingOccurrences(of: "/", with: "_") + ".json"
            try enc.encode(p).write(to: directory.appendingPathComponent(name))
        }
    }

    /// Carica i profili salvati in precedenza con `saveUserProfiles`.
    public func loadUserProfiles(from directory: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let dec = JSONDecoder()
        for f in files where f.pathExtension == "json" {
            if let data = try? Data(contentsOf: f), let p = try? dec.decode(FixtureProfile.self, from: data) {
                add(p)
            }
        }
    }
}

/// Profili generici integrati: coprono le tipologie più comuni, dall'entry level al professionale.
/// Per modelli specifici si importa dalla Open Fixture Library.
public enum BuiltinFixtures {
    typealias C = ChannelDefinition

    public static let dimmer = FixtureProfile(
        id: "generic/dimmer", manufacturer: "Generico", model: "Dimmer 1ch", category: .dimmer,
        modes: [FixtureMode(name: "1ch", channels: [C("Dimmer", .intensity)])])

    public static let rgbPar = FixtureProfile(
        id: "generic/rgb-par", manufacturer: "Generico", model: "PAR LED RGB", category: .par,
        modes: [
            FixtureMode(name: "3ch", channels: [C("Rosso", .red), C("Verde", .green), C("Blu", .blue)]),
            FixtureMode(name: "7ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green), C("Blu", .blue),
                                                C("Strobo", .strobe), C("Modo", .control), C("Velocità", .speed)]),
        ])

    public static let rgbwPar = FixtureProfile(
        id: "generic/rgbw-par", manufacturer: "Generico", model: "PAR LED RGBW", category: .par,
        modes: [
            FixtureMode(name: "4ch", channels: [C("Rosso", .red), C("Verde", .green), C("Blu", .blue), C("Bianco", .white)]),
            FixtureMode(name: "8ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green), C("Blu", .blue),
                                                C("Bianco", .white), C("Strobo", .strobe), C("Modo", .control), C("Velocità", .speed)]),
        ])

    public static let rgbwauvPar = FixtureProfile(
        id: "generic/rgbwauv-par", manufacturer: "Generico", model: "PAR LED RGBWA+UV", category: .par,
        modes: [FixtureMode(name: "8ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green), C("Blu", .blue),
                                                     C("Bianco", .white), C("Ambra", .amber), C("UV", .uv), C("Strobo", .strobe)])])

    public static let movingHeadSpot = FixtureProfile(
        id: "generic/moving-spot", manufacturer: "Generico", model: "Testa mobile Spot", category: .spot,
        modes: [FixtureMode(name: "16ch", channels: [
            C("Pan", .pan, default: 128), C("Pan fine", .panFine), C("Tilt", .tilt, default: 128), C("Tilt fine", .tiltFine),
            C("Velocità P/T", .panTiltSpeed),
            C("Dimmer", .intensity),
            C("Shutter", .shutter, default: 255, strobeOpen: 255, strobeMin: 16, strobeMax: 131),
            C("Ruota colori", .colorWheel, slots: [
                WheelSlot(dmxValue: 0, name: "Bianco", color: .white),
                WheelSlot(dmxValue: 10, name: "Rosso", color: .red),
                WheelSlot(dmxValue: 20, name: "Arancio", color: .orange),
                WheelSlot(dmxValue: 30, name: "Giallo", color: .yellow),
                WheelSlot(dmxValue: 40, name: "Verde", color: .green),
                WheelSlot(dmxValue: 50, name: "Ciano", color: .cyan),
                WheelSlot(dmxValue: 60, name: "Blu", color: .blue),
                WheelSlot(dmxValue: 70, name: "Magenta", color: .magenta),
                WheelSlot(dmxValue: 80, name: "Viola", color: .purple),
            ]),
            C("Gobo", .gobo), C("Rotazione gobo", .goboRotation), C("Prisma", .prism),
            C("Fuoco", .focus, default: 128), C("Zoom", .zoom, default: 128), C("Frost", .frost),
            C("Controllo", .control), C("Effetti", .effect),
        ])])

    public static let movingHeadWash = FixtureProfile(
        id: "generic/moving-wash", manufacturer: "Generico", model: "Testa mobile Wash RGBW", category: .wash,
        modes: [FixtureMode(name: "14ch", channels: [
            C("Pan", .pan, default: 128), C("Pan fine", .panFine), C("Tilt", .tilt, default: 128), C("Tilt fine", .tiltFine),
            C("Velocità P/T", .panTiltSpeed),
            C("Dimmer", .intensity), C("Dimmer fine", .intensityFine),
            C("Strobo", .strobe),
            C("Rosso", .red), C("Verde", .green), C("Blu", .blue), C("Bianco", .white),
            C("Zoom", .zoom, default: 128), C("Controllo", .control),
        ])])

    public static let beam = FixtureProfile(
        id: "generic/moving-beam", manufacturer: "Generico", model: "Testa mobile Beam", category: .beam,
        modes: [FixtureMode(name: "12ch", channels: [
            C("Pan", .pan, default: 128), C("Tilt", .tilt, default: 128),
            C("Ruota colori", .colorWheel, slots: [
                WheelSlot(dmxValue: 0, name: "Bianco", color: .white),
                WheelSlot(dmxValue: 8, name: "Rosso", color: .red),
                WheelSlot(dmxValue: 16, name: "Verde", color: .green),
                WheelSlot(dmxValue: 24, name: "Blu", color: .blue),
                WheelSlot(dmxValue: 32, name: "Giallo", color: .yellow),
                WheelSlot(dmxValue: 40, name: "Magenta", color: .magenta),
                WheelSlot(dmxValue: 48, name: "Ciano", color: .cyan),
                WheelSlot(dmxValue: 56, name: "Arancio", color: .orange),
            ]),
            C("Shutter", .shutter, default: 255, strobeOpen: 255, strobeMin: 10, strobeMax: 250),
            C("Dimmer", .intensity), C("Gobo", .gobo), C("Prisma", .prism), C("Rotazione prisma", .effect),
            C("Fuoco", .focus, default: 128), C("Frost", .frost), C("Velocità P/T", .panTiltSpeed), C("Controllo", .control),
        ])], panRange: 540, tiltRange: 270)

    public static let ledBar = FixtureProfile(
        id: "generic/led-bar-rgb", manufacturer: "Generico", model: "Barra LED RGB", category: .ledBar,
        modes: [FixtureMode(name: "4ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green), C("Blu", .blue)])])

    public static let strobe = FixtureProfile(
        id: "generic/strobe", manufacturer: "Generico", model: "Strobo", category: .strobe,
        modes: [FixtureMode(name: "2ch", channels: [C("Dimmer", .intensity), C("Velocità strobo", .strobe)])])

    public static let tunableWhite = FixtureProfile(
        id: "generic/tunable-white", manufacturer: "Generico", model: "LED bianco variabile (CW/WW)", category: .wash,
        modes: [FixtureMode(name: "3ch", channels: [C("Dimmer", .intensity), C("Bianco caldo", .warmWhite), C("Bianco freddo", .coldWhite)])])

    public static let cmySpot = FixtureProfile(
        id: "generic/cmy-profile", manufacturer: "Generico", model: "Spot CMY professionale", category: .spot,
        modes: [FixtureMode(name: "20ch", channels: [
            C("Pan", .pan, default: 128), C("Pan fine", .panFine), C("Tilt", .tilt, default: 128), C("Tilt fine", .tiltFine),
            C("Ciano", .cyan), C("Magenta", .magenta), C("Giallo", .yellow), C("CTO", .colorTemperature),
            C("Shutter", .shutter, default: 255, strobeOpen: 255, strobeMin: 32, strobeMax: 63),
            C("Dimmer", .intensity), C("Dimmer fine", .intensityFine),
            C("Gobo", .gobo), C("Rotazione gobo", .goboRotation), C("Prisma", .prism), C("Iride", .iris),
            C("Zoom", .zoom, default: 128), C("Fuoco", .focus, default: 128), C("Frost", .frost),
            C("Velocità P/T", .panTiltSpeed), C("Controllo", .control),
        ])], panRange: 540, tiltRange: 265)

    public static let par64 = FixtureProfile(
        id: "generic/par64", manufacturer: "Generico", model: "PAR 64 a incandescenza (1000 W)", category: .dimmer,
        modes: [FixtureMode(name: "1ch", channels: [C("Dimmer", .intensity)])])

    public static let fresnel = FixtureProfile(
        id: "generic/fresnel", manufacturer: "Generico", model: "Fresnel alogeno teatrale", category: .dimmer,
        modes: [FixtureMode(name: "1ch", channels: [C("Dimmer", .intensity)])])

    public static let profileSpot = FixtureProfile(
        id: "generic/profile-led", manufacturer: "Generico", model: "Sagomatore LED (profile)", category: .spot,
        modes: [FixtureMode(name: "6ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green),
                                                     C("Blu", .blue), C("Bianco", .white), C("Strobo", .strobe)])])

    public static let blinder = FixtureProfile(
        id: "generic/blinder", manufacturer: "Generico", model: "Blinder 2 lampade", category: .dimmer,
        modes: [FixtureMode(name: "2ch", channels: [C("Lampada 1", .intensity), C("Lampada 2", .intensity)])])

    public static let pixelTube = FixtureProfile(
        id: "generic/pixel-tube", manufacturer: "Generico", model: "Tubo LED RGB", category: .pixel,
        modes: [FixtureMode(name: "5ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green),
                                                     C("Blu", .blue), C("Strobo", .strobe)])])

    /// Barra/tubo a pixel: `cells` celle RGB indipendenti (+ dimmer generale opzionale).
    public static func pixelBar(id: String, model: String, cells: Int, category: FixtureCategory = .pixel,
                                withDimmer: Bool = true) -> FixtureProfile {
        var ch: [ChannelDefinition] = withDimmer ? [C("Dimmer", .intensity)] : []
        for i in 0..<cells {
            ch.append(ChannelDefinition("Rosso \(i + 1)", .red, cell: i))
            ch.append(ChannelDefinition("Verde \(i + 1)", .green, cell: i))
            ch.append(ChannelDefinition("Blu \(i + 1)", .blue, cell: i))
        }
        return FixtureProfile(id: id, manufacturer: "Generico", model: model, category: category,
                              modes: [FixtureMode(name: "\(ch.count)ch", channels: ch)])
    }

    public static let pixelBar8 = pixelBar(id: "generic/pixel-bar-8", model: "Barra LED pixel (8 celle RGB)", cells: 8, category: .ledBar)
    public static let pixelTube16 = pixelBar(id: "generic/pixel-tube-16", model: "Tubo LED pixel (16 celle RGB)", cells: 16)

    public static let smartBulb = FixtureProfile(
        id: "generic/smart-bulb", manufacturer: "Generico", model: "Lampadina RGB (DMX / smart)", category: .smartBulb,
        modes: [FixtureMode(name: "4ch", channels: [C("Dimmer", .intensity), C("Rosso", .red), C("Verde", .green), C("Blu", .blue)])])

    public static let laser = FixtureProfile(
        id: "generic/laser-rgb", manufacturer: "Generico", model: "Laser RGB DMX", category: .laser,
        modes: [FixtureMode(name: "6ch", channels: [C("Modo", .control), C("Dimmer", .intensity), C("Rosso", .red),
                                                     C("Verde", .green), C("Blu", .blue), C("Effetto", .effect)])])

    public static let all: [FixtureProfile] = [
        dimmer, par64, fresnel, blinder, rgbPar, rgbwPar, rgbwauvPar, ledBar, pixelTube, strobe, tunableWhite,
        profileSpot, smartBulb, laser, movingHeadSpot, movingHeadWash, beam, cmySpot, pixelBar8, pixelTube16,
    ]
}

/// Tipi di luce pronti da inserire sullo stage con un click.
public struct LightPreset: Hashable, Sendable, Identifiable {
    public var id: String { name }
    public var name: String
    public var profileID: String
    public var modeName: String
    public var shape: FixtureShape
    public var mount: FixtureMount
    public var aim: FixtureAim?
    /// Profondità suggerita in pianta (0 = fondo, 1 = bordo palco, > 1 = pubblico).
    public var suggestedDepth: Double

    public static let all: [LightPreset] = [
        LightPreset(name: "PAR LED RGBW", profileID: BuiltinFixtures.rgbwPar.id, modeName: "8ch", shape: .par, mount: .truss, aim: nil, suggestedDepth: 0.75),
        LightPreset(name: "Wash frontale (FOH)", profileID: BuiltinFixtures.rgbwauvPar.id, modeName: "8ch", shape: .par, mount: .truss, aim: .stageCenter, suggestedDepth: 1.6),
        LightPreset(name: "Controluce (rim light)", profileID: BuiltinFixtures.rgbwPar.id, modeName: "8ch", shape: .par, mount: .truss, aim: .stageCenter, suggestedDepth: 0.03),
        LightPreset(name: "Lampada calda a incandescenza (PAR 64)", profileID: BuiltinFixtures.par64.id, modeName: "1ch", shape: .par, mount: .truss, aim: nil, suggestedDepth: 0.6),
        LightPreset(name: "Fresnel teatrale", profileID: BuiltinFixtures.fresnel.id, modeName: "1ch", shape: .fresnel, mount: .truss, aim: nil, suggestedDepth: 1.3),
        LightPreset(name: "Sagomatore (profile)", profileID: BuiltinFixtures.profileSpot.id, modeName: "6ch", shape: .profile, mount: .truss, aim: nil, suggestedDepth: 1.8),
        LightPreset(name: "Strobo", profileID: BuiltinFixtures.strobe.id, modeName: "2ch", shape: .strobe, mount: .truss, aim: .audience, suggestedDepth: 0.4),
        LightPreset(name: "Blinder", profileID: BuiltinFixtures.blinder.id, modeName: "2ch", shape: .blinder, mount: .floor, aim: .audience, suggestedDepth: 0.95),
        LightPreset(name: "Barra LED", profileID: BuiltinFixtures.ledBar.id, modeName: "4ch", shape: .bar, mount: .floor, aim: .backdrop, suggestedDepth: 0.05),
        LightPreset(name: "Tubo LED", profileID: BuiltinFixtures.pixelTube.id, modeName: "5ch", shape: .tube, mount: .stand, aim: nil, suggestedDepth: 0.1),
        LightPreset(name: "Barra LED pixel (8 celle)", profileID: BuiltinFixtures.pixelBar8.id, modeName: "25ch", shape: .bar, mount: .floor, aim: .audience, suggestedDepth: 0.95),
        LightPreset(name: "Tubo LED pixel (16 celle)", profileID: BuiltinFixtures.pixelTube16.id, modeName: "49ch", shape: .tube, mount: .stand, aim: nil, suggestedDepth: 0.1),
        LightPreset(name: "Lampadina (festone)", profileID: BuiltinFixtures.smartBulb.id, modeName: "4ch", shape: .bulb, mount: .truss, aim: .down, suggestedDepth: 1.2),
        LightPreset(name: "Testa mobile Spot", profileID: BuiltinFixtures.movingHeadSpot.id, modeName: "16ch", shape: .movingHead, mount: .truss, aim: nil, suggestedDepth: 0.35),
        LightPreset(name: "Testa mobile Wash", profileID: BuiltinFixtures.movingHeadWash.id, modeName: "14ch", shape: .movingHead, mount: .truss, aim: nil, suggestedDepth: 0.55),
        LightPreset(name: "Testa mobile Beam (a terra)", profileID: BuiltinFixtures.beam.id, modeName: "12ch", shape: .movingHead, mount: .floor, aim: nil, suggestedDepth: 0.08),
        LightPreset(name: "Spot CMY professionale", profileID: BuiltinFixtures.cmySpot.id, modeName: "20ch", shape: .movingHead, mount: .truss, aim: nil, suggestedDepth: 0.2),
        LightPreset(name: "Laser", profileID: BuiltinFixtures.laser.id, modeName: "6ch", shape: .laser, mount: .floor, aim: .audience, suggestedDepth: 0.02),
    ]
}
