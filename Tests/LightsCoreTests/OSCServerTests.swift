import XCTest
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import LightsOSC

/// Prove reali di ricezione: i pacchetti viaggiano davvero sulla rete locale del computer.
final class OSCServerTests: XCTestCase {

    // MARK: Decodifica

    func testStreamDecoderSLIP() {
        let p1 = OSCMessage("/haty/play", [.string("Brano")]).encoded()
        let p2 = OSCMessage("/haty/stop").encoded()
        var bytes = OSCStreamDecoder.slip(p1) + OSCStreamDecoder.slip(p2)
        bytes.insert(0xC0, at: 0) // doppio END iniziale, come in OSC 1.1
        var d = OSCStreamDecoder()
        // consegnato a pezzi, come può succedere con TCP
        var packets: [[UInt8]] = []
        packets += d.feed(Array(bytes[0..<7]))
        packets += d.feed(Array(bytes[7...]))
        XCTAssertEqual(packets, [p1, p2])
    }

    func testStreamDecoderSLIPEscapes() {
        let payload: [UInt8] = Array("/haty/x".utf8) + [0, 0xC0, 0xDB, 0]
        var d = OSCStreamDecoder()
        XCTAssertEqual(d.feed(OSCStreamDecoder.slip(payload)), [payload])
    }

