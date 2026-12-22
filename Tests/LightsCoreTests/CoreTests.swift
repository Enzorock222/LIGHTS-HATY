import XCTest
@testable import LightsCore
@testable import LightsAudio
@testable import LightsOutput
@testable import LightsOSC

private func resource(_ name: String) throws -> Data {
    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Resources")
    return try Data(contentsOf: dir.appendingPathComponent(name))
}

private func sampleShow(library: FixtureLibrary) -> Show {
    var show = Show(name: "Test", duration: 60, bpm: 120)
    for i in 0..<4 {
        show.fixtures.append(PatchedFixture(name: "PAR \(i + 1)", profileID: BuiltinFixtures.rgbwPar.id, modeName: "8ch",
                                            position: .init(x: Double(i) / 3, y: 0.8)))
    }
    for i in 0..<2 {
        show.fixtures.append(PatchedFixture(name: "Spot \(i + 1)", profileID: BuiltinFixtures.movingHeadSpot.id, modeName: "16ch",
                                            position: .init(x: 0.3 + 0.4 * Double(i), y: 0.2)))
    }
    Patcher.autoPatch(&show.fixtures, library: library)
    return show
}

final class CoreTests: XCTestCase {
    func testColorHSV() {
        XCTAssertEqual(RGB.hsv(0, 1, 1), .red)
        XCTAssertEqual(RGB(hex: "#00FF00"), .green)
        XCTAssertEqual(RGB.red.hex, "#FF0000")
    }

    func testAutoPatchNoConflicts() {
        let lib = FixtureLibrary()
        let show = sampleShow(library: lib)
        XCTAssertEqual(show.fixtures.map(\.address), [1, 9, 17, 25, 33, 49])
        XCTAssertTrue(Patcher.conflicts(in: show.fixtures, library: lib).isEmpty)
    }

    func testAutoPatchWrapsUniverse() {
        let lib = FixtureLibrary()
        var fx = (0..<40).map { PatchedFixture(name: "\($0)", profileID: BuiltinFixtures.movingHeadSpot.id, modeName: "16ch") }
        Patcher.autoPatch(&fx, library: lib)
        XCTAssertEqual(fx[31].universe, 1)
        XCTAssertEqual(fx[31].address, 497)
        XCTAssertEqual(fx[32].universe, 2)
        XCTAssertEqual(fx[32].address, 1)
    }

    func testBeatGrid() {
        let g = BeatGrid(bpm: 120, offset: 1)
        XCTAssertEqual(g.beatPosition(at: 2), 2, accuracy: 1e-9)
        XCTAssertEqual(g.time(ofBeat: 4), 3, accuracy: 1e-9)
        let g2 = BeatGrid(bpm: 120, beats: [0, 0.5, 1.0, 1.6])
        XCTAssertEqual(g2.beatPosition(at: 1.3), 2.5, accuracy: 1e-9)
    }

    func testEvaluateStaticAndFade() {
        let lib = FixtureLibrary()
        var show = sampleShow(library: lib)
        show.tracks = [Track(name: "T", clips: [Clip(start: 0, duration: 10, fadeIn: 2, effect: Effect(kind: .staticLook, color: .red, intensity: 1))])]
        let s1 = ShowEvaluator.evaluate(show, at: 1)
        XCTAssertEqual(s1[show.fixtures[0].id]!.intensity, 0.5, accuracy: 1e-9)
        let s2 = ShowEvaluator.evaluate(show, at: 5)
        XCTAssertEqual(s2[show.fixtures[0].id]!.color, .red)
        let s3 = ShowEvaluator.evaluate(show, at: 11)
        XCTAssertEqual(s3[show.fixtures[0].id]!.intensity, 0)
    }

    func testChaseMovesAcrossFixtures() {
        let lib = FixtureLibrary()
        var show = sampleShow(library: lib)
        let g = FixtureGroup(name: "PAR", fixtureIDs: Array(show.fixtures.prefix(4).map(\.id)))
        show.groups = [g]
        show.tracks = [Track(name: "Chase", groupID: g.id, clips: [Clip(start: 0, duration: 10, effect: Effect(kind: .chase, color: .blue, periodBeats: 1))])]
        for beat in 0..<4 {
            let st = ShowEvaluator.evaluate(show, at: Double(beat) * 0.5 + 0.1)
            let lit = g.fixtureIDs.enumerated().filter { st[$0.element]!.intensity > 0.5 }.map(\.offset)
            XCTAssertEqual(lit, [beat])
        }
    }

