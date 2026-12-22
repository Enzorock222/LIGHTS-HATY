import Foundation

/// Lettore di archivi ZIP (i file GDTF e MVR sono archivi ZIP).
/// Supporta i metodi "stored" (0) e "deflate" (8): quelli usati da GDTF/MVR.
public struct ZipArchive: Sendable {
    public enum ZipError: Error, LocalizedError {
        case notZip, unsupported(Int), corrupt
        public var errorDescription: String? {
            switch self {
            case .notZip: return "Il file non è un archivio valido (GDTF/MVR sono file zip)."
            case .unsupported(let m): return "Metodo di compressione non supportato (\(m))."
            case .corrupt: return "Archivio danneggiato."
            }
        }
    }

    public struct Entry: Sendable {
        public var name: String
        public var method: Int
        public var compressedSize: Int
        public var size: Int
        public var localHeaderOffset: Int
    }

    public let data: [UInt8]
    public let entries: [Entry]

    public init(data: Data) throws {
        let bytes = [UInt8](data)
        self.data = bytes
        self.entries = try Self.readCentralDirectory(bytes)
    }

    public var fileNames: [String] { entries.map(\.name) }

    /// Contenuto del file `name` (confronto senza distinzione di maiuscole).
    public func file(_ name: String) throws -> Data? {
        guard let e = entries.first(where: { $0.name == name })
            ?? entries.first(where: { $0.name.lowercased() == name.lowercased() }) else { return nil }
        return try extract(e)
    }

    public func extract(_ e: Entry) throws -> Data {
        let o = e.localHeaderOffset
        guard o + 30 <= data.count, u32(o) == 0x04034b50 else { throw ZipError.corrupt }
        let nameLen = Int(u16(o + 26)), extraLen = Int(u16(o + 28))
        let start = o + 30 + nameLen + extraLen
        guard start + e.compressedSize <= data.count else { throw ZipError.corrupt }
        let raw = Array(data[start..<(start + e.compressedSize)])
        switch e.method {
        case 0: return Data(raw)
        case 8: return Data(try Inflate.inflate(raw, expectedSize: e.size))
        default: throw ZipError.unsupported(e.method)
        }
    }

    private func u16(_ i: Int) -> UInt16 { UInt16(data[i]) | UInt16(data[i + 1]) << 8 }
    private func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) | UInt32(u16(i + 2)) << 16 }

    private static func readCentralDirectory(_ d: [UInt8]) throws -> [Entry] {
        func u16(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 }
        func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
        guard d.count >= 22 else { throw ZipError.notZip }
        // Fine della directory centrale: cercata a ritroso (può esserci un commento).
        var eocd = -1
        var i = d.count - 22
        let limit = max(0, d.count - 22 - 65_535)
        while i >= limit {
            if d[i] == 0x50 && d[i + 1] == 0x4b && d[i + 2] == 0x05 && d[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ZipError.notZip }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        var out: [Entry] = []
        for _ in 0..<count {
            guard p + 46 <= d.count, u32(p) == 0x02014b50 else { throw ZipError.corrupt }
            let method = u16(p + 10)
            let csize = u32(p + 20), size = u32(p + 24)
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            let offset = u32(p + 42)
            guard p + 46 + nameLen <= d.count else { throw ZipError.corrupt }
            let name = String(decoding: d[(p + 46)..<(p + 46 + nameLen)], as: UTF8.self)
            out.append(Entry(name: name, method: method, compressedSize: csize, size: size, localHeaderOffset: offset))
            p += 46 + nameLen + extraLen + commentLen
        }
        return out
    }
}

/// Decompressore DEFLATE (RFC 1951) scritto in Swift, senza dipendenze esterne.
public enum Inflate {
    public enum InflateError: Error { case invalid }

    private struct Huffman {
        var counts = [Int](repeating: 0, count: 16)
        var symbols: [Int]

        init(lengths: [Int]) {
            symbols = [Int](repeating: 0, count: lengths.count)
            for l in lengths { counts[l] += 1 }
            counts[0] = 0
            var offs = [Int](repeating: 0, count: 16)
            for i in 1..<16 { offs[i] = offs[i - 1] + counts[i - 1] }
            for (s, l) in lengths.enumerated() where l != 0 {
                symbols[offs[l]] = s
                offs[l] += 1
            }
        }
    }

