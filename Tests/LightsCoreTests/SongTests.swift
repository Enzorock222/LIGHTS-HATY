import XCTest
@testable import LightsCore
@testable import LightsAudio

final class SongTests: XCTestCase {
    static func clickTrack(bpm: Double, seconds: Double, sr: Double = 44100) -> [Float] {
        let n = Int(seconds * sr)
        var x = [Float](repeating: 0, count: n)
        var t = 0.5, k = 0
        while t < seconds {
            let start = Int(t * sr)
            let loud: Float = t > seconds / 2 ? 1.0 : 0.25
            let accent: Float = k % 4 == 0 ? 1.0 : 0.6
            for i in 0..<Int(0.08 * sr) where start + i < n {
                let tt = Double(i) / sr
                x[start + i] += loud * accent * Float(sin(2 * .pi * 60 * tt) * exp(-tt * 40))
            }
            t += 60 / bpm; k += 1
        }
        return x
    }

    private func show() -> Show {
        let lib = FixtureLibrary()
        var s = Show(name: "Serata", duration: 30, bpm: 120)
        for i in 0..<4 {
            s.fixtures.append(PatchedFixture(name: "PAR \(i + 1)", profileID: BuiltinFixtures.rgbwPar.id, modeName: "8ch",
                                             position: .init(x: Double(i) / 3, y: 0.8)))
        }
        Patcher.autoPatch(&s.fixtures, library: lib)
        return s
    }

    func testAddSongsExtendsShowAndKeepsOrder() {
        var s = show()
        let a = s.addSong(SongBlock(name: "MADRE MADRE", start: s.nextSongStart, duration: 200))
        let b = s.addSong(SongBlock(name: "HOPE", start: s.nextSongStart, duration: 180))
        XCTAssertEqual(a.start, 0)
        XCTAssertEqual(b.start, 202)                // 2 secondi dopo il primo
        XCTAssertGreaterThanOrEqual(s.duration, b.end)
        XCTAssertEqual(s.songList.map(\.name), ["MADRE MADRE", "HOPE"])
        XCTAssertEqual(s.song(at: 250)?.name, "HOPE")
        XCTAssertNil(s.song(at: 201))               // nello spazio tra i due brani
    }

    func testSongLookupByName() {
        var s = show()
        s.addSong(SongBlock(name: "La pioggia di Boston", start: 0, duration: 100))
        s.addSong(SongBlock(name: "Atin in Wonderland", start: 120, duration: 100))
        XCTAssertEqual(s.song(named: "LA PIOGGIA DI BOSTON")?.start, 0)
        XCTAssertEqual(s.song(named: "  atin   in wonderland ")?.start, 120)
        XCTAssertEqual(s.song(named: "wonderland")?.start, 120)   // corrispondenza parziale
        XCTAssertNil(s.song(named: "Vertigine"))
    }

    func testMoveSongCarriesClipsMarkersAndBeats() {
        var s = show()
        let a = s.addSong(SongBlock(name: "A", start: 0, duration: 60))
        s.addSong(SongBlock(name: "B", start: 70, duration: 60))
        var t = Track(name: "Tutti", groupID: nil)
        t.clips = [Clip(start: 10, duration: 5, effect: Effect(kind: .staticLook)),     // dentro A
                   Clip(start: 80, duration: 5, effect: Effect(kind: .staticLook))]     // dentro B
        s.tracks = [t]
        s.cues = [CueMarker(name: "Ritornello", time: 30), CueMarker(name: "B", time: 75)]
        s.beatGrid.beats = [1, 2, 3, 71, 72]
        s.moveSong(a.id, to: 200)
        XCTAssertEqual(s.song(a.id)?.start, 200)
        XCTAssertEqual(s.tracks[0].clips.map(\.start), [210, 80])
        XCTAssertEqual(s.cues.map(\.time).sorted(), [75, 230])
        XCTAssertEqual(s.beatGrid.beats, [71, 72, 201, 202, 203])
        XCTAssertGreaterThanOrEqual(s.duration, 260)
    }