    func testRendererRGBW() {
        let r = DMXRenderer()
        let mode = BuiltinFixtures.rgbwPar.mode(named: "8ch")!
        let v = r.channelValues(mode: mode, state: FixtureState(intensity: 1, color: .white), time: 0)
        // Dimmer, R, G, B, W ...: il bianco puro va tutto sul canale W
        XCTAssertEqual(Array(v.prefix(5)), [255, 0, 0, 0, 255])
        let v2 = r.channelValues(mode: mode, state: FixtureState(intensity: 0.5, color: .red), time: 0)
        XCTAssertEqual(Array(v2.prefix(5)), [128, 255, 0, 0, 0])
    }

    func testRendererNoDimmerScalesColor() {
        let r = DMXRenderer()
        let mode = BuiltinFixtures.rgbPar.mode(named: "3ch")!
        let v = r.channelValues(mode: mode, state: FixtureState(intensity: 0.5, color: .blue), time: 0)
        XCTAssertEqual(v, [0, 0, 128])
    }

    func testRendererColorWheelAndPan() {
        let r = DMXRenderer()
        let mode = BuiltinFixtures.movingHeadSpot.mode(named: "16ch")!
        let v = r.channelValues(mode: mode, state: FixtureState(intensity: 1, color: RGB(0.1, 0.9, 0.1), pan: 1, tilt: 0), time: 0)
        XCTAssertEqual(v[0], 255) // pan coarse
        XCTAssertEqual(v[1], 255) // pan fine
        XCTAssertEqual(v[2], 0)   // tilt
        XCTAssertEqual(v[7], 40)  // ruota colori: verde
    }

    func testCMY() {
        let mode = BuiltinFixtures.cmySpot.modes[0]
        let mix = ColorMixer.mix(.red, for: mode)
        XCTAssertEqual(mix[.cyan]!, 0, accuracy: 1e-9)
        XCTAssertEqual(mix[.magenta]!, 1, accuracy: 1e-9)
        XCTAssertEqual(mix[.yellow]!, 1, accuracy: 1e-9)
    }

    func testRenderUniverse() {
        let lib = FixtureLibrary()
        var show = sampleShow(library: lib)
        show.tracks = [Track(name: "T", clips: [Clip(start: 0, duration: 10, effect: Effect(kind: .staticLook, color: .red, intensity: 1))])]
        let st = ShowEvaluator.evaluate(show, at: 1)
        let u = DMXRenderer().render(show: show, states: st, library: lib, time: 1)
        XCTAssertEqual(u.keys.sorted(), [1])
        XCTAssertEqual(Array(u[1]![0..<5]), [255, 255, 0, 0, 0])
        XCTAssertEqual(Array(u[1]![8..<13]), [255, 255, 0, 0, 0])
    }

    func testRemapOneClick() {
        let lib = FixtureLibrary()
        let show = sampleShow(library: lib)
        let out = Remapper.replaceProfile(in: show, fromID: BuiltinFixtures.rgbwPar.id, to: BuiltinFixtures.rgbPar, modeName: "3ch", library: lib)
        XCTAssertEqual(out.fixtures.filter { $0.profileID == BuiltinFixtures.rgbPar.id }.count, 4)
        XCTAssertEqual(out.fixtures.map(\.address), [1, 4, 7, 10, 13, 29])
        XCTAssertEqual(out.fixtures.map(\.id), show.fixtures.map(\.id)) // la programmazione resta valida
    }

