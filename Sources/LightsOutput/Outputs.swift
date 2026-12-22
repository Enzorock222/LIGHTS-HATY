import Foundation
import LightsCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Una destinazione verso cui inviare gli universi DMX.
public protocol DMXOutput: AnyObject {
    var displayName: String { get }
    /// `universes`: chiave = numero universo dello show (da 1).
    func send(_ universes: [Int: DMXUniverse]) throws
    func close()
}

/// Configurazione serializzabile delle uscite (salvata nelle preferenze dell'app).
public struct OutputConfig: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case artNet, sACN, enttecPro, openDMX
        public var displayName: String {
            switch self {
            case .artNet: return "Art-Net"
            case .sACN: return "sACN (E1.31)"
            case .enttecPro: return "USB · Enttec DMX USB Pro"
            case .openDMX: return "USB · Enttec Open DMX / FTDI (sperimentale)"
            }
        }
    }
    public var id: UUID
    public var kind: Kind
    public var enabled: Bool
    /// IP di destinazione (Art-Net/sACN unicast). Vuoto = broadcast/multicast.
    public var host: String
    /// Percorso della porta seriale (USB), es. /dev/cu.usbserial-EN123456.
    public var serialPath: String
    /// Universo dello show inviato (per le uscite USB, che hanno un solo universo).
    public var universe: Int
    /// Spostamento tra universo dello show e universo sul protocollo (Art-Net parte da 0).
    public var universeOffset: Int
    /// Solo per Art-Net/sACN: intervallo di universi dello show inviati da questa uscita
    /// (nil = tutti). Serve per mandare universi diversi a nodi diversi.
    public var universeFrom: Int?
    public var universeTo: Int?

    /// Universi dello show che questa uscita deve inviare.
    public func accepts(universe u: Int) -> Bool {
        switch kind {
        case .enttecPro, .openDMX: return u == universe
        case .artNet, .sACN:
            if let a = universeFrom, u < a { return false }
            if let b = universeTo, u > b { return false }
            return true
        }
    }

    public init(id: UUID = UUID(), kind: Kind, enabled: Bool = true, host: String = "", serialPath: String = "",
                universe: Int = 1, universeOffset: Int? = nil) {
        self.id = id
        self.kind = kind
        self.enabled = enabled
        self.host = host
        self.serialPath = serialPath
        self.universe = universe
        self.universeOffset = universeOffset ?? (kind == .artNet ? -1 : 0)
    }

    public func makeOutput() throws -> DMXOutput {
        switch kind {
        case .artNet: return try ArtNetOutput(host: host.isEmpty ? "255.255.255.255" : host, universeOffset: universeOffset)
        case .sACN: return try SACNOutput(host: host.isEmpty ? nil : host, universeOffset: universeOffset)
        case .enttecPro: return try EnttecProOutput(path: serialPath, universe: universe)
        case .openDMX: return try OpenDMXOutput(path: serialPath, universe: universe)
        }
    }
}

public final class ArtNetOutput: DMXOutput {
    let socket: UDPSocket
    let host: String
    let universeOffset: Int
    var sequence: UInt8 = 1
    public var displayName: String { "Art-Net → \(host)" }

    public init(host: String, universeOffset: Int = -1) throws {
        socket = try UDPSocket(broadcast: true)
        self.host = host
        self.universeOffset = universeOffset
    }

    public func send(_ universes: [Int: DMXUniverse]) throws {
        sequence = sequence == 255 ? 1 : sequence + 1
        for (u, data) in universes.sorted(by: { $0.key < $1.key }) {
            let pkt = ArtNet.dmxPacket(universe: max(0, u + universeOffset), data: data, sequence: sequence)
            try socket.send(pkt, to: host, port: ArtNet.port)
        }
    }

    public func close() {}
}

public final class SACNOutput: DMXOutput {
    let socket: UDPSocket
    let host: String?
    let universeOffset: Int
    let cid: [UInt8]
    var sequence: [Int: UInt8] = [:]
    public var displayName: String { "sACN → \(host ?? "multicast")" }

    public init(host: String?, universeOffset: Int = 0) throws {
        socket = try UDPSocket(broadcast: false)
        self.host = host
        self.universeOffset = universeOffset
        let uuid = UUID().uuid
        cid = [uuid.0, uuid.1, uuid.2, uuid.3, uuid.4, uuid.5, uuid.6, uuid.7,
               uuid.8, uuid.9, uuid.10, uuid.11, uuid.12, uuid.13, uuid.14, uuid.15]
    }

    public func send(_ universes: [Int: DMXUniverse]) throws {
        for (u, data) in universes.sorted(by: { $0.key < $1.key }) {
            let su = max(1, u + universeOffset)
            let seq = (sequence[su] ?? 0) &+ 1
            sequence[su] = seq
            let pkt = SACN.dataPacket(universe: su, data: data, sequence: seq, cid: cid)
            try socket.send(pkt, to: host ?? SACN.multicastAddress(universe: su), port: SACN.port)
        }
    }

    public func close() {}
}

/// Porta seriale POSIX (le interfacce USB-DMX compaiono come /dev/cu.usbserial-*).
final class SerialPort {
    let fd: Int32

