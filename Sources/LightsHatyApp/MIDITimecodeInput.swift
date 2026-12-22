#if os(macOS)
import Foundation
import CoreMIDI
import LightsCore

/// Ricezione del MIDI Timecode (MTC) tramite CoreMIDI.
/// QLab lo genera con una Timecode Cue; sullo stesso Mac passa dal "Driver IAC" (cavo MIDI virtuale).
final class MIDITimecodeInput: @unchecked Sendable {
    private var client = MIDIClientRef()
    private var port = MIDIPortRef()
    private var connected: [MIDIEndpointRef] = []
    private var decoder = MTCDecoder()
    private let lock = NSLock()
    var onEvent: ((MTCDecoder.Event) -> Void)?

    init?() {
        var c = MIDIClientRef()
        guard MIDIClientCreateWithBlock("Lights Haty" as CFString, &c, nil) == noErr else { return nil }
        client = c
        var p = MIDIPortRef()
        let status = MIDIInputPortCreateWithBlock(client, "Timecode" as CFString, &p) { [weak self] list, _ in
            self?.handle(list)
        }
        guard status == noErr else { return nil }
        port = p
    }

    deinit {
        disconnect()
        MIDIPortDispose(port)
        MIDIClientDispose(client)
    }

    /// Nomi delle sorgenti MIDI disponibili (es. "Driver IAC Bus 1", interfacce USB).
    static func sourceNames() -> [String] {
        let n = MIDIGetNumberOfSources()
        var out: [String] = []
        for i in 0..<n {
            if let name = name(of: MIDIGetSource(i)) { out.append(name) }
        }
        return out
    }

    static func name(of e: MIDIEndpointRef) -> String? {
        var cf: Unmanaged<CFString>?
        guard MIDIObjectGetStringProperty(e, kMIDIPropertyDisplayName, &cf) == noErr, let s = cf?.takeRetainedValue() else { return nil }
        return s as String
    }

    /// Collega una sorgente per nome; nome vuoto = tutte le sorgenti. Restituisce quante sono collegate.
    @discardableResult
    func connect(sourceName: String) -> Int {
        disconnect()
        let n = MIDIGetNumberOfSources()
        for i in 0..<n {
            let src = MIDIGetSource(i)
            if sourceName.isEmpty || Self.name(of: src) == sourceName {
                if MIDIPortConnectSource(port, src, nil) == noErr { connected.append(src) }
            }
        }
        return connected.count
    }

    func disconnect() {
        for s in connected { MIDIPortDisconnectSource(port, s) }
        connected = []
    }

    private func handle(_ list: UnsafePointer<MIDIPacketList>) {
        var bytes: [UInt8] = []
        for packet in list.unsafeSequence() {
            let len = Int(packet.pointee.length)
            withUnsafeBytes(of: packet.pointee.data) { raw in
                bytes.append(contentsOf: raw.prefix(min(len, raw.count)))
            }
        }
        lock.lock()
        let events = decoder.feed(bytes)
        lock.unlock()
        for e in events { onEvent?(e) }
    }
}
#endif