    func testRemapInventoryPrefersCompatible() {
        let lib = FixtureLibrary()
        let show = sampleShow(library: lib)
        let inventory = [
            InventoryItem(profileID: BuiltinFixtures.dimmer.id, modeName: "1ch", quantity: 10),
            InventoryItem(profileID: BuiltinFixtures.movingHeadWash.id, modeName: "14ch", quantity: 2),
            InventoryItem(profileID: BuiltinFixtures.rgbPar.id, modeName: "7ch", quantity: 3),
        ]
        let r = Remapper.remap(show: show, inventory: inventory, library: lib)
        let spots = r.assignments.filter { $0.fromProfileID == BuiltinFixtures.movingHeadSpot.id }
        XCTAssertEqual(Set(spots.compactMap(\.toProfileID)), [BuiltinFixtures.movingHeadWash.id])
        let pars = r.assignments.filter { $0.fromProfileID == BuiltinFixtures.rgbwPar.id }
        XCTAssertEqual(pars.filter { $0.toProfileID == BuiltinFixtures.rgbPar.id }.count, 3)
        XCTAssertEqual(pars.filter { $0.toProfileID == BuiltinFixtures.dimmer.id }.count, 1)
        XCTAssertTrue(Patcher.conflicts(in: r.show.fixtures, library: lib).isEmpty)
    }

    func testShowRoundTrip() throws {
        let lib = FixtureLibrary()
        var show = sampleShow(library: lib)
        show.tracks = [Track(name: "T", clips: [Clip(start: 0, duration: 3, effect: Effect(kind: .rainbow))])]
        show.embedProfiles(from: lib)
        let back = try Show.decode(show.encoded())
        XCTAssertEqual(back, show)
        XCTAssertEqual(back.embeddedProfiles.count, 2)
    }
}

final class OFLTests: XCTestCase {
    func testImportMacAura() throws {
        let p = try OFLImporter.importFixture(data: resource("martin_mac-aura.json"), manufacturerKey: "martin", manufacturerName: "Martin", fixtureKey: "mac-aura")
        XCTAssertEqual(p.id, "ofl/martin/mac-aura")
        XCTAssertEqual(p.model, "MAC Aura")
        let m = p.modes[0]
        let caps = m.capabilities
        XCTAssertTrue(caps.hasPanTilt)
        XCTAssertTrue(caps.hasFinePosition)
        XCTAssertEqual(caps.colorMixing, .rgbw)
        XCTAssertEqual(m.channels[0].kind, .shutter)
        XCTAssertEqual(m.channels[1].kind, .intensity)
        XCTAssertEqual(p.category, .wash)
    }

    func testImportRobinSpotWheel() throws {
        let p = try OFLImporter.importFixture(data: resource("robe_robin-600e-spot.json"), manufacturerKey: "robe")
        let m = p.modes[0]
        XCTAssertEqual(m.capabilities.colorMixing, .cmy)
        let wheel = m.channels.first { $0.kind == .colorWheel }
        XCTAssertNotNil(wheel?.slots)
        XCTAssertGreaterThan(wheel?.slots?.count ?? 0, 4)
        XCTAssertEqual(p.category, .spot)
    }

    func testImportCameoPar() throws {
        let p = try OFLImporter.importFixture(data: resource("cameo_flat-pro-18.json"), manufacturerKey: "cameo")
        XCTAssertEqual(p.category, .par)
        let eight = p.modes.first { $0.channels.count == 8 }!
        XCTAssertEqual(eight.capabilities.colorMixing, .rgbwa)
        XCTAssertTrue(eight.capabilities.hasStrobe)
    }
}

final class ProtocolTests: XCTestCase {
    func testArtNetPacket() {
        let p = ArtNet.dmxPacket(universe: 0x123, data: [1, 2, 3], sequence: 7)
        XCTAssertEqual(Array(p[0..<8]), Array("Art-Net".utf8) + [0])
        XCTAssertEqual(p[8], 0x00); XCTAssertEqual(p[9], 0x50)
        XCTAssertEqual(p[12], 7)
        XCTAssertEqual(p[14], 0x23); XCTAssertEqual(p[15], 0x01)
        XCTAssertEqual(p[16], 0); XCTAssertEqual(p[17], 4) // lunghezza pari
        XCTAssertEqual(p.count, 18 + 4)
    }