    func testStreamDecoderLengthPrefixed() {
        let p = OSCMessage("/haty/go").encoded()
        let n = UInt32(p.count)
        let framed: [UInt8] = [UInt8(n >> 24), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)] + p
        var d = OSCStreamDecoder()
        XCTAssertEqual(d.feed(Array(framed[0..<3])), [])
        XCTAssertEqual(d.feed(Array(framed[3...]) + framed), [p, p])
    }

    func testTextMessages() {
        let m = OSC.decodeText("/haty/play \"Il mio brano\"")
        XCTAssertEqual(m?.address, "/haty/play")
        XCTAssertEqual(m?.arguments.first?.stringValue, "Il mio brano")
        XCTAssertEqual(ShowCommand.parse(m!), .play("Il mio brano"))
        XCTAssertEqual(OSC.decodeText("/haty/seek 12.5\n").flatMap { ShowCommand.parse($0) }, .seek(12.5))
        XCTAssertEqual(OSC.decodeAny(Array("/haty/stop".utf8)).first.flatMap { ShowCommand.parse($0) }, .stop)
        XCTAssertNil(OSC.decodeText("ciao"))
    }

    // MARK: Ricezione reale

    /// true se il sistema ha l'IPv6 (sul Mac sì; in alcuni contenitori Linux no).
    private var hasIPv6: Bool {
        let fd = socket(AF_INET6, Int32(SOCK_DGRAM_VALUE), 0)
        guard fd >= 0 else { return false }
        close(fd)
        return true
    }

    private func freePort() -> UInt16 { UInt16.random(in: 40000...59000) }

    private final class Inbox: @unchecked Sendable {
        let lock = NSLock()
        var items: [(OSCMessage, String)] = []
        var unknown: [String] = []
        func add(_ m: OSCMessage, _ f: String) { lock.lock(); items.append((m, f)); lock.unlock() }
        func addUnknown(_ s: String) { lock.lock(); unknown.append(s); lock.unlock() }
        func wait(count: Int, timeout: Double = 3) -> [(OSCMessage, String)] {
            let end = Date().addingTimeInterval(timeout)
            while Date() < end {
                lock.lock(); let c = items.count; lock.unlock()
                if c >= count { break }
                usleep(20_000)
            }
            lock.lock(); defer { lock.unlock() }
            return items
        }
    }

    private func startServer(port: UInt16) throws -> (OSCServer, Inbox) {
        let s = OSCServer()
        let inbox = Inbox()
        s.onMessage = { m, f in inbox.add(m, f) }
        s.onUnrecognized = { p, _ in inbox.addUnknown(p) }
        try s.start(port: port)
        return (s, inbox)
    }

    /// Invia byte a host:porta (IPv4 o IPv6) con UDP o TCP.
    private func send(_ bytes: [UInt8], host: String, port: UInt16, tcp: Bool) -> Bool {
        var hints = addrinfo()
        #if canImport(Glibc)
        hints.ai_socktype = Int32(tcp ? SOCK_STREAM.rawValue : SOCK_DGRAM.rawValue)
        #else
        hints.ai_socktype = tcp ? SOCK_STREAM : SOCK_DGRAM
        #endif
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let ai = res else { return false }
        defer { freeaddrinfo(res) }
        let fd = socket(ai.pointee.ai_family, ai.pointee.ai_socktype, ai.pointee.ai_protocol)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if tcp {
            guard connect(fd, ai.pointee.ai_addr, ai.pointee.ai_addrlen) == 0 else { return false }
            let n = bytes.withUnsafeBytes { Glibc_or_Darwin_send(fd, $0.baseAddress, $0.count) }
            usleep(100_000)
            return n == bytes.count
        }
        let n = bytes.withUnsafeBytes { sendto(fd, $0.baseAddress, $0.count, 0, ai.pointee.ai_addr, ai.pointee.ai_addrlen) }
        return n == bytes.count
    }

    func testReceivesUDPOnIPv4AndIPv6() throws {
        let port = freePort()
        let (server, inbox) = try startServer(port: port)
        defer { server.stop() }
        XCTAssertTrue(send(OSCMessage("/haty/play", [.string("A")]).encoded(), host: "127.0.0.1", port: port, tcp: false))
        _ = send(OSCMessage("/haty/stop").encoded(), host: "::1", port: port, tcp: false) // "localhost" in IPv6
        let got = inbox.wait(count: hasIPv6 ? 2 : 1)
        XCTAssertTrue(got.contains { ShowCommand.parse($0.0) == .play("A") && $0.1.contains("127.0.0.1") && $0.1.contains("UDP") })
        if hasIPv6 { XCTAssertTrue(got.contains { ShowCommand.parse($0.0) == .stop }, "nessun messaggio ricevuto da ::1") }
    }

    func testReceivesTCPWithSLIPAndLength() throws {
        let port = freePort()
        let (server, inbox) = try startServer(port: port)
        defer { server.stop() }
        XCTAssertNil(server.tcpWarning)
        // SLIP (come QLab via TCP)
        XCTAssertTrue(send(OSCStreamDecoder.slip(OSCMessage("/haty/play", [.string("B")]).encoded()), host: "127.0.0.1", port: port, tcp: true))
        // lunghezza a 32 bit (OSC 1.0), da localhost IPv6
        let p = OSCMessage("/haty/pause").encoded()
        let n = UInt32(p.count)
        _ = send([UInt8(n >> 24), UInt8((n >> 16) & 0xFF), UInt8((n >> 8) & 0xFF), UInt8(n & 0xFF)] + p, host: "::1", port: port, tcp: true)
        let got = inbox.wait(count: hasIPv6 ? 2 : 1)
        XCTAssertTrue(got.contains { ShowCommand.parse($0.0) == .play("B") && $0.1.contains("TCP") })
        if hasIPv6 { XCTAssertTrue(got.contains { ShowCommand.parse($0.0) == .pause }) }
    }

    func testPlainTextAndUnknownPackets() throws {
        let port = freePort()
        let (server, inbox) = try startServer(port: port)
        defer { server.stop() }
        XCTAssertTrue(send(Array("/haty/play \"Brano C\"".utf8), host: "127.0.0.1", port: port, tcp: false))
        XCTAssertTrue(send([0x01, 0x02, 0x03], host: "127.0.0.1", port: port, tcp: false))
        let got = inbox.wait(count: 1)
        XCTAssertTrue(got.contains { ShowCommand.parse($0.0) == .play("Brano C") })
        usleep(200_000)
        inbox.lock.lock(); let unknown = inbox.unknown; inbox.lock.unlock()
        XCTAssertEqual(unknown.count, 1, "il pacchetto non OSC deve finire nel registro")
    }

    func testPortAlreadyInUseIsReported() throws {
        let port = freePort()
        let (first, _) = try startServer(port: port)
        defer { first.stop() }
        let second = OSCServer()
        XCTAssertThrowsError(try second.start(port: port)) { e in
            XCTAssertEqual(e as? OSCServer.ServerError, .portInUse(port))
            XCTAssertTrue((e as? LocalizedError)?.errorDescription?.contains("QLab") == true)
        }
    }

    func testSelfTestPasses() throws {
        let port = freePort()
        let (server, inbox) = try startServer(port: port)
        defer { server.stop() }
        XCTAssertTrue(server.selfTest(timeout: 2))
        XCTAssertTrue(inbox.wait(count: 1, timeout: 0.3).isEmpty, "il messaggio di autotest non deve arrivare all'app")
    }

    /// Un altro programma tiene la porta in IPv4 con SO_REUSEPORT (come fanno molte app):
    /// Lights Haty deve accorgersene invece di restare in ascolto senza ricevere.
    func testPortHeldByOtherProgramWithReusePortIsDetected() throws {
        let port = freePort()
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        defer { close(fd) }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &on, socklen_t(MemoryLayout<Int32>.size))
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr = in_addr(s_addr: INADDR_ANY)
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        XCTAssertEqual(r, 0)
        let s = OSCServer()
        XCTAssertThrowsError(try s.start(port: port)) { e in
            XCTAssertEqual(e as? OSCServer.ServerError, .portInUse(port))
        }
        s.stop()
    }

    func testRestartAfterStopReusesPort() throws {
        let port = freePort()
        let s = OSCServer()
        try s.start(port: port)
        s.stop()
        try s.start(port: port)
        defer { s.stop() }
        let inbox = Inbox()
        s.onMessage = { m, f in inbox.add(m, f) }
        XCTAssertTrue(send(OSCMessage("/haty/go").encoded(), host: "127.0.0.1", port: port, tcp: false))
        XCTAssertEqual(inbox.wait(count: 1).count, 1)
    }
}

private func Glibc_or_Darwin_send(_ fd: Int32, _ p: UnsafeRawPointer?, _ n: Int) -> Int {
    #if canImport(Glibc)
    return Glibc.send(fd, p, n, Int32(MSG_NOSIGNAL))
    #else
    return Darwin.send(fd, p, n, 0)
    #endif
}

#if canImport(Glibc)
private let SOCK_DGRAM_VALUE = Int32(SOCK_DGRAM.rawValue)
#else
private let SOCK_DGRAM_VALUE = SOCK_DGRAM
#endif
