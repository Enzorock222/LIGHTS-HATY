import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Socket UDP minimale (POSIX), usato per Art-Net, sACN e OSC.
public final class UDPSocket: @unchecked Sendable {
    public enum SocketError: Error, LocalizedError {
        case create, bind(Int32), invalidAddress(String), send(Int32)
        public var errorDescription: String? {
            switch self {
            case .create: return "Impossibile creare il socket UDP"
            case .bind(let e): return "Impossibile aprire la porta (errno \(e)): è già usata da un altro programma?"
            case .invalidAddress(let a): return "Indirizzo IP non valido: \(a)"
            case .send(let e): return "Invio fallito (errno \(e))"
            }
        }
    }

    public let fd: Int32

    public init(broadcast: Bool = true, reuse: Bool = true) throws {
        #if canImport(Glibc)
        let type = Int32(SOCK_DGRAM.rawValue)
        #else
        let type = SOCK_DGRAM
        #endif
        fd = socket(AF_INET, type, 0)
        guard fd >= 0 else { throw SocketError.create }
        var on: Int32 = 1
        if broadcast { setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size)) }
        if reuse {
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
            #if canImport(Darwin)
            setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &on, socklen_t(MemoryLayout<Int32>.size))
            #endif
        }
    }

    deinit { close(fd) }

    public func bind(port: UInt16) throws {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_ANY)
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                #if canImport(Darwin)
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                #else
                Glibc.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                #endif
            }
        }
        guard r == 0 else { throw SocketError.bind(errno) }
    }

    public static func makeAddress(_ host: String, port: UInt16) throws -> sockaddr_in {
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        #if canImport(Darwin)
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { throw SocketError.invalidAddress(host) }
        return addr
    }

    public func send(_ data: [UInt8], to host: String, port: UInt16) throws {
        var addr = try Self.makeAddress(host, port: port)
        let sent = data.withUnsafeBytes { buf in
            withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent >= 0 else { throw SocketError.send(errno) }
    }

    /// Riceve un datagramma (bloccante). Restituisce dati e IP del mittente.
    public func receive(maxSize: Int = 65536) -> ([UInt8], String)? {
        var buf = [UInt8](repeating: 0, count: maxSize)
        var from = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = buf.withUnsafeMutableBytes { b in
            withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, b.baseAddress, maxSize, 0, $0, &len)
                }
            }
        }
        guard n > 0 else { return nil }
        var ip = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        inet_ntop(AF_INET, &from.sin_addr, &ip, socklen_t(INET_ADDRSTRLEN))
        return (Array(buf[0..<n]), String(cString: ip))
    }

    /// Imposta un timeout di ricezione (per poter fermare i thread di ascolto).
    public func setReceiveTimeout(seconds: Double) {
        var tv = timeval()
        tv.tv_sec = .init(Int(seconds))
        tv.tv_usec = .init(Int((seconds - floor(seconds)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    }
}