    func testSACNPacket() {
        let p = SACN.dataPacket(universe: 5, data: [UInt8](repeating: 9, count: 512), sequence: 3, cid: [UInt8](repeating: 1, count: 16))
        XCTAssertEqual(p.count, 638)
        XCTAssertEqual(Array(p[16..<18]), [0x72, 0x6E])
        XCTAssertEqual(Array(p[38..<40]), [0x72, 0x58])
        XCTAssertEqual(Array(p[115..<117]), [0x72, 0x0B])
        XCTAssertEqual(p[111], 3)
        XCTAssertEqual(Array(p[113..<115]), [0, 5])
        XCTAssertEqual(p[125], 0)
        XCTAssertEqual(p[126], 9)
        XCTAssertEqual(SACN.multicastAddress(universe: 258), "239.255.1.2")
    }

    func testEnttec() {
        let m = EnttecPro.dmxMessage(data: [10])
        XCTAssertEqual(m.count, 518)
        XCTAssertEqual(Array(m[0..<5]), [0x7E, 6, 0x01, 0x02, 0])
        XCTAssertEqual(m[5], 10)
        XCTAssertEqual(m.last, 0xE7)
    }

    func testOSCRoundTripAndCommands() {
        let m = OSCMessage("/haty/seek", [.float(12.5), .string("ciao"), .int(-3), .bool(true)])
        let d = OSC.decode(m.encoded())
        XCTAssertEqual(d, [m])
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/seek", [.float(12.5)])), .seek(12.5))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/play", [.string("Brano 1")])), .play("Brano 1"))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/cue/ritornello")), .cue("ritornello"))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/blackout", [.int(0)])), .blackout(false))
        XCTAssertNil(ShowCommand.parse(OSCMessage("/altro/play")))
        XCTAssertEqual(QLabClient.parseReplyNumber(#"{"status":"ok","data":12.25,"address":"/cue/1/actionElapsed"}"#), 12.25)
    }

    func testOSCLoopback() throws {
        let server = OSCServer()
        let exp = expectation(description: "ricevuto")
        server.onMessage = { m, _ in if m.address == "/haty/go" { exp.fulfill() } }
        try server.start(port: 47123)
        defer { server.stop() }
        let s = try UDPSocket(broadcast: false)
        try s.send(OSCMessage("/haty/go").encoded(), to: "127.0.0.1", port: 47123)
        wait(for: [exp], timeout: 2)
    }
}

final class AudioTests: XCTestCase {
    /// Traccia sintetica: cassa a `bpm`, con una seconda metà più energica.
    func clickTrack(bpm: Double, seconds: Double, sr: Double = 44100) -> [Float] {
        let n = Int(seconds * sr)
        var x = [Float](repeating: 0, count: n)
        let period = 60 / bpm
        var t = 0.5
        var k = 0
        while t < seconds {
            let start = Int(t * sr)
            let loud: Float = t > seconds / 2 ? 1.0 : 0.25
            let accent: Float = k % 4 == 0 ? 1.0 : 0.6
            for i in 0..<Int(0.08 * sr) where start + i < n {
                let tt = Double(i) / sr
                x[start + i] += loud * accent * Float(sin(2 * .pi * 60 * tt) * exp(-tt * 40))
                x[start + i] += loud * 0.3 * Float(sin(2 * .pi * 3000 * tt) * exp(-tt * 200))
            }
            t += period
            k += 1
        }
        // un po' di rumore
        var seed: UInt32 = 1
        for i in 0..<n { seed = seed &* 1664525 &+ 1013904223; x[i] += Float(Int32(bitPattern: seed)) / Float(Int32.max) * 0.005 }
        return x
    }

    func testTempoDetection() {
        for bpm in [96.0, 120.0, 128.0, 140.0] {
            let a = AudioAnalyzer().analyze(samples: clickTrack(bpm: bpm, seconds: 30), sampleRate: 44100)
            XCTAssertEqual(a.bpm, bpm, accuracy: 1.5, "BPM atteso \(bpm), rilevato \(a.bpm)")
            XCTAssertGreaterThan(a.beats.count, Int(30 * bpm / 60) - 4)
        }
    }

    func testBeatAlignment() {
        let a = AudioAnalyzer().analyze(samples: clickTrack(bpm: 120, seconds: 20), sampleRate: 44100)
        // i battiti devono cadere vicino a 0.5 + k*0.5
        let errs = a.beats.map { b -> Double in let k = ((b - 0.5) / 0.5).rounded(); return abs(b - (0.5 + k * 0.5)) }
        XCTAssertLessThan(errs.sorted()[errs.count / 2], 0.03)
    }

