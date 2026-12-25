#if os(macOS)
import SwiftUI
import LightsCore
import LightsAudio

struct AudioView: View {
    @EnvironmentObject var model: AppModel
    @State private var taps: [Date] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GroupBox("Brano") {
                    VStack(alignment: .leading, spacing: 8) {
                        if !model.show.songList.isEmpty {
                            HStack {
                                Button { model.addSongsFromAudioPanel() } label: { Label("Aggiungi brani alla serata…", systemImage: "music.note.list") }
                                Text("Serata con \(model.show.songList.count) brani. Analisi mostrata: \(model.show.song(model.analysisSongID)?.name ?? "nessuna") (clicca un brano nella timeline per cambiarla).")
                                    .font(.callout).foregroundStyle(.secondary)
                                Spacer()
                                if model.isAnalyzing { ProgressView().controlSize(.small); Text("Analisi in corso…") }
                            }
                        } else {
                        HStack {
                            Button { model.importAudioPanel() } label: { Label("Importa brano…", systemImage: "music.note") }
                            if let path = model.show.audioFilePath {
                                Text(URL(fileURLWithPath: path).lastPathComponent).lineLimit(1)
                                Button("Rianalizza") { model.loadAudio(url: URL(fileURLWithPath: path), analyze: true) }
                            } else {
                                Text("Nessun brano caricato (WAV, AIFF, MP3, M4A…)").foregroundStyle(.secondary)
                            }
                            Spacer()
                            if model.isAnalyzing { ProgressView().controlSize(.small); Text("Analisi in corso…") }
                        }
                        }
                        Toggle("Riproduci l'audio da questo Mac (disattiva se l'audio lo suona QLab)", isOn: $model.playAudioLocally)
                    }
                    .padding(6)
                }

                GroupBox("Tempo") {
                    HStack(spacing: 16) {
                        HStack {
                            Text("BPM")
                            TextField("", value: Binding(get: { model.show.beatGrid.bpm },
                                                         set: { model.show.beatGrid = BeatGrid(bpm: max(20, min(300, $0)), offset: model.show.beatGrid.offset); model.markDirty() }),
                                      format: .number.precision(.fractionLength(1)))
                                .frame(width: 70)
                        }
                        Button("Tap tempo") { tap() }
                            .help("Premi a tempo almeno 4 volte")
                        Text("Battuta da \(model.show.beatGrid.beatsPerBar)/4").foregroundStyle(.secondary)
                        if !model.show.beatGrid.beats.isEmpty {
                            Text("\(model.show.beatGrid.beats.count) battiti rilevati (segue le variazioni di tempo)").foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(6)
                }

                if let a = model.analysis {
                    GroupBox("Analisi") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 24) {
                                stat("BPM", String(format: "%.1f", a.bpm))
                                stat("Durata", formatTime(a.duration))
                                stat("Battiti", "\(a.beats.count)")
                                stat("Sezioni", "\(a.sections.count)")
                                stat("Accenti", "\(a.accents.count)")
                            }
                            AnalysisOverview(analysis: a).frame(height: 110)
                            ForEach(Array(a.sections.enumerated()), id: \.offset) { i, s in
                                HStack {
                                    Circle().fill(levelColor(s.level)).frame(width: 8, height: 8)
                                    Text("Sezione \(i + 1)")
                                    Text("\(formatTime(s.start)) → \(formatTime(s.end))").monospacedDigit().foregroundStyle(.secondary)
                                    Text("Energia \(s.level.displayName.lowercased()) (\(Int(s.energy * 100))%)").foregroundStyle(.secondary)
                                    Spacer()
                                    Button("Vai") { model.seek(s.start) }.buttonStyle(.borderless)
                                }
                                .font(.callout)
                            }
                        }
                        .padding(6)
                    }
                }

                GroupBox("Programmazione automatica") {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Genera una timeline completa seguendo ritmo, sezioni ed energia del brano. I fari vengono divisi per ruolo (teste mobili, colore, dimmer, strobo). Il risultato si può poi ritoccare a mano: rigenerando, vengono sostituite solo le tracce \"Auto · …\".")
                            .font(.callout).foregroundStyle(.secondary)
                        Picker("Palette", selection: $model.autoOptions.palette) {
                            ForEach(Palette.allCases, id: \.self) { p in Text(p.displayName).tag(p) }
                        }
                        .frame(maxWidth: 320)
                        HStack {
                            Text("Energia")
                            Slider(value: $model.autoOptions.energy, in: 0...1).frame(maxWidth: 240)
                            Text("\(Int(model.autoOptions.energy * 100))%").monospacedDigit()
                        }
                        Toggle("Strobo sugli accenti più forti", isOn: $model.autoOptions.useStrobe)
                        Toggle("Movimento delle teste mobili", isOn: $model.autoOptions.useMovement)
                        Toggle("Crea un marcatore per ogni sezione", isOn: $model.autoOptions.addCueMarkers)
                        Button { model.runAutoProgram() } label: { Label("Genera programmazione automatica", systemImage: "wand.and.stars") }
                            .controlSize(.large)
                            .disabled(model.analysis == nil || model.isAnalyzing)
                        if model.analysis == nil {
                            Text("Importa prima un brano: verrà analizzato automaticamente.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                }
            }
            .padding(16)
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit())
        }
    }

    private func tap() {
        let now = Date()
        if let last = taps.last, now.timeIntervalSince(last) > 2 { taps = [] }
        taps.append(now)
        if taps.count > 8 { taps.removeFirst() }
        guard taps.count >= 4 else { return }
        let iv = zip(taps.dropFirst(), taps).map { $0.timeIntervalSince($1) }
        let avg = iv.reduce(0, +) / Double(iv.count)
        model.show.beatGrid = BeatGrid(bpm: (60 / avg * 10).rounded() / 10, offset: 0)
        model.markDirty()
    }
}

struct AnalysisOverview: View {
    let analysis: AudioAnalysis

    var body: some View {
        Canvas { ctx, size in
            let d = max(analysis.duration, 0.001)
            for s in analysis.sections {
                let r = CGRect(x: s.start / d * size.width, y: 0, width: (s.end - s.start) / d * size.width, height: size.height)
                ctx.fill(Path(r), with: .color(levelColor(s.level).opacity(0.18)))
            }
            let wf = analysis.waveform
            if !wf.isEmpty {
                let dx = size.width / CGFloat(wf.count)
                var p = Path()
                for (i, v) in wf.enumerated() {
                    let h = CGFloat(v) * size.height * 0.45
                    p.addRect(CGRect(x: CGFloat(i) * dx, y: size.height / 2 - h, width: max(1, dx), height: h * 2))
                }
                ctx.fill(p, with: .color(.white.opacity(0.6)))
            }
            for a in analysis.accents {
                let x = a.time / d * size.width
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height * 0.15 * a.strength + 4))
                ctx.stroke(p, with: .color(.yellow), lineWidth: 1)
            }
        }
        .background(Color.black.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }
}
#endif
