import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Una cue di QLab come la descrive `/runningCues`.
public struct QLabCue: Equatable, Sendable {
    public var uniqueID: String
    public var number: String
    public var name: String
    /// Nome mostrato in scaletta (QLab lo genera se `name` è vuoto, es. il nome del file audio).
    public var listName: String
    public var type: String

    public init(uniqueID: String, number: String = "", name: String = "", listName: String = "", type: String = "") {
        self.uniqueID = uniqueID
        self.number = number
        self.name = name
        self.listName = listName
        self.type = type
    }

    public var displayName: String { name.isEmpty ? listName : name }
}

/// "Segui QLab": Lights Haty si collega a QLab (TCP, porta 53000) e gli chiede di continuo quali
/// cue stanno suonando. Funziona anche quando il Mac blocca i messaggi in arrivo (firewall), perché
/// la connessione la apre Lights Haty, come per il GO verso QLab.
///
/// Riferimento: https://qlab.app/docs/v5/scripting/osc-dictionary-v5/ (`/connect`, `/runningCues`,
/// `/cue_id/{id}/actionElapsed`; via TCP i messaggi sono codificati in SLIP).
public final class QLabFollower: @unchecked Sendable {
    public enum Status: Equatable, Sendable {
        case connecting
        case connected
        /// QLab ha rifiutato i comandi: passcode mancante o sbagliato.
        case denied
        case disconnected(String)
    }

    public let host: String
    public let port: UInt16
    public let passcode: String
    public let pollInterval: Double

    public var onRunningCues: (@Sendable ([QLabCue]) -> Void)?
    /// Tempo trascorso dell'azione di una cue: (uniqueID, secondi).
    public var onElapsed: (@Sendable (String, Double) -> Void)?
    public var onStatus: (@Sendable (Status) -> Void)?

    private let lock = NSLock()
    private var generation = 0
    private var running = false
    private var pendingElapsed: [String] = []
    private var lastStatus: Status?

    public init(host: String = "127.0.0.1", port: UInt16 = 53000, passcode: String = "", pollInterval: Double = 0.15) {
        self.host = host.trimmingCharacters(in: .whitespaces).isEmpty ? "127.0.0.1" : host.trimmingCharacters(in: .whitespaces)
        self.port = port
        self.passcode = passcode.trimmingCharacters(in: .whitespaces)
        self.pollInterval = pollInterval
    }

    deinit { stop() }

    public func start() {
        lock.lock()
        generation += 1
        let gen = generation
        running = true
        lastStatus = nil
        lock.unlock()
        let t = Thread { [weak self] in self?.loop(gen) }
        t.name = "lightshaty.qlab-follow"
        t.start()
    }

    public func stop() {
        lock.lock()
        running = false
        generation += 1
        lock.unlock()
    }

    /// Chiede a QLab il tempo trascorso di una cue (la risposta arriva in `onElapsed`).
    public func requestElapsed(_ uniqueID: String) {
        lock.lock()
        if !pendingElapsed.contains(uniqueID) { pendingElapsed.append(uniqueID) }
        lock.unlock()
    }

    private func alive(_ gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return running && generation == gen
    }

    private func report(_ s: Status) {
        lock.lock()
        let changed = lastStatus != s
        lastStatus = s
        lock.unlock()
        if changed { onStatus?(s) }
    }

    // MARK: Ciclo principale

    private func loop(_ gen: Int) {
        while alive(gen) {
            report(.connecting)
            guard let fd = Self.connectTCP(host: host, port: port, timeoutMs: 1500) else {
                report(.disconnected("QLab non risponde su \(host):\(port). QLab è aperto? In QLab → Settings → Network → OSC Access deve essere spuntato \"Allow OSC connections\"."))
                sleepWhileAlive(gen, seconds: 2)
                continue
            }
            report(.connected)
            if !passcode.isEmpty { send(fd, OSCMessage("/connect", [.string(passcode)])) }
            var decoder = OSCStreamDecoder()
            var buf = [UInt8](repeating: 0, count: 65536)
            var lastPoll = Date.distantPast
            var ok = true
            while ok && alive(gen) {
                if Date().timeIntervalSince(lastPoll) >= pollInterval {
                    ok = send(fd, OSCMessage("/runningCues"))
                    lastPoll = Date()
                }
                lock.lock()
                let ids = pendingElapsed
                pendingElapsed = []
                lock.unlock()
                for id in ids { ok = ok && send(fd, OSCMessage("/cue_id/\(id)/actionElapsed")) }
                guard !OSCServer.wait([fd], ms: 20).isEmpty else { continue }
                let n = buf.withUnsafeMutableBytes { recv(fd, $0.baseAddress, $0.count, 0) }
                guard n > 0 else { ok = false; break }
                for packet in decoder.feed(Array(buf[0..<n])) {
                    for m in OSC.decode(packet) { handle(m) }
                }
            }
            close(fd)
            if alive(gen) {
                report(.disconnected("Collegamento con QLab interrotto: riprovo…"))
                sleepWhileAlive(gen, seconds: 1)
            }
        }
    }