    func testSectionsAndAutoProgram() {
        let a = AudioAnalyzer().analyze(samples: clickTrack(bpm: 120, seconds: 64), sampleRate: 44100)
        XCTAssertGreaterThanOrEqual(a.sections.count, 2)
        XCTAssertEqual(a.sections.last?.level, .high)
        XCTAssertNotEqual(a.sections.first?.level, .high)

        let lib = FixtureLibrary()
        var show = Show()
        for i in 0..<4 { show.fixtures.append(PatchedFixture(name: "PAR \(i)", profileID: BuiltinFixtures.rgbPar.id, modeName: "7ch", position: .init(x: Double(i) / 4, y: 0.8))) }
        show.fixtures.append(PatchedFixture(name: "Wash", profileID: BuiltinFixtures.movingHeadWash.id, modeName: "14ch"))
        Patcher.autoPatch(&show.fixtures, library: lib)
        let out = AutoProgrammer().generate(show: show, analysis: a, library: lib)
        XCTAssertFalse(out.tracks.isEmpty)
        XCTAssertTrue(out.tracks.allSatisfy { $0.name.hasPrefix(AutoProgrammer.autoPrefix) })
        XCTAssertEqual(out.beatGrid.bpm, a.bpm)
        // nel finale energico le luci devono essere accese sul battito
        let tBeat = a.beats[a.beats.count - 8] + 0.01
        let st = ShowEvaluator.evaluate(out, at: tBeat)
        XCTAssertGreaterThan(st.values.map(\.intensity).max() ?? 0, 0.8)
        // rigenerare non duplica le tracce
        let again = AutoProgrammer().generate(show: out, analysis: a, library: lib)
        XCTAssertEqual(again.tracks.count, out.tracks.count)
        XCTAssertEqual(again.groups.count, out.groups.count)
    }
}

final class StageTests: XCTestCase {
    func testOrientationRoundTrip() {
        for d in [Vec3(0, -1, 0), Vec3(1, -1, 0), Vec3(0, -1, 1), Vec3(-2, 1, -3), Vec3(0.3, 2, 0.1)] {
            let o = BeamOrientation.pointing(d)
            let dir = o.direction
            let n = d.length
            XCTAssertEqual(dir.x, d.x / n, accuracy: 1e-9)
            XCTAssertEqual(dir.y, d.y / n, accuracy: 1e-9)
            XCTAssertEqual(dir.z, d.z / n, accuracy: 1e-9)
        }
    }

    func testGeometryPositions() {
        let g = StageGeometry(StageDimensions(width: 10, depth: 6, deckHeight: 1, trussHeight: 5))
        var f = PatchedFixture(name: "A", profileID: BuiltinFixtures.rgbPar.id, modeName: "3ch", position: .init(x: 1, y: 1))
        XCTAssertEqual(g.position(of: f), Vec3(5, 6, 3))
        f.mount = .floor
        XCTAssertEqual(g.position(of: f).y, 1.15, accuracy: 1e-9)
        f.position = .init(x: 0.5, y: 2) // in mezzo al pubblico: pavimento a terra
        XCTAssertEqual(g.position(of: f).y, 0.15, accuracy: 1e-9)
        // un faro sull'americana anteriore punta verso il fondo e verso il basso
        let front = PatchedFixture(name: "F", profileID: BuiltinFixtures.rgbPar.id, modeName: "3ch", position: .init(x: 0.5, y: 1.3))
        let dir = g.baseOrientation(of: front, shape: .par).direction
        XCTAssertLessThan(dir.y, 0)
        XCTAssertLessThan(dir.z, 0)
    }

    func testOldShowFileStillOpens() throws {
        let lib = FixtureLibrary()
        var show = Show()
        show.fixtures = [PatchedFixture(name: "A", profileID: BuiltinFixtures.rgbPar.id, modeName: "3ch")]
        show.stage = nil
        var json = try JSONSerialization.jsonObject(with: show.encoded()) as! [String: Any]
        json.removeValue(forKey: "stage")
        let data = try JSONSerialization.data(withJSONObject: json)
        let back = try Show.decode(data)
        XCTAssertNil(back.stage)
        XCTAssertEqual(back.layout.venue, .club)
        XCTAssertNil(back.fixtures[0].shape)
        _ = lib
    }

