#if os(macOS)
import SwiftUI
import AppKit
import LightsCore
import LightsAudio

struct ShowEditorView: View {
    var body: some View {
        HStack(spacing: 0) {
            VSplitView {
                StagePreview()
                    .frame(minHeight: 180, idealHeight: 320)
                ShowTimelineView()
                    .frame(minHeight: 200, idealHeight: 340)
            }
            Divider()
            InspectorView()
                .frame(width: 300)
        }
    }
}

// MARK: - Timeline

struct ShowTimelineView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState

    private let rulerHeight: CGFloat = 26
    private let songHeight: CGFloat = 30
    private let waveHeight: CGFloat = 46
    /// Distanza in pixel entro cui si "prende" il bordo di un clip o di un brano.
    private let edgeGrab: CGFloat = 7
    private let trackHeight: CGFloat = 44
    private let headerWidth: CGFloat = 180

    private enum DragMode {
        case none, scrub
        case clip(SelectedClip, TimeInterval)
        case clipStart(SelectedClip), clipEnd(SelectedClip)
        case song(UUID, TimeInterval), songStart(UUID), songEnd(UUID)
    }
    @State private var dragMode: DragMode = .none
    @State private var dragActive = false

    private var topHeight: CGFloat { rulerHeight + songHeight + waveHeight }
    private var contentHeight: CGFloat { topHeight + CGFloat(max(1, model.show.tracks.count)) * trackHeight + 10 }
    private var contentWidth: CGFloat { CGFloat(model.show.duration * model.pixelsPerSecond) + 80 }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView(.vertical) {
                HStack(alignment: .top, spacing: 0) {
                    trackHeaders
                    Divider()
                    ScrollView(.horizontal) {
                        canvas
                            .frame(width: contentWidth, height: contentHeight)
                    }
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Menu {
                Button("Tutti i fari") { model.addTrack(groupID: nil) }
                ForEach(model.show.groups) { g in
                    Button(g.name) { model.addTrack(groupID: g.id) }
                }
            } label: { Label("Traccia", systemImage: "plus.rectangle") }
            .fixedSize()

            Menu {
                ForEach(EffectKind.allCases, id: \.self) { k in
                    Button(k.displayName) { model.addClip(kind: k) }
                }
            } label: { Label("Effetto al cursore", systemImage: "plus.square.on.square") }
            .fixedSize()
            .disabled(model.show.tracks.isEmpty)

            Menu {
                Button("Brani da file audio…") { model.addSongsFromAudioPanel() }
                Button("Brano vuoto (3 minuti)") { model.addEmptySong() }
                if model.show.songList.isEmpty && model.show.audioFilePath != nil {
                    Divider()
                    Button("Trasforma lo show attuale nel primo brano") { model.songFromCurrentShow() }
                }
            } label: { Label("Brano", systemImage: "music.note.list") }
            .fixedSize()
            .help("Aggiungi i brani della serata: ognuno si richiama da QLab con /haty/play \"nome\"")

            Button { model.addCueAtPlayhead() } label: { Label("Marcatore", systemImage: "flag") }
            Button { model.splitAtPlayhead() } label: { Label("Taglia", systemImage: "scissors") }
                .help("Taglia in due, nel punto del cursore rosso, il clip selezionato (o i clip della traccia selezionata)")
            Button { model.duplicateSelectedClip() } label: { Image(systemName: "plus.square.on.square") }
                .help("Duplica il clip selezionato").disabled(model.selectedClip == nil)
            Button { model.deleteSelectedClip() } label: { Image(systemName: "trash") }
                .help("Elimina il clip selezionato").disabled(model.selectedClip == nil)

            Spacer()
            Toggle("Aggancia ai battiti", isOn: $model.snapToBeat)
            Image(systemName: "minus.magnifyingglass")
            Slider(value: $model.pixelsPerSecond, in: 5...300).frame(width: 140)
            Image(systemName: "plus.magnifyingglass")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var trackHeaders: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Marcatori / tempo").font(.caption2).foregroundStyle(.secondary)
                Text("Brani").font(.caption.weight(.semibold))
                Text(model.analysis == nil ? "Nessun audio analizzato" : "Forma d'onda e sezioni")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(width: headerWidth, height: topHeight, alignment: .leading)
            .padding(.leading, 8)

            ForEach($model.show.tracks) { $track in
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.name).font(.callout).lineLimit(1)
                        Text(model.show.group(track.groupID)?.name ?? "Tutti i fari")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { track.muted.toggle() } label: {
                        Image(systemName: track.muted ? "speaker.slash.fill" : "speaker.wave.2")
                    }
                    .buttonStyle(.borderless)
                    .help("Disattiva/attiva la traccia")
                }
                .padding(.horizontal, 8)
                .frame(width: headerWidth + 8, height: trackHeight)
                .background(model.selectedTrackID == track.id ? Color.accentColor.opacity(0.25) : Color.clear)
                .contentShape(Rectangle())
                .onTapGesture { model.selectedTrackID = track.id; model.selectedClip = nil }
                .contextMenu {
                    Button("Elimina traccia") {
                        let id = track.id
                        DispatchQueue.main.async {
                            model.selectedTrackID = nil
                            model.selectedClip = nil
                            model.show.tracks.removeAll { $0.id == id }
                            model.markDirty()
                        }
                    }
                }
            }
        }
    }

    private var canvas: some View {
        let show = model.show
        let pps = model.pixelsPerSecond
        let analysis = model.analysis
        let selected = model.selectedClip
        let selectedTrack = model.selectedTrackID
        let time = playback.time
        let top = topHeight, rh = rulerHeight, wh = waveHeight, th = trackHeight, sh = songHeight
        let songs = show.songList
        let selectedSong = model.selectedSongID
        let analysisOffset = show.song(model.analysisSongID)?.start ?? 0

        return Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.11)))

            // Sezioni e forma d'onda
            // Fondo dei brani: una fascia leggera per tutta l'altezza
            for (i, song) in songs.enumerated() {
                let r = CGRect(x: song.start * pps, y: rh, width: song.duration * pps, height: size.height - rh)
                ctx.fill(Path(r), with: .color(songColor(i).opacity(song.id == selectedSong ? 0.10 : 0.05)))
            }

            if let a = analysis {
                for s in a.sections {
                    let r = CGRect(x: (s.start + analysisOffset) * pps, y: rh + sh, width: (s.end - s.start) * pps, height: size.height - rh - sh)
                    ctx.fill(Path(r), with: .color(levelColor(s.level).opacity(0.07)))
                    ctx.fill(Path(CGRect(x: r.minX, y: rh + sh, width: r.width, height: 3)), with: .color(levelColor(s.level)))
                }
                let wf = a.waveform
                if !wf.isEmpty {
                    let dx = a.duration * pps / Double(wf.count)
                    var path = Path()
                    let mid = Double(rh + sh) + Double(wh) / 2
                    let halfHeight = Double(wh) / 2 - 4
                    for (i, v) in wf.enumerated() {
                        let x = Double(i) * dx + analysisOffset * pps
                        let h = Double(v) * halfHeight
                        path.addRect(CGRect(x: x, y: mid - h, width: max(1, dx * 0.8), height: h * 2))
                    }
                    ctx.fill(path, with: .color(Color(white: 0.55)))
                }
            }

            // Griglia ritmica
            let grid = show.beatGrid
            let beatPx = grid.beatDuration * pps
            let lastBeat = Int(grid.beatPosition(at: show.duration))
            if beatPx > 4 {
                for b in 0...max(0, lastBeat) {
                    let x = grid.time(ofBeat: Double(b)) * pps
                    let isBar = b % grid.beatsPerBar == 0
                    if !isBar && beatPx < 10 { continue }
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: isBar ? 0 : rh * 0.6))
                    p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(Color.white.opacity(isBar ? 0.16 : 0.06)), lineWidth: 1)
                    if isBar && (beatPx * 4 > 28 || (b / grid.beatsPerBar) % 4 == 0) {
                        ctx.draw(Text("\(b / grid.beatsPerBar + 1)").font(.system(size: 9)).foregroundColor(.secondary),
                                 at: CGPoint(x: x + 3, y: 7), anchor: .topLeading)
                    }
                }
            }

            // Marcatori
            for c in show.cues {
                let x = c.time * pps
                var p = Path()
                p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                ctx.stroke(p, with: .color(.yellow.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                ctx.draw(Text(c.name).font(.system(size: 9, weight: .semibold)).foregroundColor(.yellow),
                         at: CGPoint(x: x + 3, y: rh - 2), anchor: .bottomLeading)
            }

            // Corsia dei brani
            ctx.fill(Path(CGRect(x: 0, y: rh, width: size.width, height: sh)), with: .color(Color.black.opacity(0.25)))
            if songs.isEmpty {
                ctx.draw(Text("Nessun brano: usa \"Brano\" nella barra qui sopra per mettere in fila i brani della serata")
                            .font(.system(size: 10)).foregroundColor(.secondary),
                         at: CGPoint(x: 8, y: rh + sh / 2), anchor: .leading)
            }
            for (i, song) in songs.enumerated() {
                let r = CGRect(x: song.start * pps, y: rh + 3, width: max(4, song.duration * pps), height: sh - 6)
                let rr = Path(roundedRect: r, cornerRadius: 5)
                let c = songColor(i)
                let isSel = song.id == selectedSong
                ctx.fill(rr, with: .color(c.opacity(isSel ? 0.85 : 0.6)))
                ctx.stroke(rr, with: .color(isSel ? .white : c), lineWidth: isSel ? 2 : 1)
                if isSel {
                    for x in [r.minX + 2, r.maxX - 4] {
                        ctx.fill(Path(roundedRect: CGRect(x: x, y: r.minY + 4, width: 2, height: r.height - 8), cornerRadius: 1), with: .color(.white))
                    }
                }
                if r.width > 30 {
                    ctx.draw(Text("\(i + 1) · \(song.name)").font(.system(size: 11, weight: .bold)).foregroundColor(.white),
                             in: r.insetBy(dx: 8, dy: 6))
                }
            }

            // Tracce e clip
            for (ti, track) in show.tracks.enumerated() {
                let y = top + CGFloat(ti) * th
                let row = CGRect(x: 0, y: y, width: size.width, height: th)
                ctx.fill(Path(row), with: .color(track.id == selectedTrack ? Color.accentColor.opacity(0.08) : (ti % 2 == 0 ? Color.white.opacity(0.03) : Color.clear)))
                for clip in track.clips {
                    let r = CGRect(x: clip.start * pps, y: y + 4, width: max(3, clip.duration * pps), height: th - 8)
                    let base = clip.effect.affectsMovement ? Color(white: 0.45) : clip.effect.color.color
                    let rr = Path(roundedRect: r, cornerRadius: 4)
                    ctx.fill(rr, with: .color(base.opacity(track.muted ? 0.15 : 0.45)))
                    if clip.fadeIn > 0 {
                        var f = Path()
                        f.move(to: CGPoint(x: r.minX, y: r.maxY)); f.addLine(to: CGPoint(x: r.minX + clip.fadeIn * pps, y: r.minY))
                        ctx.stroke(f, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    }
                    if clip.fadeOut > 0 {
                        var f = Path()
                        f.move(to: CGPoint(x: r.maxX - clip.fadeOut * pps, y: r.minY)); f.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                        ctx.stroke(f, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    }
                    let isSel = selected?.clipID == clip.id
                    ctx.stroke(rr, with: .color(isSel ? .white : base), lineWidth: isSel ? 2 : 1)
                    if isSel && r.width > 12 {
                        // maniglie sui bordi: trascinale per accorciare o allungare
                        for x in [r.minX + 2, r.maxX - 4] {
                            ctx.fill(Path(roundedRect: CGRect(x: x, y: r.minY + 6, width: 2, height: r.height - 12), cornerRadius: 1), with: .color(.white))
                        }
                    }
                    if r.width > 40 {
                        ctx.draw(Text(clip.effect.kind.displayName).font(.system(size: 10, weight: .medium)).foregroundColor(.white),
                                 in: r.insetBy(dx: 5, dy: 3))
                    }
                }
            }

            // Cursore di riproduzione
            let px = time * pps
            var ph = Path()
            ph.move(to: CGPoint(x: px, y: 0)); ph.addLine(to: CGPoint(x: px, y: size.height))
            ctx.stroke(ph, with: .color(.red), lineWidth: 1.5)
        }
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in handleDrag(v) }
                .onEnded { _ in dragMode = .none; dragActive = false }
        )
        .onContinuousHover { phase in
            switch phase {
            case .active(let p):
                if isOverEdge(p) { NSCursor.resizeLeftRight.set() } else { NSCursor.arrow.set() }
            case .ended:
                NSCursor.arrow.set()
            }
        }
    }

    private enum Hit {
        case none, ruler
        case song(SongBlock, Edge?)
        case clip(SelectedClip, Clip, Edge?)
        case track(Track)
        enum Edge { case start, end }
    }

    /// Cosa c'è sotto il punto p della timeline (con i bordi "presi" entro qualche pixel).
    private func hit(_ p: CGPoint) -> Hit {
        let pps = Double(model.pixelsPerSecond)
        let x = Double(p.x)
        func edge(_ start: TimeInterval, _ end: TimeInterval) -> Hit.Edge? {
            let sx = start * pps, ex = end * pps
            let grab = min(Double(edgeGrab), max(2, (ex - sx) / 3))
            if abs(x - ex) <= grab { return .end }
            if abs(x - sx) <= grab { return .start }
            return nil
        }
        if p.y < rulerHeight { return .ruler }
        if p.y < rulerHeight + songHeight {
            let songs = model.show.songList
            // prima i bordi (anche appena fuori dal blocco), poi il corpo
            for song in songs.reversed() {
                if let e = edge(song.start, song.end) { return .song(song, e) }
            }
            if let song = songs.last(where: { x >= $0.start * pps && x <= $0.end * pps }) { return .song(song, nil) }
            return .ruler
        }
        if p.y < topHeight { return .ruler }
        let ti = Int((p.y - topHeight) / trackHeight)
        guard ti >= 0, ti < model.show.tracks.count else { return .none }
        let track = model.show.tracks[ti]
        let selectedID = model.selectedClip?.clipID
        // Il clip selezionato ha la precedenza per i bordi.
        let ordered = track.clips.sorted { ($0.id == selectedID ? 1 : 0) > ($1.id == selectedID ? 1 : 0) }
        for c in ordered {
            if let e = edge(c.start, c.end) { return .clip(SelectedClip(trackID: track.id, clipID: c.id), c, e) }
        }
        let t = x / pps
        if let c = track.clips.last(where: { $0.contains(t) }) {
            return .clip(SelectedClip(trackID: track.id, clipID: c.id), c, nil)
        }
        return .track(track)
    }

    private func isOverEdge(_ p: CGPoint) -> Bool {
        switch hit(p) {
        case .song(_, let e): return e != nil
        case .clip(_, _, let e): return e != nil
        default: return false
        }
    }

    private func handleDrag(_ v: DragGesture.Value) {
        let pps = model.pixelsPerSecond
        let t = max(0, Double(v.location.x) / pps)
        if !dragActive {
            dragActive = true
            let t0 = Double(v.startLocation.x) / pps
            switch hit(v.startLocation) {
            case .none:
                dragMode = .none
            case .ruler:
                dragMode = .scrub
                model.seek(t)
            case .song(let song, let e):
                model.selectedSongID = song.id
                model.selectedClip = nil
                model.selectedTrackID = nil
                switch e {
                case .start: dragMode = .songStart(song.id)
                case .end: dragMode = .songEnd(song.id)
                case nil: dragMode = .song(song.id, t0 - song.start)
                }
            case .clip(let sel, let clip, let e):
                model.selectedTrackID = sel.trackID
                model.selectedClip = sel
                model.selectedSongID = nil
                switch e {
                case .start: dragMode = .clipStart(sel)
                case .end: dragMode = .clipEnd(sel)
                case nil: dragMode = .clip(sel, t0 - clip.start)
                }
            case .track(let track):
                model.selectedTrackID = track.id
                model.selectedClip = nil
                model.selectedSongID = nil
                dragMode = .none
                model.seek(t0)
            }
            return
        }
        let moved = abs(v.translation.width) > 3
        switch dragMode {
        case .scrub: model.seek(t)
        case .clip(let sel, let offset): if moved { model.moveClip(sel, to: t - offset) }
        case .clipStart(let sel): if moved { model.resizeClip(sel, start: t) }
        case .clipEnd(let sel): if moved { model.resizeClip(sel, end: t) }
        case .song(let id, let offset): if moved { model.moveSong(id, to: t - offset) }
        case .songStart(let id): if moved { model.resizeSong(id, start: t) }
        case .songEnd(let id): if moved { model.resizeSong(id, end: t) }
        case .none: break
        }
    }
}