    func testResizeSongEdges() {
        var s = show()
        let a = s.addSong(SongBlock(name: "A", start: 10, duration: 60))
        s.resizeSong(a.id, duration: 90)
        XCTAssertEqual(s.song(a.id)?.end, 100)
        s.resizeSong(a.id, start: 20)               // bordo sinistro: la fine resta ferma
        XCTAssertEqual(s.song(a.id)?.start, 20)
        XCTAssertEqual(s.song(a.id)?.end, 100)
        s.resizeSong(a.id, start: 500)              // non può superare la fine
        XCTAssertEqual(s.song(a.id)?.duration, 1)
    }

    func testSplitClip() {
        let c = Clip(start: 10, duration: 8, fadeIn: 1, fadeOut: 2, effect: Effect(kind: .pulse))
        let parts = splitClip(c, at: 14)
        XCTAssertEqual(parts?.0.start, 10); XCTAssertEqual(parts?.0.duration, 4)
        XCTAssertEqual(parts?.1.start, 14); XCTAssertEqual(parts?.1.duration, 4)
        XCTAssertEqual(parts?.0.fadeIn, 1); XCTAssertEqual(parts?.0.fadeOut, 0)
        XCTAssertEqual(parts?.1.fadeIn, 0); XCTAssertEqual(parts?.1.fadeOut, 2)
        XCTAssertNotEqual(parts?.0.id, parts?.1.id)
        XCTAssertNil(splitClip(c, at: 30))
    }

    func testIntermissionStates() {
        var s = show()
        let g = FixtureGroup(name: "Sinistra", fixtureIDs: [s.fixtures[0].id, s.fixtures[1].id])
        s.groups = [g]
        let look = IntermissionLook(color: .blue, intensity: 0.4, groupID: g.id)
        let st = s.intermissionStates(look)
        XCTAssertEqual(st[s.fixtures[0].id]?.intensity, 0.4)
        XCTAssertEqual(st[s.fixtures[0].id]?.color, .blue)
        XCTAssertEqual(st[s.fixtures[3].id]?.intensity, 0)
    }

    func testSongsSurviveFileRoundTrip() throws {
        var s = show()
        s.addSong(SongBlock(name: "HOPE", start: 5, duration: 100, audioFilePath: "/tmp/hope.mp3",
                            intermission: IntermissionLook(name: "INTERMEZZO", color: .red, intensity: 0.2)))
        let back = try Show.decode(s.encoded())
        XCTAssertEqual(back.songList, s.songList)
        // un file vecchio senza brani si apre ancora
        let old = try Show.decode(show().encoded())
        XCTAssertTrue(old.songList.isEmpty)
    }

    func testAutoProgramOneSongLeavesOthersIntact() {
        var s = show()
        let a = s.addSong(SongBlock(name: "A", start: 0, duration: 20))
        let b = s.addSong(SongBlock(name: "B", start: 30, duration: 20))
        let lib = FixtureLibrary()
        let audio = Self.clickTrack(bpm: 120, seconds: 20)
        let analysis = AudioAnalyzer().analyze(samples: audio, sampleRate: 44100)
        s = AutoProgrammer().generate(show: s, analysis: analysis, library: lib, into: a)
        let clipsInA = s.tracks.flatMap(\.clips).filter { a.contains($0.start) }.count
        XCTAssertGreaterThan(clipsInA, 0)
        s = AutoProgrammer().generate(show: s, analysis: analysis, library: lib, into: b)
        let all = s.tracks.flatMap(\.clips)
        XCTAssertEqual(all.filter { a.contains($0.start) }.count, clipsInA, "programmare B non deve toccare A")
        XCTAssertGreaterThan(all.filter { b.contains($0.start) }.count, 0)
        XCTAssertTrue(all.allSatisfy { $0.end <= 50.0001 })
        // nessun gruppo automatico duplicato
        let names = s.groups.map(\.name)
        XCTAssertEqual(names.count, Set(names).count)
        // i battiti stanno in entrambi i brani
        XCTAssertTrue(s.beatGrid.beats.contains { a.contains($0) })
        XCTAssertTrue(s.beatGrid.beats.contains { b.contains($0) })
    }
}