    func testPresetsAndShapes() {
        let lib = FixtureLibrary()
        for p in LightPreset.all {
            let prof = lib.profile(id: p.profileID)
            XCTAssertNotNil(prof, p.name)
            XCTAssertNotNil(prof?.mode(named: p.modeName).flatMap { $0.name == p.modeName ? $0 : nil }, p.name)
        }
        XCTAssertEqual(FixtureShape.defaultShape(for: BuiltinFixtures.movingHeadWash, mode: BuiltinFixtures.movingHeadWash.modes[0]), .movingHead)
        XCTAssertEqual(FixtureShape.defaultShape(for: BuiltinFixtures.blinder, mode: nil), .blinder)
        XCTAssertEqual(FixtureShape.defaultShape(for: BuiltinFixtures.pixelTube, mode: nil), .tube)
        let band = StageLayout.band(venue: .theatre)
        XCTAssertEqual(band.dimensions, VenueKind.theatre.defaultDimensions)
        XCTAssertFalse(band.props.isEmpty)
    }
}

// MARK: - Funzioni professionali

final class ProFeatureTests: XCTestCase {
    func testShapeWingsGroupsBlocks() {
        let s = ShapeEffect(wings: 2)
        // 8 fari, 2 ali speculari: 0↔7, 3↔4
        XCTAssertEqual(s.effectiveIndex(0, of: 8).0, s.effectiveIndex(7, of: 8).0)
        XCTAssertEqual(s.effectiveIndex(3, of: 8).0, s.effectiveIndex(4, of: 8).0)
        let g = ShapeEffect(groups: 3)
        XCTAssertEqual(g.effectiveIndex(4, of: 9).0, 1)
        let b = ShapeEffect(blocks: 2)
        XCTAssertEqual(b.effectiveIndex(2, of: 8).0, b.effectiveIndex(3, of: 8).0)
        // shape intensità: fasi diverse sui fari con sfasamento 1
        let e = Effect(kind: .shape, periodBeats: 1, shape: ShapeEffect(attribute: .intensity, wave: .sawUp, phaseSpread: 1))
        let a0 = e.evaluate(progress: 0, beat: 0.25, time: 0, index: 0, count: 4).intensity ?? -1
        let a1 = e.evaluate(progress: 0, beat: 0.25, time: 0, index: 1, count: 4).intensity ?? -1
        XCTAssertEqual(a0, 0.25, accuracy: 0.01)
        XCTAssertEqual(a1, 0.0, accuracy: 0.01)
        XCTAssertTrue(Effect(kind: .shape, shape: ShapeEffect(attribute: .circle)).affectsMovement)
    }

    func testPixelCellsRenderSeparately() {
        let lib = FixtureLibrary()
        let profile = BuiltinFixtures.pixelBar8
        let mode = profile.modes[0]
        XCTAssertEqual(mode.cellCount, 8)
        XCTAssertEqual(mode.footprint, 25)
        var show = Show(name: "Pixel", duration: 10, bpm: 120)
        show.fixtures = [PatchedFixture(name: "Barra", profileID: profile.id, modeName: mode.name, position: .init(x: 0.5, y: 0.9))]
        show.tracks = [Track(name: "Pixel", clips: [Clip(start: 0, duration: 10, effect: Effect(kind: .pixel, periodBeats: 4,
                                                                                         pixel: PixelEffect(pattern: .rainbow, scale: 1, cellSpanMeters: 4)))])]
        let states = ShowEvaluator.evaluate(show, at: 1, library: lib)
        let st = states[show.fixtures[0].id]!
        XCTAssertEqual(st.cells?.count, 8)
        XCTAssertNotEqual(st.cells?.first, st.cells?.last)
        let v = DMXRenderer().channelValues(mode: mode, state: st, time: 1)
        XCTAssertEqual(v.count, 25)
        XCTAssertEqual(v[0], 255) // dimmer generale
        XCTAssertNotEqual(Array(v[1...3]), Array(v[22...24]))
        // senza celle: tutte uguali al colore generale
        let flat = DMXRenderer().channelValues(mode: mode, state: FixtureState(intensity: 1, color: .red), time: 0)
        XCTAssertEqual(flat[1], 255); XCTAssertEqual(flat[23], 0); XCTAssertEqual(flat[22], 255)
    }

