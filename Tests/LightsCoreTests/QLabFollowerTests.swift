import XCTest
@testable import LightsCore
@testable import LightsOSC
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

final class QLabFollowerTests: XCTestCase {
    private func showWithSongs() -> Show {
        var s = Show(name: "Serata", duration: 600, bpm: 120)
        _ = s.addSong(SongBlock(name: "Madre Madre", start: 0, duration: 200))
        _ = s.addSong(SongBlock(name: "Il mio primo brano", start: 210, duration: 180))
        return s
    }

    func testFollowTargetMatchesSongByCueName() {
        let s = showWithSongs()
        guard case .song(let song, let i)? = s.followTarget(runningCueNames: ["Main Cue List", "il MIO primo  brano"]) else {
            return XCTFail("brano non trovato")
        }
        XCTAssertEqual(song.name, "Il mio primo brano")
        XCTAssertEqual(i, 1)
    }

    func testFollowTargetPartialNameAndIntermission() {
        let s = showWithSongs()
        if case .song(let song, _)? = s.followTarget(runningCueNames: ["01 MADRE MADRE.wav"]) {
            XCTAssertEqual(song.name, "Madre Madre")
        } else { XCTFail("nome parziale non riconosciuto") }
        if case .intermission(let song, _)? = s.followTarget(runningCueNames: ["Intermezzo"], lastSongID: s.songList[1].id) {
            XCTAssertEqual(song.name, "Il mio primo brano")
        } else { XCTFail("intermezzo non riconosciuto") }
        XCTAssertNil(s.followTarget(runningCueNames: ["Applausi", ""]))
        XCTAssertNil(Show(name: "x", duration: 10, bpm: 120).followTarget(runningCueNames: ["Madre Madre"]))
    }