/// Colore di un brano sulla timeline (alternati, per distinguerli).
func songColor(_ i: Int) -> Color {
    let palette: [Color] = [.purple, .teal, .indigo, .pink, .orange, .mint, .blue, .brown]
    return palette[i % palette.count]
}

func levelColor(_ l: EnergyLevel) -> Color {
    switch l {
    case .low: return .blue
    case .mid: return .orange
    case .high: return .red
    }
}

// MARK: - Inspector

struct InspectorView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let sel = model.selectedClip, let binding = model.clipBinding(sel) {
                    ClipInspector(clip: binding)
                } else if let sid = model.selectedSongID, model.show.song(sid) != nil {
                    SongInspector(songID: sid)
                } else if let tid = model.selectedTrackID, let ti = model.show.tracks.firstIndex(where: { $0.id == tid }) {
                    TrackInspector(track: $model.show.tracks[ti])
                } else {
                    Text("Inspector").font(.headline)
                    Text("Seleziona un clip sulla timeline per modificarne effetto, colori, tempi e dissolvenze.\n\nClic sul righello: sposta il cursore.\nTrascina un clip: lo sposti (agganciato ai battiti).\nBarra spaziatrice: play/pausa.")
                        .font(.callout).foregroundStyle(.secondary)
                    Divider()
                    CueListView()
                }
            }
            .padding(12)
        }
    }
}