    func testCueListTrackingFadeAndFollow() {
        let lib = FixtureLibrary()
        var show = sampleShow(library: lib)
        let pars = show.fixtures.prefix(4).map(\.id)
        let red = LookPalette(name: "Rosso", kind: .color, values: AttributeValues(color: .red))
        show.paletteList = [red]
        let c1 = Cue(number: 1, name: "Apertura", entries: [CueEntry(target: .fixtures(pars), paletteIDs: [red.id], values: AttributeValues(intensity: 1))], fadeTime: 0)
        let c2 = Cue(number: 2, name: "Metà", entries: [CueEntry(target: .fixtures(pars), values: AttributeValues(intensity: 0.5))], fadeTime: 2)
        let c3 = Cue(number: 3, name: "Auto", entries: [CueEntry(target: .fixtures(pars), values: AttributeValues(intensity: 0.2))], fadeTime: 0, trigger: .follow)
        var list = CueList(name: "Main", cues: [c2, c1, c3])
        show.cueListList = [list]
        var engine = CueEngine()
        let base = show.fixtures.reduce(into: [UUID: FixtureState]()) { $0[$1.id] = .off }

        engine.go(list, show: show, now: 0)
        var s = engine.apply(to: base, show: show, now: 0.1)
        XCTAssertEqual(s[pars[0]]!.intensity, 1, accuracy: 0.001)
        XCTAssertEqual(s[pars[0]]!.color, .red)

        engine.go(list, show: show, now: 10)
        s = engine.apply(to: base, show: show, now: 11)
        XCTAssertEqual(s[pars[0]]!.intensity, 0.75, accuracy: 0.01) // metà dissolvenza
        XCTAssertEqual(s[pars[0]]!.color, .red) // tracking: il rosso resta
        // follow: la cue 3 parte da sola a fine dissolvenza della 2
        engine.tick(show: show, now: 12.5)
        XCTAssertEqual(engine.currentCue(of: list)?.number, 3)
        s = engine.apply(to: base, show: show, now: 12.6)
        XCTAssertEqual(s[pars[0]]!.intensity, 0.2, accuracy: 0.001)

        // senza tracking il colore non viene ereditato
        list.tracking = false
        show.cueListList = [list]
        engine.jump(list, number: 2, show: show, now: 20)
        s = engine.apply(to: base, show: show, now: 30)
        XCTAssertEqual(s[pars[0]]!.color, FixtureState.off.color)

        engine.release(list, now: 40, fade: 0)
        s = engine.apply(to: base, show: show, now: 41)
        XCTAssertEqual(s[pars[0]]!.intensity, 0, accuracy: 0.001)

        // il file con palette e cue list si salva e si riapre; un file vecchio senza cue si apre ancora
        let reopened = try! Show.decode(show.encoded())
        XCTAssertEqual(reopened.cueListList.first?.cues.count, 3)
        XCTAssertEqual(reopened.paletteList.first?.name, "Rosso")
    }

    func testMTCDecoder() {
        var d = MTCDecoder()
        let tc = Timecode(hours: 1, minutes: 2, seconds: 3, frames: 10, rate: .fps25)
        let ev = d.feed(MTCDecoder.quarterFrames(tc))
        guard case .running(let got, let secs)? = ev.last else { return XCTFail("nessun timecode") }
        XCTAssertEqual(got, tc)
        XCTAssertEqual(secs, 3723 + 12.0 / 25, accuracy: 0.0001)
        let full = d.feed(MTCDecoder.fullFrame(Timecode(hours: 0, minutes: 1, seconds: 0, frames: 0, rate: .fps30)))
        XCTAssertEqual(full, [.locate(Timecode(hours: 0, minutes: 1, seconds: 0, frames: 0, rate: .fps30), seconds: 60)])
        // sequenza interrotta: nessun evento
        var d2 = MTCDecoder()
        XCTAssertTrue(d2.feed(Array(MTCDecoder.quarterFrames(tc).dropFirst(4))).isEmpty)
        XCTAssertEqual(Timecode.parse("01:00:00:00")?.totalSeconds, 3600)
        XCTAssertEqual(Timecode(seconds: 61.5, rate: .fps25).text, "00:01:01:12")
    }

