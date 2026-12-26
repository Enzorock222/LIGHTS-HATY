import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// MARK: - Decodifica dei flussi TCP e dei messaggi in testo

/// Divide un flusso TCP in pacchetti OSC.
/// Supporta i due formati in uso: SLIP (OSC 1.1, usato da QLab) e lunghezza a 32 bit (OSC 1.0).
/// Il formato si riconosce dal primo byte ricevuto.
public struct OSCStreamDecoder: Sendable {
    enum Mode: Sendable { case unknown, slip, length }
    private var mode: Mode = .unknown
    private var buffer: [UInt8] = []
    private var escaping = false

    static let end: UInt8 = 0xC0, esc: UInt8 = 0xDB, escEnd: UInt8 = 0xDC, escEsc: UInt8 = 0xDD

    public init() {}

    public mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        guard !bytes.isEmpty else { return [] }
        if mode == .unknown {
            // SLIP inizia con END (0xC0), oppure direttamente con "/" o "#bundle" se manca l'END iniziale.
            let b = bytes[0]
            mode = (b == Self.end || b == UInt8(ascii: "/") || b == UInt8(ascii: "#")) ? .slip : .length
        }
        return mode == .slip ? feedSLIP(bytes) : feedLength(bytes)
    }

    private mutating func feedSLIP(_ bytes: [UInt8]) -> [[UInt8]] {
        var out: [[UInt8]] = []
        for b in bytes {
            if escaping {
                buffer.append(b == Self.escEnd ? Self.end : b == Self.escEsc ? Self.esc : b)
                escaping = false
            } else if b == Self.end {
                if !buffer.isEmpty { out.append(buffer) }
                buffer.removeAll(keepingCapacity: true)
            } else if b == Self.esc {
                escaping = true
            } else {
                buffer.append(b)
            }
        }
        return out
    }

    private mutating func feedLength(_ bytes: [UInt8]) -> [[UInt8]] {
        buffer += bytes
        var out: [[UInt8]] = []
        while buffer.count >= 4 {
            let n = Int(UInt32(buffer[0]) << 24 | UInt32(buffer[1]) << 16 | UInt32(buffer[2]) << 8 | UInt32(buffer[3]))
            guard n > 0, n <= 1 << 20 else { buffer.removeAll(); break }  // dati non validi: si riparte
            guard buffer.count >= 4 + n else { break }
            out.append(Array(buffer[4..<(4 + n)]))
            buffer.removeFirst(4 + n)
        }
        return out
    }

    /// Codifica un pacchetto in SLIP (per i test e per chi invia via TCP).
    public static func slip(_ packet: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [end]
        for b in packet {
            switch b {
            case end: out += [esc, escEnd]
            case esc: out += [esc, escEsc]
            default: out.append(b)
            }
        }
        out.append(end)
        return out
    }
}

extension OSC {
    /// Interpreta un messaggio scritto in testo, es. `/haty/play "Il mio brano"` o `/haty/seek 12.5`
    /// (porta "plain text" di QLab, strumenti di test, terminale).
    public static func decodeText(_ text: String) -> OSCMessage? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
        guard s.hasPrefix("/") else { return nil }
        var tokens: [(String, Bool)] = []   // (testo, era tra virgolette)
        var current = ""
        var quoted = false, inQuotes = false
        for ch in s {
            if ch == "\"" { inQuotes.toggle(); quoted = true; continue }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty || quoted { tokens.append((current, quoted)) }
                current = ""; quoted = false
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty || quoted { tokens.append((current, quoted)) }
        guard let first = tokens.first, !first.0.isEmpty, first.0.hasPrefix("/") else { return nil }
        let args: [OSCArgument] = tokens.dropFirst().map { t, q in
            if !q, let i = Int32(t) { return .int(i) }
            if !q, let f = Float(t) { return .float(f) }
            return .string(t)
        }
        return OSCMessage(first.0, args)
    }

    /// Decodifica un pacchetto binario; se non è OSC binario prova a leggerlo come testo.
    public static func decodeAny(_ data: [UInt8]) -> [OSCMessage] {
        let binary = decode(data)
        if !binary.isEmpty { return binary }
        if let text = String(bytes: data, encoding: .utf8) {
            let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            return lines.compactMap { decodeText(String($0)) }
        }
        return []
    }

    /// Breve anteprima leggibile di un pacchetto non riconosciuto (per il registro).
    public static func preview(_ data: [UInt8]) -> String {
        let printable = data.prefix(60).map { (32...126).contains($0) ? Character(UnicodeScalar($0)) : "·" }
        return "\(data.count) byte: \"\(String(printable))\(data.count > 60 ? "…" : "")\""
    }
}

// MARK: - Server

