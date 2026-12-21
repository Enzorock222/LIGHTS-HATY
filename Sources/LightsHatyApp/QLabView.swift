#if os(macOS)
import SwiftUI
import AppKit
import LightsCore
import LightsOSC
#if canImport(Darwin)
import Darwin
#endif

struct QLabView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Ricezione comandi OSC (QLab → Lights Haty)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Porta")
                            TextField("", value: $model.oscPort, format: .number.grouping(.never)).frame(width: 70)
                            if model.oscEnabled {
                                Button("Ferma") { model.stopOSC() }
                                Label("In ascolto", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(.green)
                            } else {
                                Button("Avvia") { model.startOSC() }
                            }
                            Spacer()
                            Text("IP di questo Mac: \(localIPs().joined(separator: ", "))").foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        if let e = model.oscError { Text(e).foregroundStyle(.orange) }
                        Text(Self.instructions).font(.callout).textSelection(.enabled)
                        commandTable
                    }
                    .padding(6)
                }

                GroupBox("Invio comandi (Lights Haty → QLab)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("IP del Mac con QLab")
                            TextField("127.0.0.1", text: $model.qlabHost).frame(width: 140)
                            Text("Passcode OSC")
                            SecureField("(se impostato in QLab)", text: $model.qlabPasscode).frame(width: 150)
                        }
                        HStack {
                            Button("GO") { model.sendToQLab { try $0.go() } }
                            Button("Stop tutto") { model.sendToQLab { try $0.stopAll() } }
                            Text("Porta QLab: 53000").foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                }

                GroupBox("Scaletta (show richiamabili per nome con /haty/play \"nome\")") {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach($model.setlist) { $e in
                            HStack {
                                TextField("Nome", text: $e.name).frame(width: 200)
                                Text(e.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button("Apri") { model.open(url: URL(fileURLWithPath: e.path)) }
                                Button {
                                    let id = e.id
                                    DispatchQueue.main.async { model.setlist.removeAll { $0.id == id } }
                                } label: { Image(systemName: "trash") }.buttonStyle(.borderless)
                            }
                        }
                        Button { addToSetlist() } label: { Label("Aggiungi show alla scaletta…", systemImage: "plus") }
                    }
                    .padding(6)
                }

                GroupBox("Registro OSC") {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(model.oscLog.prefix(60).enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        }
                        if model.oscLog.isEmpty { Text("Nessun messaggio").foregroundStyle(.secondary) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                }
            }
            .padding(16)
        }
    }

    static let instructions = """
    In QLab 5: Impostazioni del workspace → Network → aggiungi una destinazione "Lights Haty" di tipo OSC con l'IP di questo Mac \
    (127.0.0.1 se QLab è sullo stesso Mac) e la porta qui sopra. Poi in scaletta crea una Network Cue con quella destinazione e \
    il messaggio, ad esempio /haty/play "Nome show". Mettila in gruppo con la Audio Cue del brano (avvio simultaneo) e disattiva \
    "Riproduci l'audio da questo Mac" nella sezione Audio: QLab suona, Lights Haty segue.
    """

    private var commandTable: some View {
        let rows: [(String, String)] = [
            ("/haty/play [\"nome\"]", "Avvia dall'inizio (opzionale: carica lo show con quel nome dalla scaletta)"),
            ("/haty/resume", "Riprende dalla posizione attuale"),
            ("/haty/pause", "Pausa"),
            ("/haty/stop", "Stop e ritorno all'inizio"),
            ("/haty/go", "Salta al prossimo marcatore"),
            ("/haty/cue \"nome\" | n", "Salta al marcatore per nome o numero"),
            ("/haty/seek <secondi>", "Sposta il cursore"),
            ("/haty/sync <secondi>", "Allinea il tempo (corregge se lo scarto supera 40 ms)"),
            ("/haty/blackout 1|0", "Blackout on/off"),
            ("/haty/master <0..1>", "Master generale"),
        ]
        return VStack(alignment: .leading, spacing: 3) {
            ForEach(rows.indices, id: \.self) { i in
                let r = rows[i]
                HStack(alignment: .top) {
                    Text(r.0).font(.system(size: 12, design: .monospaced)).frame(width: 220, alignment: .leading).textSelection(.enabled)
                    Text(r.1).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func addToSetlist() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [AppModel.showType, .json]
        p.allowsMultipleSelection = true
        guard p.runModal() == .OK else { return }
        for url in p.urls {
            let name = (try? Show.decode(Data(contentsOf: url)).name) ?? url.deletingPathExtension().lastPathComponent
            model.setlist.append(SetlistEntry(name: name, path: url.path))
        }
    }

    private func localIPs() -> [String] {
        var out: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return ["?"] }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            if let sa = p.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                let ip = String(cString: host)
                if ip != "127.0.0.1" { out.append(ip) }
            }
            ptr = p.pointee.ifa_next
        }
        return out.isEmpty ? ["127.0.0.1"] : out
    }
}
#endif
