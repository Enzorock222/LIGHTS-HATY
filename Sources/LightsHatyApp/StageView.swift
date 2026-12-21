#if os(macOS)
import SwiftUI
import LightsCore

/// Visualizzazione 2D del palco: ogni faro mostra colore, intensità e (per le teste mobili)
/// la direzione del fascio in tempo reale. I fari si spostano trascinandoli.
struct StageView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState
    @State private var draggingID: UUID?

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let fixtures = model.show.fixtures
            let states = playback.states
            let time = playback.time
            let library = model.library
            let _ = model.libraryVersion

            Canvas { ctx, size in
                // Fondale
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [Color(white: 0.02), Color(white: 0.09)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                // Palco
                let stage = CGRect(x: size.width * 0.04, y: size.height * 0.08, width: size.width * 0.92, height: size.height * 0.84)
                ctx.stroke(Path(roundedRect: stage, cornerRadius: 6), with: .color(.white.opacity(0.12)), lineWidth: 1)
                ctx.draw(Text("PUBBLICO").font(.system(size: 9, weight: .semibold)).foregroundColor(.white.opacity(0.25)),
                         at: CGPoint(x: size.width / 2, y: size.height - 6), anchor: .bottom)

                // Prima i fasci (sotto), poi i corpi dei fari.
                for f in fixtures {
                    let st = states[f.id] ?? .off
                    let caps = library.profile(id: f.profileID)?.mode(named: f.modeName)?.capabilities
                    let p = CGPoint(x: f.position.x * size.width, y: f.position.y * size.height)
                    var level = st.intensity
                    if st.strobe > 0 {
                        let hz = 2 + st.strobe * 18
                        if (time * hz).truncatingRemainder(dividingBy: 1) > 0.35 { level = 0 }
                    }
                    guard level > 0.01 else { continue }
                    let c = st.color.color
                    if caps?.hasPanTilt == true {
                        // direzione: pan → angolo, tilt → lunghezza del fascio
                        let angle = (st.pan - 0.5) * .pi * 1.2
                        let len = 50 + st.tilt * size.height * 0.55
                        let dir = CGPoint(x: sin(angle), y: cos(angle))
                        let end = CGPoint(x: p.x + dir.x * len, y: p.y + dir.y * len)
                        let normal = CGPoint(x: -dir.y, y: dir.x)
                        let w = 8 + st.zoom * 22
                        var beam = Path()
                        beam.move(to: CGPoint(x: p.x + normal.x * 3, y: p.y + normal.y * 3))
                        beam.addLine(to: CGPoint(x: end.x + normal.x * w, y: end.y + normal.y * w))
                        beam.addLine(to: CGPoint(x: end.x - normal.x * w, y: end.y - normal.y * w))
                        beam.addLine(to: CGPoint(x: p.x - normal.x * 3, y: p.y - normal.y * 3))
                        beam.closeSubpath()
                        ctx.fill(beam, with: .linearGradient(Gradient(colors: [c.opacity(0.75 * level), c.opacity(0.05 * level)]),
                                                             startPoint: p, endPoint: end))
                        ctx.fill(Path(ellipseIn: CGRect(x: end.x - w, y: end.y - w * 0.45, width: w * 2, height: w * 0.9)),
                                 with: .color(c.opacity(0.35 * level)))
                    } else {
                        let r = 28 + 30 * level
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                                 with: .radialGradient(Gradient(colors: [c.opacity(0.85 * level), c.opacity(0)]),
                                                       center: p, startRadius: 0, endRadius: r))
                    }
                }
                for f in fixtures {
                    let st = states[f.id] ?? .off
                    let caps = library.profile(id: f.profileID)?.mode(named: f.modeName)?.capabilities
                    let p = CGPoint(x: f.position.x * size.width, y: f.position.y * size.height)
                    let body = caps?.hasPanTilt == true
                        ? Path(roundedRect: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16), cornerRadius: 4)
                        : Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14))
                    ctx.fill(body, with: .color(st.emitted.color.opacity(0.4 + 0.6 * st.intensity)))
                    ctx.stroke(body, with: .color(draggingID == f.id ? .white : Color(white: 0.6)), lineWidth: draggingID == f.id ? 2 : 1)
                    ctx.draw(Text(f.name).font(.system(size: 9)).foregroundColor(.white.opacity(0.7)),
                             at: CGPoint(x: p.x, y: p.y + 11), anchor: .top)
                }
                if fixtures.isEmpty {
                    ctx.draw(Text("Nessun faro: aggiungili dalla sezione \"Patch e gruppi\"").foregroundColor(.secondary),
                             at: CGPoint(x: size.width / 2, y: size.height / 2))
                }
            }
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { v in
                        if draggingID == nil {
                            draggingID = nearest(to: v.startLocation, in: size)
                        }
                        guard let id = draggingID, let i = model.show.fixtures.firstIndex(where: { $0.id == id }) else { return }
                        model.show.fixtures[i].position = StagePosition(x: (v.location.x / size.width).clamped01,
                                                                        y: (v.location.y / size.height).clamped01)
                    }
                    .onEnded { _ in
                        if draggingID != nil { model.markDirty() }
                        draggingID = nil
                    }
            )
        }
    }

    private func nearest(to point: CGPoint, in size: CGSize) -> UUID? {
        var best: (UUID, CGFloat)?
        for f in model.show.fixtures {
            let dx = f.position.x * size.width - point.x
            let dy = f.position.y * size.height - point.y
            let d = (dx * dx + dy * dy).squareRoot()
            if d < 22 && (best == nil || d < best!.1) { best = (f.id, d) }
        }
        return best?.0
    }
}

extension CGFloat {
    var clamped01: Double { Double(Swift.min(1, Swift.max(0, self))) }
}
#endif