/// Server OSC: riceve i comandi via UDP **e** TCP sulla stessa porta, da IPv4 e IPv6
/// (quindi funziona sia con `127.0.0.1` sia con `localhost`).
///
/// IPv4 e IPv6 usano socket separati: su macOS un socket IPv6 "dual stack" può essere aperto anche
/// quando un altro programma tiene la stessa porta in IPv4, e allora i messaggi vanno all'altro
/// programma senza nessun errore. Con un socket IPv4 dedicato (e senza porta condivisa) un conflitto
/// viene sempre scoperto. In più `selfTest()` verifica che i messaggi arrivino davvero.
public final class OSCServer: @unchecked Sendable {
    public enum ServerError: Error, LocalizedError, Equatable {
        case portInUse(UInt16)
        case socket(Int32)
        public var errorDescription: String? {
            switch self {
            case .portInUse(let p):
                return "La porta \(p) è già usata da un altro programma. Spesso è QLab: in QLab apri Settings → Network → OSC Access e controlla che la \"OSC Listening Port\" sia 53000 (non \(p)). Oppure scegli qui un'altra porta (es. 9000) e scrivila anche nel patch di QLab."
            case .socket(let e):
                return "Impossibile aprire la ricezione OSC (errore \(e))."
            }
        }
    }

    private let lock = NSLock()
    private var generation = 0
    private var running = false
    private var sockets: [Int32] = []
    public private(set) var port: UInt16 = 0
    /// Avviso se la parte TCP non è partita (la ricezione UDP funziona comunque).
    public private(set) var tcpWarning: String?

    /// Messaggio ricevuto: messaggio, indirizzo del mittente.
    public var onMessage: (@Sendable (OSCMessage, String) -> Void)?
    /// Pacchetto ricevuto ma non interpretabile come OSC: anteprima, mittente.
    public var onUnrecognized: (@Sendable (String, String) -> Void)?

    private static let selfTestAddress = "/haty/__selftest"
    private var selfTestToken = ""
    private var selfTestReceived = false