struct TrackInspector: View {
    @EnvironmentObject var model: AppModel
    @Binding var track: Track

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Traccia").font(.headline)
            TextField("Nome", text: $track.name)
            Picker("Gruppo", selection: $track.groupID) {
                Text("Tutti i fari").tag(UUID?.none)
                ForEach(model.show.groups) { g in Text(g.name).tag(UUID?.some(g.id)) }
            }
            Toggle("Disattivata", isOn: $track.muted)
            Text("\(track.clips.count) clip").foregroundStyle(.secondary)
            Divider()
            CueListView()
        }
    }
}

struct CueListView: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Marcatori (richiamabili da QLab)").font(.subheadline.weight(.semibold))
            if model.show.cues.isEmpty {
                Text("Nessun marcatore. Usa \"Marcatore\" nella barra della timeline.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(model.show.cues.sorted { $0.time < $1.time }.enumerated()), id: \.element.id) { i, c in
                HStack {
                    Text("\(i + 1)").font(.caption.monospacedDigit()).frame(width: 20)
                    Text(c.name).lineLimit(1)
                    Spacer()
                    Text(formatTime(c.time)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Button { model.seek(c.time) } label: { Image(systemName: "arrow.right.circle") }.buttonStyle(.borderless)
                    Button { model.show.cues.removeAll { $0.id == c.id }; model.markDirty() } label: { Image(systemName: "xmark.circle") }
                        .buttonStyle(.borderless)
                }
            }
        }
    }
}