    init(path: String, baud: speed_t = speed_t(B57600), twoStopBits: Bool = false) throws {
        fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { throw NSError(domain: "Serial", code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Impossibile aprire \(path)"]) }
        var t = termios()
        tcgetattr(fd, &t)
        cfmakeraw(&t)
        cfsetispeed(&t, baud)
        cfsetospeed(&t, baud)
        t.c_cflag |= tcflag_t(CLOCAL | CREAD)
        if twoStopBits { t.c_cflag |= tcflag_t(CSTOPB) }
        tcsetattr(fd, TCSANOW, &t)
        // torna in modalità bloccante per le scritture
        let flags = fcntl(fd, F_GETFL)
        _ = fcntl(fd, F_SETFL, flags & ~O_NONBLOCK)
    }

    func write(_ bytes: [UInt8]) {
        bytes.withUnsafeBytes { buf in
            #if canImport(Darwin)
            _ = Darwin.write(fd, buf.baseAddress, buf.count)
            #else
            _ = Glibc.write(fd, buf.baseAddress, buf.count)
            #endif
        }
    }

    deinit {
        #if canImport(Darwin)
        Darwin.close(fd)
        #else
        Glibc.close(fd)
        #endif
    }
}

public final class EnttecProOutput: DMXOutput {
    let port: SerialPort
    let universe: Int
    public var displayName: String { "Enttec DMX USB Pro (universo \(universe))" }

    public init(path: String, universe: Int) throws {
        port = try SerialPort(path: path)
        self.universe = universe
    }

    public func send(_ universes: [Int: DMXUniverse]) throws {
        guard let data = universes[universe] else { return }
        port.write(EnttecPro.dmxMessage(data: data))
    }

    public func close() {}
}

/// Interfacce "Open DMX" basate su chip FTDI senza microcontrollore: il computer deve generare
/// direttamente il segnale DMX (250 kbaud, 8N2, con BREAK). La temporizzazione via USB non è perfetta:
/// per gli spettacoli si consiglia un'interfaccia "Pro" o un nodo Art-Net/sACN.
public final class OpenDMXOutput: DMXOutput {
    let port: SerialPort
    let universe: Int
    public var displayName: String { "Open DMX (universo \(universe))" }

    public init(path: String, universe: Int) throws {
        port = try SerialPort(path: path, baud: speed_t(B38400), twoStopBits: true)
        self.universe = universe
        #if os(macOS)
        // Velocità non standard (250000) tramite IOSSIOSPEED.
        var speed: speed_t = 250000
        let IOSSIOSPEED: UInt = 0x80045402
        let fd = port.fd
        _ = withUnsafeMutablePointer(to: &speed) { ioctl(fd, IOSSIOSPEED, $0) }
        #endif
    }

    public func send(_ universes: [Int: DMXUniverse]) throws {
        guard let data = universes[universe] else { return }
        #if os(macOS)
        let TIOCSBRK: UInt = 0x2000747B, TIOCCBRK: UInt = 0x2000747A
        _ = ioctl(port.fd, TIOCSBRK)
        usleep(110)
        _ = ioctl(port.fd, TIOCCBRK)
        usleep(16)
        #endif
        port.write([0] + data)
    }

    public func close() {}
}

/// Invia periodicamente (default 40 Hz) i frame DMX a tutte le uscite attive.
public final class DMXOutputEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var outputs: [DMXOutput] = []
    private var filters: [OutputConfig] = []
    private var latest: [Int: DMXUniverse] = [:]
    private var timer: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "lightshaty.dmx-output", qos: .userInteractive)
    public private(set) var lastError: String?
    public var refreshRate: Double = 40

    public init() {}

    public func configure(_ configs: [OutputConfig]) -> [String] {
        var errors: [String] = []
        var outs: [DMXOutput] = []
        var used: [OutputConfig] = []
        for c in configs where c.enabled {
            do { outs.append(try c.makeOutput()); used.append(c) }
            catch { errors.append("\(c.kind.displayName): \(error.localizedDescription)") }
        }
        lock.lock()
        outputs.forEach { $0.close() }
        outputs = outs
        filters = used
        lock.unlock()
        return errors
    }

    public var activeOutputs: [String] {
        lock.lock(); defer { lock.unlock() }
        return outputs.map(\.displayName)
    }

    /// Aggiorna il frame da inviare (chiamato dal motore di riproduzione).
    public func update(_ universes: [Int: DMXUniverse]) {
        lock.lock(); latest = universes; lock.unlock()
    }

    public func start() {
        stop()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0 / refreshRate, leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        lock.lock()
        let frame = latest
        let outs = outputs
        let cfgs = filters
        lock.unlock()
        guard !frame.isEmpty else { return }
        for (i, o) in outs.enumerated() {
            var part = frame
            if i < cfgs.count, cfgs[i].universeFrom != nil || cfgs[i].universeTo != nil {
                part = frame.filter { cfgs[i].accepts(universe: $0.key) }
                if part.isEmpty { continue }
            }
            do { try o.send(part) } catch { lastError = "\(o.displayName): \(error.localizedDescription)" }
        }
    }

    /// Elenco delle porte seriali USB disponibili (macOS: /dev/cu.*).
    public static func serialPorts() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return files.filter { $0.hasPrefix("cu.usbserial") || $0.hasPrefix("cu.usbmodem") || $0.hasPrefix("ttyUSB") || $0.hasPrefix("ttyACM") }
            .sorted().map { "/dev/" + $0 }
    }
}
