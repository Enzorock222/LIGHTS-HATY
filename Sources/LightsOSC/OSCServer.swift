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
/// La porta NON è condivisa: se un altro programma la sta già usando (es. QLab con la porta
/// di ascolto impostata uguale), l'avvio fallisce con un errore chiaro invece di restare
/// "in ascolto" senza ricevere nulla.
public final class OSCServer: @unchecked Sendable {
    public enum ServerError: Error, LocalizedError, Equatable {
        case portInUse(UInt16)
        case socket(Int32)
        public var errorDescription: String? {
            switch self {
            case .portInUse(let p):
                return "La porta \(p) è già usata da un altro programma. Spesso è QLab: in QLab apri Settings → Network → OSC Access e controlla che la \"OSC Listening Port\" sia 53000 (non \(p)). Poi premi Avvia qui."
            case .socket(let e):
                return "Impossibile aprire la ricezione OSC (errore \(e))."
            }
        }
    }

    public enum Transport: String, Sendable { case udp = "UDP", tcp = "TCP" }

    private let lock = NSLock()
    private var running = false
    private var udpFD: Int32 = -1
    private var tcpFD: Int32 = -1
    public private(set) var port: UInt16 = 0
    /// Avviso se la parte TCP non è partita (la ricezione UDP funziona comunque).
    public private(set) var tcpWarning: String?

    /// Messaggio ricevuto: messaggio, indirizzo del mittente, trasporto.
    public var onMessage: (@Sendable (OSCMessage, String) -> Void)?
    /// Pacchetto ricevuto ma non interpretabile come OSC: anteprima, mittente.
    public var onUnrecognized: (@Sendable (String, String) -> Void)?

    public init() {}

    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return running }

    public func start(port: UInt16) throws {
        stop()
        // UDP: obbligatorio.
        let udp = try Self.openSocket(datagram: true, port: port)
        // TCP: facoltativo (QLab può usare anche TCP).
        var tcp: Int32 = -1
        tcpWarning = nil
        do {
            tcp = try Self.openSocket(datagram: false, port: port)
            if listen(tcp, 16) != 0 { close(tcp); tcp = -1; tcpWarning = "Ricezione TCP non disponibile: uso solo UDP." }
        } catch {
            tcpWarning = "Ricezione TCP non disponibile sulla porta \(port): uso solo UDP. Imposta il patch di QLab su UDP."
        }
        let tcpListener = tcp
        lock.lock()
        udpFD = udp; tcpFD = tcpListener; running = true; self.port = port
        lock.unlock()

        let ut = Thread { [weak self] in self?.udpLoop(udp) }
        ut.name = "lightshaty.osc-udp"
        ut.start()
        if tcpListener >= 0 {
            let tt = Thread { [weak self] in self?.tcpAcceptLoop(tcpListener) }
            tt.name = "lightshaty.osc-tcp"
            tt.start()
        }
    }

    public func stop() {
        lock.lock()
        running = false
        let u = udpFD, t = tcpFD
        udpFD = -1; tcpFD = -1
        lock.unlock()
        // I thread controllano `running` al massimo ogni mezzo secondo e chiudono i loro socket;
        // i socket principali si chiudono qui per liberare subito la porta.
        if u >= 0 { close(u) }
        if t >= 0 { close(t) }
    }

    // MARK: Socket

    /// Apre un socket legato a tutte le interfacce. Prova prima IPv6 "dual stack" (accetta anche IPv4),
    /// poi solo IPv4.
    static func openSocket(datagram: Bool, port: UInt16) throws -> Int32 {
        #if canImport(Glibc)
        let type = Int32(datagram ? SOCK_DGRAM.rawValue : SOCK_STREAM.rawValue)
        #else
        let type = datagram ? SOCK_DGRAM : SOCK_STREAM
        #endif
        var on: Int32 = 1, off: Int32 = 0
        let size = socklen_t(MemoryLayout<Int32>.size)

        // IPv6 dual stack
        let fd6 = socket(AF_INET6, type, 0)
        if fd6 >= 0 {
            setsockopt(fd6, Int32(IPPROTO_IPV6), IPV6_V6ONLY, &off, size)
            // TCP: SO_REUSEADDR permette di riavviare subito dopo uno stop (non condivide la porta con altri).
            if !datagram { setsockopt(fd6, SOL_SOCKET, SO_REUSEADDR, &on, size) }
            var a = sockaddr_in6()
            a.sin6_family = sa_family_t(AF_INET6)
            a.sin6_port = port.bigEndian
            a.sin6_addr = in6addr_any
            #if canImport(Darwin)
            a.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            #endif
            let r = withUnsafePointer(to: &a) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd6, $0, socklen_t(MemoryLayout<sockaddr_in6>.size)) }
            }
            if r == 0 { return fd6 }
            let e = errno
            close(fd6)
            if e == EADDRINUSE { throw ServerError.portInUse(port) }
        }

        // Solo IPv4
        let fd4 = socket(AF_INET, type, 0)
        guard fd4 >= 0 else { throw ServerError.socket(errno) }
        if !datagram { setsockopt(fd4, SOL_SOCKET, SO_REUSEADDR, &on, size) }
        var a = sockaddr_in()
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr = in_addr(s_addr: INADDR_ANY)
        #if canImport(Darwin)
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let r = withUnsafePointer(to: &a) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd4, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard r == 0 else {
            let e = errno
            close(fd4)
            throw e == EADDRINUSE ? ServerError.portInUse(port) : ServerError.socket(e)
        }
        return fd4
    }

    /// Indirizzo leggibile del mittente ("::ffff:127.0.0.1" diventa "127.0.0.1").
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

    /// Attende dati su un socket per al massimo `ms` millisecondi.
    static func wait(_ fd: Int32, ms: Int32) -> Bool {
        var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&p, 1, ms) > 0 && (p.revents & Int16(POLLIN)) != 0
    }

    private func stillRunning(_ fd: Int32, udp: Bool) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running && (udp ? udpFD == fd : tcpFD == fd)
    }

    private func deliver(_ data: [UInt8], from: String) {
        let msgs = OSC.decodeAny(data)
        if msgs.isEmpty {
            onUnrecognized?(OSC.preview(data), from)
        } else {
            for m in msgs { onMessage?(m, from) }
        }
    }

    // MARK: Cicli di ricezione

    private func udpLoop(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 65536)
        while stillRunning(fd, udp: true) {
            guard Self.wait(fd, ms: 500) else { continue }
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

    private func tcpAcceptLoop(_ fd: Int32) {
        while stillRunning(fd, udp: false) {
            guard Self.wait(fd, ms: 500) else { continue }
            var storage = sockaddr_storage()
            var len = socklen_t(MemoryLayout<sockaddr_storage>.size)
            let client = withUnsafeMutablePointer(to: &storage) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { accept(fd, $0, &len) }
            }
            guard client >= 0 else { continue }
            let from = Self.describe(&storage) + " · TCP"
            let t = Thread { [weak self] in
                self?.tcpClientLoop(client, listener: fd, from: from)
                close(client)
            }
            t.name = "lightshaty.osc-tcp-client"
            t.start()
        }
    }

    private func tcpClientLoop(_ fd: Int32, listener: Int32, from: String) {
        var decoder = OSCStreamDecoder()
        var buf = [UInt8](repeating: 0, count: 65536)
        while stillRunning(listener, udp: false) {
            guard Self.wait(fd, ms: 500) else { continue }
            let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
            guard n > 0 else { return }   // connessione chiusa
            for packet in decoder.feed(Array(buf[0..<n])) { deliver(packet, from: from) }
        }
    }
}