struct ClipInspector: View {
    @EnvironmentObject var model: AppModel
    @Binding var clip: Clip

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clip").font(.headline)
            EffectParamsEditor(effect: $clip.effect)

            Divider()
            Text("Tempi").font(.subheadline.weight(.semibold))
            number("Inizio (s)", $clip.start)
            number("Durata (s)", $clip.duration)
            number("Dissolvenza in entrata (s)", $clip.fadeIn)
            number("Dissolvenza in uscita (s)", $clip.fadeOut)
            HStack {
                Button("Durata: 1 battuta") { clip.duration = model.show.beatGrid.beatDuration * 4 }
                Button("4 battute") { clip.duration = model.show.beatGrid.beatDuration * 16 }
            }
            .controlSize(.small)
            HStack {
                Button { model.duplicateSelectedClip() } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                Spacer()
                Button(role: .destructive) { model.deleteSelectedClip() } label: { Label("Elimina", systemImage: "trash") }
            }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text(String(format: "%.2f", value.wrappedValue)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            Slider(value: value, in: range)
        }
    }

    private func number(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.caption)
            Spacer()
            TextField("", value: value, format: .number.precision(.fractionLength(2)))
                .frame(width: 80)
                .multilineTextAlignment(.trailing)
        }
    }
}
#endif

