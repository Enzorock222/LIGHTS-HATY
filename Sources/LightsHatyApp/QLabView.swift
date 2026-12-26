#if os(macOS)
import SwiftUI
import AppKit
import LightsCore
import LightsOSC
#if canImport(Darwin)
import Darwin
#endif

/// "Segui QLab": il modo più semplice e affidabile per avviare le luci da QLab.
struct FollowQLabBox: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle(isOn: Binding(get: { model.followQLab }, set: { model.setFollowQLab($0) })) {
                        Text("Segui QLab").font(.headline)
                    }
                    .toggleStyle(.switch)
                    Text("(consigliato)").foregroundStyle(.secondary)
                    Spacer()
                    if model.followQLab {
                        Image(systemName: model.followOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(model.followOK ? .green : .orange)
                    }
                }
                if model.followQLab {
                    Text(model.followStatus).foregroundStyle(model.followOK ? Color.primary : Color.orange)
                    if !model.followCueName.isEmpty {
                        Text("Cue in esecuzione: \(model.followCueName)").font(.callout.bold())
                    }
                }
                Text(Self.help).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                let songs = model.show.songList
                if songs.isEmpty {
                    Text("Sulla timeline non ci sono ancora brani: aggiungili dall'editor (Brano → Brani da file audio…).")
                        .font(.callout).foregroundStyle(.orange)
                } else {
                    Text("Nomi da dare alle cue di QLab: " + songs.map { "\"\($0.name)\"" }.joined(separator: ", ")
                         + " · intermezzo: \"\(songs[0].intermission.name)\"")
                        .font(.callout).textSelection(.enabled)
                }
            }
            .padding(6)
        }
    }

    static let help = """
    Lights Haty si collega da solo a QLab (stesso IP e Passcode di "Invio comandi" qui sotto) e guarda quali cue stanno suonando. \
    Quando in QLab parte una cue che ha lo stesso nome di un brano della timeline, il brano parte da solo, a tempo con QLab. \
    Quando quella cue finisce o la fermi, si accende l'intermezzo. Non servono Network Cue né porte: funziona anche con il firewall attivo. \
    Basta che la cue audio (o il Group) in QLab si chiami come il brano.
    """
}

struct QLabView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FollowQLabBox()

                GroupBox("Ricezione comandi OSC (QLab → Lights Haty)") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Porta")
                            TextField("", value: $model.oscPort, format: .number.grouping(.never)).frame(width: 70)
                            if model.oscEnabled {
                                Button("Ferma") { model.stopOSC() }
                                Label("In ascolto", systemImage: "dot.radiowaves.left.and.right").foregroundStyle(.green)
                                Button("Prova ricezione") { model.verifyOSCReception() }
                                    .help("Lights Haty manda un messaggio a se stesso e controlla che arrivi")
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

                TimecodeBox()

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
    Serata con più brani: in Timeline aggiungi i brani con "Brano"; ogni Network Cue manda /haty/play "NOME DEL BRANO" \
    (o il nome dell'intermezzo, es. "INTERMEZZO"). A fine brano l'intermezzo si accende da solo.
    Il patch può essere UDP o TCP. Attenzione: in QLab → Settings → Network → OSC Access la "OSC Listening Port" \
    deve restare 53000, diversa dalla porta qui sopra. Quando QLab invia un comando, nel Registro OSC compare una riga con ←.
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
            ("/haty/list/go [\"lista\"]", "Cue list: GO (prossima cue). Senza nome = la prima lista"),
            ("/haty/list/back [\"lista\"]", "Cue list: torna alla cue precedente"),
            ("/haty/list/cue [\"lista\"] <n>", "Cue list: salta alla cue numero n"),
            ("/haty/list/release [\"lista\"]", "Cue list: rilascia (torna la timeline)"),
            ("/haty/list/releaseall", "Rilascia tutte le cue list"),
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

/// Ricezione del MIDI Timecode (MTC) da QLab.
struct TimecodeBox: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState
    @State private var offsetText = ""

    var body: some View {
        GroupBox("Timecode MTC (QLab → Lights Haty)") {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker("Sorgente MIDI", selection: $model.mtcSourceName) {
                        Text("Tutte le sorgenti").tag("")
                        ForEach(model.mtcSources, id: \.self) { Text($0).tag($0) }
                    }
                    .frame(width: 320)
                    Button { model.refreshMIDISources() } label: { Image(systemName: "arrow.clockwise") }
                        .help("Aggiorna l'elenco delle sorgenti MIDI")
                    if model.mtcEnabled {
                        Button("Ferma") { model.stopMTC() }
                    } else {
                        Button("Avvia") { model.startMTC() }
                    }
                    Spacer()
                    Text(playback.timecodeText.isEmpty ? "--:--:--:--" : playback.timecodeText)
                        .font(.system(size: 20, weight: .semibold, design: .monospaced))
                        .foregroundStyle(model.mtcDriving ? Color.green : Color.secondary)
                }
                Text(model.mtcStatus).font(.caption).foregroundStyle(model.mtcEnabled ? Color.green : Color.secondary)
                HStack {
                    Text("Inizio del brano al timecode")
                    TextField("00:00:00:00", text: $offsetText)
                        .onSubmit { model.timecodeOffsetText = offsetText; offsetText = model.timecodeOffsetText }
                        .font(.system(.body, design: .monospaced))
                        .frame(width: 120)
                    Text("(es. 01:00:00:00 se la Timecode Cue di QLab parte da un'ora)").font(.caption).foregroundStyle(.secondary)
                }
                Text(Self.guideText).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .padding(6)
        }
        .onAppear {
            model.refreshMIDISources()
            offsetText = model.timecodeOffsetText
        }
    }

    static let guideText = """
    Come collegarlo (stesso Mac): apri "Configurazione MIDI Audio" → Finestra → Mostra Studio MIDI → doppio clic su "Driver IAC" → \
    spunta "Il dispositivo è online". In QLab: Workspace Settings → MIDI → assegna "IAC Driver Bus 1" a una MIDI Patch; poi metti \
    nel Group Cue del brano una Timecode Cue (tipo MTC, stessa frequenza fotogrammi) che parte insieme all'audio. \
    Qui scegli "Driver IAC Bus 1" e premi Avvia: lo show segue il timecode, si ferma quando QLab si ferma e si riposiziona quando QLab salta.
    """
}
#endif
