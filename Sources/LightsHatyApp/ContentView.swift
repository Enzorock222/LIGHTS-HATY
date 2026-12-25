#if os(macOS)
import SwiftUI
import AppKit
import LightsCore

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $model.sidebar) { item in
                Label(item.title, systemImage: item.icon).tag(item)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            VStack(spacing: 0) {
                TransportBar()
                Divider()
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                StatusBar()
            }
        }
        .navigationTitle(model.show.name + (model.isDirty ? " — modificato" : ""))
    }

    @ViewBuilder private var detail: some View {
        switch model.sidebar ?? .show {
        case .show: ShowEditorView()
        case .cues: CuesView()
        case .stage: StageEditorView()
        case .patch: PatchView()
        case .library: LibraryView()
        case .audio: AudioView()
        case .remap: RemapView()
        case .outputs: OutputsView()
        case .qlab: QLabView()
        }
    }
}

struct TransportBar: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState

    var body: some View {
        HStack(spacing: 14) {
            Button { model.stop() } label: { Image(systemName: "stop.fill") }
                .help("Stop e torna all'inizio")
            Button { model.togglePlay() } label: {
                Image(systemName: playback.isPlaying ? "pause.fill" : "play.fill").frame(width: 18)
            }
            .help("Play / Pausa (barra spaziatrice)")
            Button("GO") { model.goNextCue() }
                .help("Salta al prossimo marcatore e avvia")

            Text(formatTime(playback.time))
                .font(.system(size: 20, weight: .semibold, design: .monospaced))
                .frame(width: 120, alignment: .leading)
            Text(barBeat)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(String(format: "%.1f BPM", model.show.beatGrid.bpm))
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(.secondary)

            Spacer()

            if let look = model.activeIntermission {
                Button { model.clearIntermission() } label: {
                    Label("Intermezzo: \(look.name)", systemImage: "pause.circle")
                }
                .tint(.orange)
                .help("Intermezzo acceso. Clic per spegnerlo e tornare alla timeline.")
            } else if let song = model.show.song(at: playback.time) {
                Text(song.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Image(systemName: "sun.max")
                Slider(value: $model.master, in: 0...1).frame(width: 110)
            }
            .help("Master generale")
            Toggle(isOn: $model.blackout) { Text("Blackout") }
                .toggleStyle(.button)
                .tint(.red)
            Button { model.importAudioPanel() } label: { Label("Audio", systemImage: "music.note") }
            Button { model.save() } label: { Label("Salva", systemImage: "square.and.arrow.down") }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var barBeat: String {
        let b = model.show.beatGrid.beatPosition(at: playback.time)
        let per = model.show.beatGrid.beatsPerBar
        let bi = Int(floor(max(0, b)))
        return "Battuta \(bi / per + 1) · \(bi % per + 1)"
    }
}

struct StatusBar: View {
    @EnvironmentObject var model: AppModel
    var body: some View {
        HStack {
            Text(model.statusMessage).lineLimit(1)
            Spacer()
            if model.isAnalyzing { ProgressView().controlSize(.small) }
            let outs = model.engine.activeOutputs
            Image(systemName: outs.isEmpty ? "bolt.slash" : "bolt.fill")
                .foregroundStyle(outs.isEmpty ? Color.secondary : Color.green)
            Text(outs.isEmpty ? "Nessuna uscita DMX attiva" : outs.joined(separator: ", ")).lineLimit(1)
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(model.oscEnabled ? Color.green : Color.secondary)
            Text(model.oscEnabled ? "OSC :\(model.oscPort)" : "OSC spento")
        }
        .font(.caption)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.bar)
    }
}

func formatTime(_ t: TimeInterval) -> String {
    let t = max(0, t)
    let m = Int(t) / 60
    let s = Int(t) % 60
    let cs = Int((t - floor(t)) * 100)
    return String(format: "%02d:%02d.%02d", m, s, cs)
}

extension RGB {
    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
    init(color: Color) {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .white
        self.init(Double(ns.redComponent), Double(ns.greenComponent), Double(ns.blueComponent))
    }
}

#endif