    public init() {}

    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }

    public func start(port: UInt16) throws {
        stop()
        // UDP: IPv4 obbligatorio (è quello che usano QLab e quasi tutti), IPv6 se disponibile.
        let udp4 = try Self.openSocket(ipv6: false, datagram: true, port: port)
        var udp = [udp4]
        if let u6 = try? Self.openSocket(ipv6: true, datagram: true, port: port) { udp.append(u6) }
        // TCP: facoltativo.
        var tcp: [Int32] = []
        tcpWarning = nil
        for v6 in [false, true] {
            if let t = try? Self.openSocket(ipv6: v6, datagram: false, port: port) {
                if listen(t, 16) == 0 { tcp.append(t) } else { close(t) }
            }
        }
        if tcp.isEmpty {
            tcpWarning = "Ricezione TCP non disponibile sulla porta \(port): uso solo UDP. Imposta il patch di QLab su UDP."
        }
        lock.lock()
        generation += 1
        let gen = generation
        sockets = udp + tcp
        running = true
        self.port = port
        lock.unlock()

        let udpFDs = udp, tcpFDs = tcp
        let ut = Thread { [weak self] in self?.udpLoop(udpFDs, gen: gen) }
        ut.name = "lightshaty.osc-udp"
        ut.start()
        if !tcpFDs.isEmpty {
            let tt = Thread { [weak self] in self?.tcpAcceptLoop(tcpFDs, gen: gen) }
            tt.name = "lightshaty.osc-tcp"
            tt.start()
        }
    }

    public func stop() {
        lock.lock()
        running = false
        generation += 1
        let fds = sockets
        sockets = []
        lock.unlock()
        for fd in fds { close(fd) }
    }

    /// Manda un messaggio di prova a se stesso (127.0.0.1) e controlla che arrivi.
    /// false = la porta è aperta ma i messaggi li riceve un altro programma.
    public func selfTest(timeout: Double = 1.0) -> Bool {
        let token = UUID().uuidString
        lock.lock()
        let p = port, ok = running
        selfTestToken = token
        selfTestReceived = false
        lock.unlock()
        guard ok else { return false }
        let packet = OSCMessage(Self.selfTestAddress, [.string(token)]).encoded()
        #if canImport(Glibc)
        let fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = p.bigEndian
        a.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        #if canImport(Darwin)
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let end = Date().addingTimeInterval(timeout)
        var nextSend = Date.distantPast
        while Date() < end {
            if Date() >= nextSend {
                _ = packet.withUnsafeBytes { buf in
                    withUnsafePointer(to: &a) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
                nextSend = Date().addingTimeInterval(0.25)
            }
            lock.lock(); let got = selfTestReceived; lock.unlock()
            if got { return true }
            usleep(20_000)
        }
        return false
    }

    // MARK: Socket

    /// Apre un socket legato a tutte le interfacce, IPv4 oppure IPv6 (solo IPv6).
    /// La porta non è condivisa con altri programmi (niente SO_REUSEPORT).
    static func openSocket(ipv6: Bool, datagram: Bool, port: UInt16) throws -> Int32 {
        #if canImport(Glibc)
        let type = Int32(datagram ? SOCK_DGRAM.rawValue : SOCK_STREAM.rawValue)
        #else
        let type = datagram ? SOCK_DGRAM : SOCK_STREAM
        #endif
        var on: Int32 = 1
        let size = socklen_t(MemoryLayout<Int32>.size)
        let fd = socket(ipv6 ? AF_INET6 : AF_INET, type, 0)
        guard fd >= 0 else { throw ServerError.socket(errno) }
        // TCP: SO_REUSEADDR permette di riavviare subito dopo uno stop (non condivide la porta con altri).
        if !datagram { setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, size) }
        let r: Int32
        if ipv6 {
            setsockopt(fd, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &on, size)
            var a = sockaddr_in6()
            a.sin6_family = sa_family_t(AF_INET6)
            a.sin6_port = port.bigEndian
            a.sin6_addr = in6addr_any
            #if canImport(Darwin)
            a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            #endif
            r = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
            }
        } else {
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_port = port.bigEndian
            a.sin_addr = in_addr(s_addr: INADDR_ANY)
            #if canImport(Darwin)
            a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            #endif
            r = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
            }
        }
        guard r == 0 else {
            let e = errno
            close(fd)
            throw e == EADDRINUSE ? ServerError.portInUse(port) : ServerError.socket(e)
        }
        return fd
    }

    /// Indirizzo leggibile del mittente ("::1" diventa "localhost").
    static func describe(_ storage: inout sockaddr_storage) -> String {
        var host = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN) + 1)
        if Int32(storage.ss_family) == AF_INET6 {
            withUnsafePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { p in
                    var addr = p.pointee.sin6_addr
                    _ = inet_ntop(AF_INET6, &addr, &host, socklen_t(host.count))
                }
            }
        } else {
            withUnsafePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { p in
                    var addr = p.pointee.sin_addr
                    _ = inet_ntop(AF_INET, &addr, &host, socklen_t(host.count))
                }
            }
        }
        var s = String(cString: host)
        if s.hasPrefix("::ffff:") { s.removeFirst(7) }
        if s == "::1" { s = "127.0.0.1 (localhost)" }
        return s
    }

    /// Attende dati su uno dei socket per al massimo `ms` millisecondi; restituisce quelli pronti.
    static func wait(_ fds: [Int32], ms: Int32) -> [Int32] {
        var p = fds.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
        #if canImport(Glibc)
        let n = poll(&p, nfds_t(p.count), ms)
        #else
        let n = poll(&p, UInt32(p.count), ms)
        #endif
        guard n > 0 else { return [] }
        return p.filter { ($0.revents & Int16(POLLIN)) != 0 }.map(\.fd)
    }

    private func alive(_ gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running && generation == gen
    }

    private func deliver(_ data: [UInt8], from: String) {
        let msgs = OSC.decodeAny(data)
        if msgs.isEmpty {
            onUnrecognized?(OSC.preview(data), from)
            return
        }
        for m in msgs {
            if m.address == Self.selfTestAddress {
                lock.lock()
                if m.arguments.first?.stringValue == selfTestToken { selfTestReceived = true }
                lock.unlock()
                continue
            }
            onMessage?(m, from)
        }
    }

    // MARK: Cicli di ricezione

    private func udpLoop(_ fds: [Int32], gen: Int) {
        var buf = [UInt8](repeating: 0, count: 65536)
        while alive(gen) {
            for fd in Self.wait(fds, ms: 500) {
                var storage = sockaddr_storage()
                var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let n = buf.withUnsafeMutableBytes { b in
                    withUnsafeMutablePointer(to: &storage) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, b.baseAddress, b.count, 0, $0, &len) }
                    }
                }
                guard n > 0 else { continue }
                deliver(Array(buf[0..<n]), from: Self.describe(&storage) + " · UDP")
            }
        }
    }

    private func tcpAcceptLoop(_ fds: [Int32], gen: Int) {
        while alive(gen) {
            for fd in Self.wait(fds, ms: 500) {
                var storage = sockaddr_storage()
                var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let client = withUnsafeMutablePointer(to: &storage) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(fd, $0, &len) }
                }
                guard client >= 0 else { continue }
                let from = Self.describe(&storage) + " · TCP"
                let t = Thread { [weak self] in
                    self?.tcpClientLoop(client, gen: gen, from: from)
                    close(client)
                }
                t.name = "lightshaty.osc-tcp-client"
                t.start()
            }
        }
    }

    private func tcpClientLoop(_ fd: Int32, gen: Int, from: String) {
        var decoder = OSCStreamDecoder()
        var buf = [UInt8](repeating: 0, count: 65536)
        while alive(gen) {
            guard !Self.wait([fd], ms: 500).isEmpty else { continue }
            let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            guard n > 0 else { return }   // connessione chiusa
            for packet in decoder.feed(Array(buf[0..<n])) { deliver(packet, from: from) }
        }
    }
}