    private func sleepWhileAlive(_ gen: Int, seconds: Double) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end && alive(gen) { usleep(50_000) }
    }

    private func handle(_ m: OSCMessage) {
        guard m.address.hasPrefix("/reply"), let json = m.arguments.first?.stringValue else { return }
        let status = Self.replyStatus(json)
        if m.address.hasSuffix("/connect") {
            if let d = Self.replyData(json) as? String, d.lowercased().contains("badpass") { report(.denied) }
            return
        }
        if status == "denied" || status == "badpass" {
            report(.denied)
            return
        }
        if m.address.hasSuffix("/runningCues") {
            if let cues = Self.parseRunningCues(json) {
                report(.connected)
                onRunningCues?(cues)
            }
        } else if m.address.hasSuffix("/actionElapsed"), let id = Self.cueID(fromReplyAddress: m.address),
                  let secs = QLabClient.parseReplyNumber(json) {
            onElapsed?(id, secs)
        }
    }

    // MARK: Interpretazione delle risposte (pubbliche per i test)

    public static func replyStatus(_ json: String) -> String? {
        guard let d = json.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return obj["status"] as? String
    }

    static func replyData(_ json: String) -> Any? {
        guard let d = json.data(using: .utf8), let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return obj["data"]
    }

    /// Elenco delle cue in esecuzione dalla risposta JSON di `/runningCues`.
    public static func parseRunningCues(_ json: String) -> [QLabCue]? {
        guard replyStatus(json) == "ok", let list = replyData(json) as? [[String: Any]] else { return nil }
        return list.compactMap { c in
            guard let id = c["uniqueID"] as? String else { return nil }
            func str(_ k: String) -> String {
                if let s = c[k] as? String { return s }
                if let n = c[k] as? NSNumber { return n.stringValue }
                return ""
            }
            return QLabCue(uniqueID: id, number: str("number"), name: str("name"), listName: str("listName"), type: str("type"))
        }
    }

    /// "/reply/cue_id/ABC-123/actionElapsed" → "ABC-123"
    public static func cueID(fromReplyAddress a: String) -> String? {
        let parts = a.split(separator: "/").map(String.init)
        guard let i = parts.firstIndex(of: "cue_id"), i + 1 < parts.count else { return nil }
        return parts[i + 1]
    }

    // MARK: Rete

    @discardableResult
    private func send(_ fd: Int32, _ m: OSCMessage) -> Bool {
        let bytes = OSCStreamDecoder.slip(m.encoded())
        let n = bytes.withUnsafeBytes { b -> Int in
            #if canImport(Glibc)
            return Glibc.send(fd, b.baseAddress, b.count, Int32(MSG_NOSIGNAL))
            #else
            return Darwin.send(fd, b.baseAddress, b.count, 0)
            #endif
        }
        return n == bytes.count
    }

    /// Connessione TCP con timeout. nil se l'host non risponde.
    static func connectTCP(host: String, port: UInt16, timeoutMs: Int32) -> Int32? {
        var hints = addrinfo()
        #if canImport(Glibc)
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #else
        hints.ai_socktype = SOCK_STREAM
        #endif
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &res) == 0, let first = res else { return nil }
        defer { freeaddrinfo(res) }
        var ai: UnsafeMutablePointer<addrinfo>? = first
        while let a = ai {
            let fd = socket(a.pointee.ai_family, a.pointee.ai_socktype, a.pointee.ai_protocol)
            if fd >= 0 {
                var on: Int32 = 1
                #if canImport(Darwin)
                setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
                #endif
                setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &on, socklen_t(MemoryLayout<Int32>.size))
                let flags = fcntl(fd, F_GETFL, 0)
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
                var r = connect(fd, a.pointee.ai_addr, a.pointee.ai_addrlen)
                if r != 0 && errno == EINPROGRESS {
                    var p = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                    if poll(&p, 1, timeoutMs) > 0 {
                        var err: Int32 = 0
                        var len = socklen_t(MemoryLayout<Int32>.size)
                        getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &len)
                        r = err == 0 ? 0 : -1
                    }
                }
                if r == 0 {
                    _ = fcntl(fd, F_SETFL, flags)
                    return fd
                }
                close(fd)
            }
            ai = a.pointee.ai_next
        }
        return nil
    }
}
