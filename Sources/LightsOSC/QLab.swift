import Foundation
import LightsOutput

/// Comandi che lo show accetta dall'esterno (QLab, console, Companion/Stream Deck, TouchOSC...).
public enum ShowCommand: Equatable, Sendable {
    /// Avvia dall'inizio (o carica e avvia lo show/brano con questo nome dalla scaletta).
    case play(String?)
    /// Riprende/avvia dalla posizione attuale.
    case resume
    case pause
    case stop
    /// Salta al prossimo marcatore.
    case go
    case seek(Double)
    /// Salta a un marcatore per nome o numero.
    case cue(String)
    case blackout(Bool)
    /// Avvia da un istante preciso (es. QLab invia il tempo trascorso).
    case sync(Double)
    case masterIntensity(Double)
    /// Cue list: GO / BACK / rilascio / salto a una cue (nome lista facoltativo: senza nome = la prima).
    case listGo(String?)
    case listBack(String?)
    case listRelease(String?)
    case listJump(String?, Double)
    case releaseAll

    /// Interpreta un messaggio OSC. Indirizzi supportati (prefisso predefinito "haty"):
    ///
    ///     /haty/play [nome]      /haty/resume     /haty/pause     /haty/stop
    ///     /haty/go               /haty/seek <s>   /haty/cue <nome|n>
    ///     /haty/blackout [0|1]   /haty/sync <s>   /haty/master <0..1>
    ///     /haty/list/go [lista]  /haty/list/back [lista]  /haty/list/release [lista]
    ///     /haty/list/cue [lista] <numero>   /haty/list/releaseall
    public static func parse(_ m: OSCMessage, prefix: String = "haty") -> ShowCommand? {
        let c = m.components
        guard c.count >= 2, c[0].lowercased() == prefix.lowercased() else { return nil }
        let a = m.arguments.first
        switch c[1].lowercased() {
        case "play", "start": return .play(c.count > 2 ? c[2...].joined(separator: "/") : a?.stringValue)
        case "resume": return .resume
        case "pause": return .pause
        case "stop", "panic": return .stop
        case "go", "next": return .go
        case "seek", "goto": return a?.doubleValue.map { .seek($0) }
        case "cue": return (c.count > 2 ? c[2] : a?.stringValue).map { .cue($0) }
        case "blackout": return .blackout((a?.doubleValue ?? 1) != 0)
        case "sync", "time": return a?.doubleValue.map { .sync($0) }
        case "master", "intensity": return a?.doubleValue.map { .masterIntensity($0) }
        case "list", "cuelist", "lista":
            guard c.count >= 3 else { return nil }
            // nome della lista: come componente dell'indirizzo (/haty/list/go/Intro) o come argomento stringa
            let pathName = c.count > 3 ? c[3...].joined(separator: "/") : nil
            let strArg = m.arguments.first(where: { if case .string = $0 { return true } else { return false } })?.stringValue
            let name = pathName ?? strArg
            switch c[2].lowercased() {
            case "go": return .listGo(name)
            case "back": return .listBack(name)
            case "release", "off": return .listRelease(name)
            case "releaseall": return .releaseAll
            case "cue", "jump":
                var listName = pathName
                var number: Double?
                for arg in m.arguments {
                    if case .string(let text) = arg {
                        if number == nil, let d = Double(text) { number = d } else if listName == nil { listName = text }
                    } else if number == nil {
                        number = arg.doubleValue
                    }
                }
                return number.map { .listJump(listName, $0) }
            default: return nil
            }
        default: return nil
        }
    }
}

/// Server OSC: ascolta su una porta UDP e consegna i messaggi ricevuti.
public final class OSCServer: @unchecked Sendable {
    private var socket: UDPSocket?
    private var thread: Thread?
    private var running = false
    public private(set) var port: UInt16 = 0
    public var onMessage: (@Sendable (OSCMessage, String) -> Void)?

    public init() {}

    public func start(port: UInt16) throws {
        stop()
        let s = try UDPSocket(broadcast: false)
        try s.bind(port: port)
        s.setReceiveTimeout(seconds: 0.5)
        socket = s
        self.port = port
        running = true
        let t = Thread { [weak self] in
            while let self, self.running {
                guard let (data, from) = s.receive() else { continue }
                for m in OSC.decode(data) { self.onMessage?(m, from) }
            }
        }
        t.name = "lightshaty.osc-server"
        t.start()
        thread = t
    }

    public func stop() {
        running = false
        thread = nil
        socket = nil
    }

    public var isRunning: Bool { running }
}

/// Client per QLab 4/5 (porta OSC 53000).
/// Riferimento: https://qlab.app/docs/v5/scripting/osc-dictionary-v5/
public final class QLabClient: @unchecked Sendable {
    public var host: String
    public var port: UInt16
    public var passcode: String?
    private let socket: UDPSocket

    public init(host: String = "127.0.0.1", port: UInt16 = 53000, passcode: String? = nil) throws {
        self.host = host
        self.port = port
        self.passcode = passcode
        socket = try UDPSocket(broadcast: false)
        socket.setReceiveTimeout(seconds: 0.5)
    }

    public func send(_ m: OSCMessage) throws {
        try socket.send(m.encoded(), to: host, port: port)
    }

    public func connect() throws {
        if let p = passcode, !p.isEmpty { try send(OSCMessage("/connect", [.string(p)])) }
    }

    public func go() throws { try send(OSCMessage("/go")) }
    public func stopAll() throws { try send(OSCMessage("/stop")) }
    public func start(cue number: String) throws { try send(OSCMessage("/cue/\(number)/start")) }
    public func stop(cue number: String) throws { try send(OSCMessage("/cue/\(number)/stop")) }

    /// Chiede a QLab il tempo trascorso dell'azione di una cue (per la sincronizzazione fine).
    /// QLab risponde con "/reply/cue/<n>/actionElapsed" e un JSON {"status":"ok","data":<secondi>}.
    public func actionElapsed(cue number: String) throws -> Double? {
        try send(OSCMessage("/cue/\(number)/actionElapsed"))
        for _ in 0..<3 {
            guard let (data, _) = socket.receive() else { return nil }
            for m in OSC.decode(data) where m.address.hasPrefix("/reply") && m.address.hasSuffix("actionElapsed") {
                if let json = m.arguments.first?.stringValue { return Self.parseReplyNumber(json) }
            }
        }
        return nil
    }

    public static func parseReplyNumber(_ json: String) -> Double? {
        guard let d = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              (obj["status"] as? String) == "ok" else { return nil }
        if let n = obj["data"] as? Double { return n }
        if let n = obj["data"] as? NSNumber { return n.doubleValue }
        return nil
    }
}