#if os(macOS)
/// Inspector di un brano: nome (uguale alla cue di QLab), tempi, audio e intermezzo che segue.
struct SongInspector: View {
    @EnvironmentObject var model: AppModel
    let songID: UUID

    var body: some View {
        if let song = model.show.song(songID), let binding = model.songBinding(songID) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Brano").font(.headline)
                TextField("Nome", text: binding.name)
                Text("Il nome deve essere uguale a quello nella Network Cue di QLab:")
                    .font(.caption).foregroundStyle(.secondary)
                Text("/haty/play \"\(song.name)\"")
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)

                Divider()
                Text("Tempi").font(.subheadline.weight(.semibold))
                numberRow("Inizio (s)", Binding(get: { song.start }, set: { model.moveSong(songID, to: $0) }))
                numberRow("Durata (s)", Binding(get: { song.duration }, set: { model.resizeSong(songID, end: song.start + $0) }))
                Text("Trascina il brano nella corsia \"Brani\" per spostarlo insieme alle sue luci; trascina i bordi per accorciarlo o allungarlo.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button { model.seek(song.start) } label: { Label("Vai all'inizio", systemImage: "backward.end") }
                    Button { model.playSong(song) } label: { Label("Prova", systemImage: "play") }
                }
                .controlSize(.small)