    func testParseRunningCuesReply() {
        let json = #"{"status":"ok","data":[{"uniqueID":"A1","number":"1","name":"","listName":"Madre Madre.wav","type":"Audio"},{"uniqueID":"B2","number":2,"name":"Group","listName":"Group","type":"Group"}]}"#
        let cues = QLabFollower.parseRunningCues(json)
        XCTAssertEqual(cues?.count, 2)
        XCTAssertEqual(cues?[0].displayName, "Madre Madre.wav")
        XCTAssertEqual(cues?[1].number, "2")
        XCTAssertNil(QLabFollower.parseRunningCues(#"{"status":"denied"}"#))
        XCTAssertEqual(QLabFollower.cueID(fromReplyAddress: "/reply/cue_id/AB-12/actionElapsed"), "AB-12")
    }

    /// Finto QLab: server TCP che risponde in SLIP a /connect, /runningCues e /actionElapsed.
    private final class FakeQLab: @unchecked Sendable {
        let fd: Int32
        let port: UInt16
        let lock = NSLock()
        var running: [(String, String)] = []   // (uniqueID, name)
        var passcode = ""
        var received: [String] = []
        var stopped = false

        init() throws {
            let sock = socket(AF_INET, Int32(SOCK_STREAM_VALUE), 0)
            var on: Int32 = 1
            setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = 0
            a.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            _ = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
            listen(sock, 4)
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(sock, $0, &len) } }
            fd = sock
            port = UInt16(bigEndian: a.sin_port)
            let t = Thread { [self] in self.serve() }
            t.start()
        }

        func set(_ cues: [(String, String)]) { lock.lock(); running = cues; lock.unlock() }

        func serve() {
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            var dec = OSCStreamDecoder()
            var buf = [UInt8](repeating: 0, count: 4096)
            var authorized = false
            while true {
                lock.lock(); let stop = stopped; lock.unlock()
                if stop { break }
                guard !OSCServer.wait([c], ms: 50).isEmpty else { continue }
                let n = buf.withUnsafeMutableBytes { recv(c, $0.baseAddress, $0.count, 0) }
                guard n > 0 else { break }
                for p in dec.feed(Array(buf[0..<n])) {
                    for m in OSC.decode(p) {
                        lock.lock(); received.append(m.address); let pass = passcode; let cues = running; lock.unlock()
                        var reply: String
                        if m.address == "/connect" {
                            authorized = m.arguments.first?.stringValue == pass
                            reply = authorized ? #"{"status":"ok","data":"ok:view|control"}"# : #"{"status":"ok","data":"badpass"}"#
                        } else if !pass.isEmpty && !authorized {
                            reply = #"{"status":"denied"}"#
                        } else if m.address == "/runningCues" {
                            let items = cues.map { #"{"uniqueID":"\#($0.0)","number":"","name":"\#($0.1)","listName":"\#($0.1)","type":"Audio"}"# }
                            reply = #"{"status":"ok","data":["# + items.joined(separator: ",") + "]}"
                        } else if m.address.hasSuffix("/actionElapsed") {
                            reply = #"{"status":"ok","data":12.5}"#
                        } else { continue }
                        let out = OSCStreamDecoder.slip(OSCMessage("/reply" + m.address, [.string(reply)]).encoded())
                        _ = out.withUnsafeBytes { send(c, $0.baseAddress, $0.count, 0) }
                    }
                }
            }
            Glibc_close(c)
        }

        func shutdown() { lock.lock(); stopped = true; lock.unlock(); Glibc_close(fd) }
    }

    private final class Box<T>: @unchecked Sendable {
        let lock = NSLock()
        var items: [T] = []
        func add(_ x: T) { lock.lock(); items.append(x); lock.unlock() }
        var all: [T] { lock.lock(); defer { lock.unlock() }; return items }
    }

    private func waitUntil(_ timeout: Double = 3, _ cond: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end { if cond() { return true }; usleep(20_000) }
        return cond()
    }

    func testFollowerSeesRunningCuesAndElapsed() throws {
        let q = try FakeQLab()
        defer { q.shutdown() }
        q.passcode = "7700"
        q.set([("A1", "Madre Madre")])
        let f = QLabFollower(host: "127.0.0.1", port: q.port, passcode: "7700", pollInterval: 0.05)
        let cues = Box<[QLabCue]>(), elapsed = Box<(String, Double)>(), status = Box<QLabFollower.Status>()
        f.onRunningCues = { cues.add($0) }
        f.onElapsed = { elapsed.add(($0, $1)) }
        f.onStatus = { status.add($0) }
        f.start()
        defer { f.stop() }
        XCTAssertTrue(waitUntil { cues.all.last?.first?.name == "Madre Madre" })
        XCTAssertTrue(status.all.contains(.connected))
        f.requestElapsed("A1")
        XCTAssertTrue(waitUntil { elapsed.all.contains { $0.0 == "A1" && $0.1 == 12.5 } })
        q.set([])
        XCTAssertTrue(waitUntil { cues.all.last?.isEmpty == true })
    }

    func testFollowerReportsWrongPasscode() throws {
        let q = try FakeQLab()
        defer { q.shutdown() }
        q.passcode = "7700"
        let f = QLabFollower(host: "127.0.0.1", port: q.port, passcode: "1234", pollInterval: 0.05)
        let status = Box<QLabFollower.Status>()
        f.onStatus = { status.add($0) }
        f.start()
        defer { f.stop() }
        XCTAssertTrue(waitUntil { status.all.last == .denied })
    }

    func testFollowerReportsQLabNotRunning() {
        let f = QLabFollower(host: "127.0.0.1", port: 1, passcode: "", pollInterval: 0.05)
        let status = Box<QLabFollower.Status>()
        f.onStatus = { status.add($0) }
        f.start()
        defer { f.stop() }
        XCTAssertTrue(waitUntil {
            if case .disconnected? = status.all.last { return true }
            return false
        })
    }
}

#if canImport(Glibc)
private let SOCK_STREAM_VALUE = SOCK_STREAM.rawValue
private func Glibc_close(_ fd: Int32) { _ = Glibc.close(fd) }
#else
private let SOCK_STREAM_VALUE = SOCK_STREAM
private func Glibc_close(_ fd: Int32) { _ = Darwin.close(fd) }
#endif
