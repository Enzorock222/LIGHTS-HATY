#if os(macOS)
import SwiftUI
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
    private let waveHeight: CGFloat = 46
    private let trackHeight: CGFloat = 44
    private let headerWidth: CGFloat = 180

    private enum DragMode { case none, scrub, clip(SelectedClip, TimeInterval) }
    @State private var dragMode: DragMode = .none
    @State private var dragActive = false

    private var topHeight: CGFloat { rulerHeight + waveHeight }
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

            Button { model.addCueAtPlayhead() } label: { Label("Marcatore", systemImage: "flag") }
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
        let top = topHeight, rh = rulerHeight, wh = waveHeight, th = trackHeight

        return Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.11)))

            // Sezioni e forma d'onda
            if let a = analysis {
                for s in a.sections {
                    let r = CGRect(x: s.start * pps, y: rh, width: (s.end - s.start) * pps, height: size.height - rh)
                    ctx.fill(Path(r), with: .color(levelColor(s.level).opacity(0.07)))
                    ctx.fill(Path(CGRect(x: r.minX, y: rh, width: r.width, height: 3)), with: .color(levelColor(s.level)))
                }
                let wf = a.waveform
                if !wf.isEmpty {
                    let dx = a.duration * pps / Double(wf.count)
                    var path = Path()
                    let mid = Double(rh) + Double(wh) / 2
                    let halfHeight = Double(wh) / 2 - 4
                    for (i, v) in wf.enumerated() {
                        let x = Double(i) * dx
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

            // Tracce e clip
            for (ti, track) in show.tracks.enumerated() {
                let y = top + CGFloat(ti) * th
                let row = CGRect(x: 0, y: y, width: size.width, height: th)
                ctx.fill(Path(row), with: .color(track.id == selectedTrack ? Color.accentColor.opacity(0.08) : (ti % 2 == 0 ? Color.white.opacity(0.03) : Color.clear)))
                for clip in track.clips {
                    let r = CGRect(x: clip.start * pps, y: y + 4, width: max(3, clip.duration * pps), height: th - 8)
                    let base = clip.effect.kind.isMovement ? Color(white: 0.45) : clip.effect.color.color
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
    }

    private func handleDrag(_ v: DragGesture.Value) {
        let pps = model.pixelsPerSecond
        let t = Double(v.location.x) / pps
        if !dragActive {
            dragActive = true
            let start = v.startLocation
            if start.y < topHeight {
                dragMode = .scrub
                model.seek(t)
                return
            }
            let ti = Int((start.y - topHeight) / trackHeight)
            guard ti >= 0, ti < model.show.tracks.count else { dragMode = .none; return }
            let track = model.show.tracks[ti]
            model.selectedTrackID = track.id
            let t0 = Double(start.x) / pps
            if let clip = track.clips.last(where: { $0.contains(t0) }) {
                let sel = SelectedClip(trackID: track.id, clipID: clip.id)
                model.selectedClip = sel
                dragMode = .clip(sel, t0 - clip.start)
            } else {
                model.selectedClip = nil
                dragMode = .none
                model.seek(t0)
            }
            return
        }
        switch dragMode {
        case .scrub: model.seek(t)
        case .clip(let sel, let offset):
            if abs(v.translation.width) > 3 { model.moveClip(sel, to: t - offset) }
        case .none: break
        }
    }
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

    private let periods: [(Double, String)] = [(0.25, "1/4 di battito"), (0.5, "1/2 battito"), (1, "1 battito"), (2, "2 battiti"),
                                               (4, "1 battuta"), (8, "2 battute"), (16, "4 battute"), (32, "8 battute")]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clip").font(.headline)
            Picker("Effetto", selection: $clip.effect.kind) {
                ForEach(EffectKind.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            let kind = clip.effect.kind
            if !kind.isMovement {
                if kind != .rainbow {
                    ColorPicker("Colore", selection: colorBinding(\.color), supportsOpacity: false)
                }
                if kind == .fade || kind == .alternate {
                    ColorPicker("Colore 2", selection: colorBinding(\.color2), supportsOpacity: false)
                }
                paletteRow
                slider("Intensità", $clip.effect.intensity, 0...1)
            }
            if kind != .staticLook && kind != .fade && kind != .position && kind != .strobe && kind != .flicker {
                Picker("Periodo", selection: $clip.effect.periodBeats) {
                    ForEach(periods.indices, id: \.self) { i in Text(periods[i].1).tag(periods[i].0) }
                }
                slider("Sfasamento tra fari", $clip.effect.spread, 0...1)
            }
            if kind.isMovement || kind == .breathe {
                if kind != .position { slider(kind == .breathe ? "Profondità" : "Ampiezza", $clip.effect.amplitude, 0...0.5) }
            }
            if kind.isMovement {
                slider("Pan (centro)", $clip.effect.pan, 0...1)
                slider("Tilt (centro)", $clip.effect.tilt, 0...1)
            }
            if kind == .strobe { slider("Velocità strobo", $clip.effect.rate, 0...1) }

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

    private var paletteRow: some View {
        HStack(spacing: 4) {
            ForEach([RGB.red, .orange, .amber, .yellow, .green, .cyan, .blue, .purple, .magenta, .pink, .white, .warmWhite], id: \.self) { c in
                Button { clip.effect.color = c } label: {
                    RoundedRectangle(cornerRadius: 3).fill(c.color).frame(width: 18, height: 18)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.3)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func colorBinding(_ kp: WritableKeyPath<Effect, RGB>) -> Binding<Color> {
        Binding(get: { clip.effect[keyPath: kp].color }, set: { clip.effect[keyPath: kp] = RGB(color: $0) })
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