                Divider()
                Text("Audio").font(.subheadline.weight(.semibold))
                Text(song.audioFilePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "Nessun file audio")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let bpm = song.bpm { Text(String(format: "%.1f BPM", bpm)).font(.caption).foregroundStyle(.secondary) }
                Button("Scegli file audio…") { model.chooseAudio(for: songID) }.controlSize(.small)

                Divider()
                Text("Intermezzo dopo il brano").font(.subheadline.weight(.semibold))
                Text("Quando il brano finisce si accende questo look, finché QLab non avvia il brano successivo. Da QLab si richiama anche con /haty/play \"\(song.intermission.name)\".")
                    .font(.caption).foregroundStyle(.secondary)
                TextField("Nome (per QLab)", text: binding.intermission.name)
                ColorPicker("Colore", selection: Binding(get: { song.intermission.color.color },
                                                         set: { c in model.updateSong(songID) { $0.intermission.color = RGB(color: c) } }),
                            supportsOpacity: false)
                valueSlider("Intensità", binding.intermission.intensity, 0...1)
                numberRow("Dissolvenza (s)", binding.intermission.fade)
                Picker("Fari", selection: binding.intermission.groupID) {
                    Text("Tutti i fari").tag(UUID?.none)
                    ForEach(model.show.groups) { g in Text(g.name).tag(UUID?.some(g.id)) }
                }
                HStack {
                    Button("Prova intermezzo") { model.pause(); model.startIntermission(song.intermission, after: song) }
                    if model.activeIntermission != nil { Button("Spegni") { model.clearIntermission() } }
                }
                .controlSize(.small)

                Divider()
                Button(role: .destructive) { model.deleteSong(songID) } label: { Label("Elimina brano", systemImage: "trash") }
                Text("Le luci programmate restano sulla timeline.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func numberRow(_ title: String, _ value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.caption)
            Spacer()
            TextField("", value: value, format: .number.precision(.fractionLength(1)))
                .frame(width: 80)
                .multilineTextAlignment(.trailing)
        }
    }
}
#endif
