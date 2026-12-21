import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Argomento di un messaggio OSC.
public enum OSCArgument: Hashable, Sendable, CustomStringConvertible {
    case int(Int32)
    case float(Float)
    case string(String)
    case blob([UInt8])
    case bool(Bool)
    case null

    public var description: String {
        switch self {
        case .int(let v): return "\(v)"
        case .float(let v): return "\(v)"
        case .string(let v): return "\"\(v)\""
        case .blob(let b): return "blob(\(b.count))"
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .int(let v): return Double(v)
        case .float(let v): return Double(v)
        case .string(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        default: return nil
        }
    }

    public var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .int(let v): return "\(v)"
        case .float(let v): return "\(v)"
        default: return nil
        }
    }
}

/// Messaggio OSC 1.0 (Open Sound Control).
public struct OSCMessage: Hashable, Sendable, CustomStringConvertible {
    public var address: String
    public var arguments: [OSCArgument]

    public init(_ address: String, _ arguments: [OSCArgument] = []) {
        self.address = address
        self.arguments = arguments
    }

    public var description: String { "\(address) \(arguments.map(\.description).joined(separator: " "))" }

    /// Componenti dell'indirizzo, es. "/haty/play" → ["haty", "play"].
    public var components: [String] { address.split(separator: "/").map(String.init) }

    // MARK: Codifica

    public func encoded() -> [UInt8] {
        var out = OSC.paddedString(address)
        var tags = ","
        var payload: [UInt8] = []
        for a in arguments {
            switch a {
            case .int(let v): tags += "i"; payload += OSC.bigEndian(UInt32(bitPattern: v))
            case .float(let v): tags += "f"; payload += OSC.bigEndian(v.bitPattern)
            case .string(let s): tags += "s"; payload += OSC.paddedString(s)
            case .blob(let b):
                tags += "b"
                payload += OSC.bigEndian(UInt32(b.count)) + b
                payload += [UInt8](repeating: 0, count: (4 - b.count % 4) % 4)
            case .bool(let b): tags += b ? "T" : "F"
            case .null: tags += "N"
            }
        }
        out += OSC.paddedString(tags)
        return out + payload
    }
}

public enum OSC {
    static func paddedString(_ s: String) -> [UInt8] {
        var b = Array(s.utf8) + [0]
        while b.count % 4 != 0 { b.append(0) }
        return b
    }

    static func bigEndian(_ v: UInt32) -> [UInt8] {
        [UInt8(v >> 24), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }

    /// Decodifica un pacchetto OSC (messaggio o bundle) in una lista di messaggi.
    public static func decode(_ data: [UInt8]) -> [OSCMessage] {
        var r = Reader(data: data)
        if data.starts(with: Array("#bundle".utf8) + [0]) {
            _ = r.readString()           // "#bundle"
            _ = r.readUInt32(); _ = r.readUInt32() // timetag
            var out: [OSCMessage] = []
            while let size = r.readUInt32(), size > 0, let chunk = r.readBytes(Int(size)) {
                out += decode(chunk)
            }
            return out
        }
        guard let addr = r.readString(), addr.hasPrefix("/") else { return [] }
        guard let tags = r.readString(), tags.hasPrefix(",") else { return [OSCMessage(addr)] }
        var args: [OSCArgument] = []
        for t in tags.dropFirst() {
            switch t {
            case "i": if let v = r.readUInt32() { args.append(.int(Int32(bitPattern: v))) }
            case "f": if let v = r.readUInt32() { args.append(.float(Float(bitPattern: v))) }
            case "s", "S": if let s = r.readString() { args.append(.string(s)) }
            case "b":
                if let n = r.readUInt32(), let b = r.readBytes(Int(n)) {
                    args.append(.blob(b)); r.align()
                }
            case "T": args.append(.bool(true))
            case "F": args.append(.bool(false))
            case "N", "I": args.append(.null)
            case "h", "t": if let hi = r.readUInt32(), let lo = r.readUInt32() { args.append(.int(Int32(truncatingIfNeeded: (UInt64(hi) << 32) | UInt64(lo)))) }
            case "d":
                if let hi = r.readUInt32(), let lo = r.readUInt32() {
                    args.append(.float(Float(Double(bitPattern: (UInt64(hi) << 32) | UInt64(lo)))))
                }
            default: break
            }
        }
        return [OSCMessage(addr, args)]
    }

    struct Reader {
        let data: [UInt8]
        var pos = 0
        mutating func readUInt32() -> UInt32? {
            guard pos + 4 <= data.count else { return nil }
            defer { pos += 4 }
            return UInt32(data[pos]) << 24 | UInt32(data[pos + 1]) << 16 | UInt32(data[pos + 2]) << 8 | UInt32(data[pos + 3])
        }
        mutating func readString() -> String? {
            guard pos < data.count, let end = data[pos...].firstIndex(of: 0) else { return nil }
            let s = String(decoding: data[pos..<end], as: UTF8.self)
            pos = end + 1
            align()
            return s
        }
        mutating func readBytes(_ n: Int) -> [UInt8]? {
            guard n >= 0, pos + n <= data.count else { return nil }
            defer { pos += n }
            return Array(data[pos..<(pos + n)])
        }
        mutating func align() { while pos % 4 != 0 { pos += 1 } }
    }
}