    private struct BitReader {
        let src: [UInt8]
        var pos = 0
        var bitBuf = 0
        var bitCnt = 0

        mutating func bits(_ need: Int) throws -> Int {
            var val = bitBuf
            while bitCnt < need {
                guard pos < src.count else { throw InflateError.invalid }
                val |= Int(src[pos]) << bitCnt
                pos += 1
                bitCnt += 8
            }
            bitBuf = val >> need
            bitCnt -= need
            return val & ((1 << need) - 1)
        }

        mutating func decode(_ h: Huffman) throws -> Int {
            var code = 0, first = 0, index = 0
            for len in 1..<16 {
                code |= try bits(1)
                let count = h.counts[len]
                if code - count < first { return h.symbols[index + (code - first)] }
                index += count
                first += count
                first <<= 1
                code <<= 1
            }
            throw InflateError.invalid
        }
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258]
    private static let lengthExtra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distExtra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13]

    private static let fixedLit: Huffman = {
        var l = [Int](repeating: 8, count: 288)
        for i in 144..<256 { l[i] = 9 }
        for i in 256..<280 { l[i] = 7 }
        return Huffman(lengths: l)
    }()
    private static let fixedDist = Huffman(lengths: [Int](repeating: 5, count: 30))

    public static func inflate(_ src: [UInt8], expectedSize: Int = 0) throws -> [UInt8] {
        var r = BitReader(src: src)
        var out: [UInt8] = []
        out.reserveCapacity(max(expectedSize, src.count * 3))
        var last = 0
        repeat {
            last = try r.bits(1)
            let type = try r.bits(2)
            switch type {
            case 0:
                r.bitBuf = 0
                r.bitCnt = 0
                guard r.pos + 4 <= src.count else { throw InflateError.invalid }
                let len = Int(src[r.pos]) | Int(src[r.pos + 1]) << 8
                r.pos += 4
                guard r.pos + len <= src.count else { throw InflateError.invalid }
                out.append(contentsOf: src[r.pos..<(r.pos + len)])
                r.pos += len
            case 1:
                try codes(&r, &out, fixedLit, fixedDist)
            case 2:
                let nlen = try r.bits(5) + 257, ndist = try r.bits(5) + 1, ncode = try r.bits(4) + 4
                let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
                var lengths = [Int](repeating: 0, count: 19)
                for i in 0..<ncode { lengths[order[i]] = try r.bits(3) }
                let lencode = Huffman(lengths: lengths)
                var all = [Int]()
                all.reserveCapacity(nlen + ndist)
                while all.count < nlen + ndist {
                    let sym = try r.decode(lencode)
                    if sym < 16 { all.append(sym); continue }
                    var len = 0, rep = 0
                    switch sym {
                    case 16:
                        guard let prev = all.last else { throw InflateError.invalid }
                        len = prev; rep = 3 + (try r.bits(2))
                    case 17: rep = 3 + (try r.bits(3))
                    default: rep = 11 + (try r.bits(7))
                    }
                    guard all.count + rep <= nlen + ndist else { throw InflateError.invalid }
                    all += [Int](repeating: len, count: rep)
                }
                let lit = Huffman(lengths: Array(all[0..<nlen]))
                let dist = Huffman(lengths: Array(all[nlen...]))
                try codes(&r, &out, lit, dist)
            default:
                throw InflateError.invalid
            }
        } while last == 0
        return out
    }

    private static func codes(_ r: inout BitReader, _ out: inout [UInt8], _ lit: Huffman, _ dist: Huffman) throws {
        while true {
            let sym = try r.decode(lit)
            if sym < 256 { out.append(UInt8(sym)); continue }
            if sym == 256 { return }
            let li = sym - 257
            guard li < lengthBase.count else { throw InflateError.invalid }
            let len = lengthBase[li] + (try r.bits(lengthExtra[li]))
            let di = try r.decode(dist)
            guard di < distBase.count else { throw InflateError.invalid }
            let d = distBase[di] + (try r.bits(distExtra[di]))
            guard d <= out.count else { throw InflateError.invalid }
            let start = out.count - d
            for k in 0..<len { out.append(out[start + k]) }
        }
    }
}