    func testOSCCueListCommands() {
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/go")), .listGo(nil))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/go", [.string("Intro")])), .listGo("Intro"))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/go/Intro")), .listGo("Intro"))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/cue", [.string("Intro"), .int(3)])), .listJump("Intro", 3))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/cue", [.float(2.5)])), .listJump(nil, 2.5))
        XCTAssertEqual(ShowCommand.parse(OSCMessage("/haty/list/releaseall")), .releaseAll)
    }

    func testGDTFImport() throws {
        let p = try GDTFImporter.importFile(data: try resource("test_spot.gdtf"))
        XCTAssertEqual(p.manufacturer, "Haty Lab")
        XCTAssertEqual(p.model, "Test Spot 300")
        XCTAssertEqual(p.category, .spot)
        XCTAssertEqual(p.panRange, 540)
        XCTAssertEqual(p.tiltRange, 240)
        let std = try XCTUnwrap(p.mode(named: "Standard 10ch"))
        XCTAssertEqual(std.channels.map(\.kind), [.pan, .panFine, .tilt, .tiltFine, .colorWheel, .shutter, .intensity, .intensityFine, .gobo, .zoom])
        XCTAssertEqual(std.channels[0].defaultValue, 128)
        XCTAssertEqual(std.channels[9].defaultValue, 128)
        XCTAssertEqual(std.channels[5].strobeOpen, 8)
        XCTAssertEqual(std.channels[5].strobeMin, 16)
        XCTAssertEqual(std.channels[5].strobeMax, 199)
        let wheel = try XCTUnwrap(std.channels[4].slots)
        XCTAssertEqual(wheel.map(\.dmxValue), [0, 20, 40])
        let redSlot = try XCTUnwrap(wheel[1].color)
        XCTAssertGreaterThan(redSlot.r, 0.9); XCTAssertLessThan(redSlot.b, 0.3)
        let px = try XCTUnwrap(p.mode(named: "Pixel 13ch"))
        XCTAssertEqual(px.footprint, 13)
        XCTAssertEqual(px.cellCount, 4)
        XCTAssertEqual(px.channels[0].kind, .intensity)
        XCTAssertEqual(px.channels[4].kind, .red)
        XCTAssertEqual(px.channels[4].cell, 1)
        // un rosso sul faro con ruota colori sceglie il vetrino rosso
        let v = DMXRenderer().channelValues(mode: std, state: FixtureState(intensity: 1, color: .red), time: 0)
        XCTAssertEqual(v[4], 20)
        XCTAssertEqual(v[5], 8)
    }

    func testMVRImport() throws {
        let scene = try MVRImporter.importFile(data: try resource("test_rig.mvr"))
        XCTAssertEqual(scene.fixtures.count, 2)
        XCTAssertEqual(scene.profiles["test_spot.gdtf"]?.model, "Test Spot 300")
        let dx = try XCTUnwrap(scene.fixtures.first { $0.name == "Spot DX" })
        XCTAssertEqual(dx.universe, 3)
        XCTAssertEqual(dx.address, 11)
        XCTAssertEqual(dx.x, 2, accuracy: 0.001)
        XCTAssertEqual(dx.z, 6, accuracy: 0.001)
        XCTAssertEqual(MVRImporter.parseAddress("2.17").0, 2)
    }

    func testInflateStoredAndFixed() throws {
        // blocco "stored" e blocco a codici fissi (generati da zlib)
        let stored: [UInt8] = [0x01, 0x05, 0x00, 0xfa, 0xff, 0x63, 0x69, 0x61, 0x6f, 0x21]
        XCTAssertEqual(String(decoding: try Inflate.inflate(stored), as: UTF8.self), "ciao!")
        let fixed: [UInt8] = [0xcb, 0x48, 0xcd, 0xc9, 0xc9, 0x57, 0xc8, 0x40, 0x90, 0x00]
        XCTAssertEqual(String(decoding: try Inflate.inflate(fixed), as: UTF8.self), "hello hello hello")
    }
}
