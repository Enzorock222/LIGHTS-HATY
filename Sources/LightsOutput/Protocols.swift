import Foundation

/// Pacchetti Art-Net 4 (Artistic Licence). Porta UDP 6454.
public enum ArtNet {
    public static let port: UInt16 = 6454

    /// Pacchetto ArtDmx. `universe` è il "port-address" Art-Net a 15 bit (da 0).
    public static func dmxPacket(universe: Int, data: [UInt8], sequence: UInt8 = 0) -> [UInt8] {
        var length = min(512, max(2, data.count))
        if length % 2 == 1 { length += 1 }
        var p: [UInt8] = Array("Art-Net".utf8) + [0]
        p += [0x00, 0x50]                 // OpCode ArtDmx 0x5000 (little endian)
        p += [0x00, 14]                   // versione protocollo 14
        p += [sequence, 0]                // sequenza, fisico
        p += [UInt8(universe & 0xFF), UInt8((universe >> 8) & 0x7F)] // SubUni, Net
        p += [UInt8(length >> 8), UInt8(length & 0xFF)]
        var payload = Array(data.prefix(length))
        if payload.count < length { payload += [UInt8](repeating: 0, count: length - payload.count) }
        return p + payload
    }

    /// ArtPoll: richiesta di scoperta dei nodi Art-Net in rete.
    public static func pollPacket() -> [UInt8] {
        Array("Art-Net".utf8) + [0, 0x00, 0x20, 0x00, 14, 0x00, 0x00]
    }
}

/// Pacchetti sACN / ANSI E1.31 (Streaming ACN). Porta UDP 5568, multicast 239.255.x.y.
public enum SACN {
    public static let port: UInt16 = 5568

    public static func multicastAddress(universe: Int) -> String {
        "239.255.\((universe >> 8) & 0xFF).\(universe & 0xFF)"
    }

    /// Pacchetto dati E1.31 (638 byte). `universe` da 1 a 63999.
    public static func dataPacket(universe: Int, data: [UInt8], sequence: UInt8, cid: [UInt8],
                                  sourceName: String = "Lights Haty", priority: UInt8 = 100) -> [UInt8] {
        var dmx = Array(data.prefix(512))
        if dmx.count < 512 { dmx += [UInt8](repeating: 0, count: 512 - dmx.count) }
        func flagsLength(_ len: Int) -> [UInt8] { [UInt8(0x70 | ((len >> 8) & 0x0F)), UInt8(len & 0xFF)] }
        let total = 638
        var p: [UInt8] = []
        // Root layer
        p += [0x00, 0x10, 0x00, 0x00]
        p += Array("ASC-E1.17".utf8) + [0, 0, 0]
        p += flagsLength(total - 16)
        p += [0x00, 0x00, 0x00, 0x04]
        p += Array(cid.prefix(16)) + [UInt8](repeating: 0, count: max(0, 16 - cid.count))
        // Framing layer
        p += flagsLength(total - 38)
        p += [0x00, 0x00, 0x00, 0x02]
        var name = Array(sourceName.utf8.prefix(63))
        name += [UInt8](repeating: 0, count: 64 - name.count)
        p += name
        p += [priority]
        p += [0x00, 0x00]                 // sync address
        p += [sequence]
        p += [0x00]                       // opzioni
        p += [UInt8((universe >> 8) & 0xFF), UInt8(universe & 0xFF)]
        // DMP layer
        p += flagsLength(total - 115)
        p += [0x02, 0xA1, 0x00, 0x00, 0x00, 0x01]
        p += [0x02, 0x01]                 // 513 valori
        p += [0x00]                       // start code
        p += dmx
        return p
    }
}

/// Interfaccia USB Enttec DMX USB Pro (e compatibili: DMXking ultraDMX, ecc.).
public enum EnttecPro {
    /// Messaggio "Output Only Send DMX Packet" (label 6).
    public static func dmxMessage(data: [UInt8]) -> [UInt8] {
        var dmx = Array(data.prefix(512))
        if dmx.count < 512 { dmx += [UInt8](repeating: 0, count: 512 - dmx.count) }
        let len = dmx.count + 1
        return [0x7E, 6, UInt8(len & 0xFF), UInt8(len >> 8), 0x00] + dmx + [0xE7]
    }
}
