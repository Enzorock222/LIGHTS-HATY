#if os(macOS)
import SwiftUI
import LightsCore

// MARK: - Editor dello stage (sezione "Stage e location")

struct StageEditorView: View {
    @EnvironmentObject var model: AppModel
    @State private var showLibrarySheet = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                StageToolbar(showLibrarySheet: $showLibrarySheet)
                Divider()
                HSplitView {
                    StagePlanView()
                        .frame(minWidth: 320)
                    Stage3DView()
                        .frame(minWidth: 420)
                }
            }
            Divider()
            StageInspector()
                .frame(width: 290)
        }
        .sheet(isPresented: $showLibrarySheet) { AddFixtureSheet() }
    }
}

struct StageToolbar: View {
    @EnvironmentObject var model: AppModel
    @Binding var showLibrarySheet: Bool

    var body: some View {
        let layout = model.show.layout
        HStack(spacing: 10) {
            Menu {
                ForEach(VenueKind.allCases) { v in
                    Button { model.setVenue(v) } label: { Label(v.displayName, systemImage: v.icon) }
                }
            } label: { Label(layout.venue.displayName, systemImage: layout.venue.icon) }
            .fixedSize()
            .help("Location: cambia l'ambiente e le misure tipiche del palco")

            dimField("Largh.", \.width)
            dimField("Prof.", \.depth)
            dimField("Palco h", \.deckHeight)
            dimField("Americana h", \.trussHeight)

            Divider().frame(height: 18)

            Menu {
                ForEach(PropCategory.allCases, id: \.self) { cat in
                    Section(cat.displayName) {
                        ForEach(PropKind.allCases.filter { $0.category == cat }) { k in
                            Button(k.displayName) { model.addProp(k) }
                        }
                    }
                }
                Divider()
                Button("Formazione band di esempio") { model.applyBandTemplate() }
            } label: { Label("Musicisti e strumenti", systemImage: "music.mic") }
            .fixedSize()

            Menu {
                ForEach(LightPreset.all) { p in
                    Button(p.name) { model.addLight(p) }
                }
                Divider()
                Button("Dalla libreria (tutte le marche)…") { showLibrarySheet = true }
            } label: { Label("Luci", systemImage: "lightbulb.led") }
            .fixedSize()
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private func dimField(_ title: String, _ kp: WritableKeyPath<StageDimensions, Double>) -> some View {
        HStack(spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField("", value: Binding(get: { model.show.layout.dimensions[keyPath: kp] },
                                         set: { v in model.updateDimensions { $0[keyPath: kp] = v } }),
                      format: .number.precision(.fractionLength(1)))
                .frame(width: 44)
            Text("m").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Pianta in metri

struct PlanMapping {
    let dims: StageDimensions
    let size: CGSize
    let minX: Double, maxX: Double, minZ: Double, maxZ: Double
    let scale: Double
    let ox: Double, oy: Double

    init(dims: StageDimensions, size: CGSize) {
        self.dims = dims
        self.size = size
        minX = -dims.width / 2 - 1.5
        maxX = dims.width / 2 + 1.5
        minZ = -dims.depth / 2 - 1
        maxZ = dims.depth / 2 + max(3, dims.depth * 0.6)
        scale = max(1, min(Double(size.width) / (maxX - minX), Double(size.height) / (maxZ - minZ)))
        ox = (Double(size.width) - (maxX - minX) * scale) / 2
        oy = (Double(size.height) - (maxZ - minZ) * scale) / 2
    }

    func point(_ x: Double, _ z: Double) -> CGPoint {
        CGPoint(x: ox + (x - minX) * scale, y: oy + (z - minZ) * scale)
    }

    func world(_ p: CGPoint) -> (x: Double, z: Double) {
        ((Double(p.x) - ox) / scale + minX, (Double(p.y) - oy) / scale + minZ)
    }
}

struct StagePlanView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState
    @State private var dragging: StageSelection?
    @State private var grabOffset: (Double, Double) = (0, 0)

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            let show = model.show
            let states = playback.states
            let selection = model.stageSelection
            let library = model.library
            let _ = model.libraryVersion
            Canvas { ctx, size in
                draw(ctx: ctx, size: size, show: show, states: states, selection: selection, library: library)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in drag(v, size: size) }
                    .onEnded { _ in dragging = nil }
            )
        }
        .background(Color(white: 0.06))
    }

    private func draw(ctx: GraphicsContext, size: CGSize, show: Show, states: [UUID: FixtureState],
                      selection: StageSelection?, library: FixtureLibrary) {
        let layout = show.layout
        let d = layout.dimensions
        let m = PlanMapping(dims: d, size: size)
        let geo = StageGeometry(d)

        // Zona pubblico
        let aud = CGRect(origin: m.point(m.minX, d.depth / 2), size: CGSize(width: (m.maxX - m.minX) * m.scale, height: (m.maxZ - d.depth / 2) * m.scale))
        ctx.fill(Path(aud), with: .color(Color(white: 0.1)))
        ctx.draw(Text("PUBBLICO").font(.system(size: 10, weight: .semibold)).foregroundColor(.white.opacity(0.3)),
                 at: CGPoint(x: aud.midX, y: aud.maxY - 12))

        // Palco con griglia di 1 m
        let stage = CGRect(origin: m.point(-d.width / 2, -d.depth / 2), size: CGSize(width: d.width * m.scale, height: d.depth * m.scale))
        ctx.fill(Path(stage), with: .color(Color(white: 0.16)))
        var grid = Path()
        var x = -d.width / 2
        while x <= d.width / 2 + 0.001 {
            grid.move(to: m.point(x, -d.depth / 2)); grid.addLine(to: m.point(x, d.depth / 2)); x += 1
        }
        var z = -d.depth / 2
        while z <= d.depth / 2 + 0.001 {
            grid.move(to: m.point(-d.width / 2, z)); grid.addLine(to: m.point(d.width / 2, z)); z += 1
        }
        ctx.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 0.5)
        ctx.stroke(Path(stage), with: .color(.white.opacity(0.5)), lineWidth: 1.5)
        ctx.draw(Text(String(format: "%.1f m", d.width)).font(.system(size: 10)).foregroundColor(.secondary),
                 at: CGPoint(x: stage.midX, y: stage.minY - 8))
        ctx.draw(Text(String(format: "%.1f m", d.depth)).font(.system(size: 10)).foregroundColor(.secondary),
                 at: CGPoint(x: stage.minX - 6, y: stage.midY), anchor: .trailing)
        ctx.draw(Text("FONDO").font(.system(size: 8)).foregroundColor(.secondary), at: CGPoint(x: stage.midX, y: stage.minY + 8))

        // Americane
        var trussRows = Set<Double>()
        for f in show.fixtures where geo.resolvedMount(f) == .truss {
            trussRows.insert((geo.position(of: f).z * 2).rounded() / 2)
        }
        for tz in trussRows {
            var p = Path()
            p.move(to: m.point(-d.width / 2 - 0.6, tz)); p.addLine(to: m.point(d.width / 2 + 0.6, tz))
            ctx.stroke(p, with: .color(Color(white: 0.55)), style: StrokeStyle(lineWidth: max(2, 0.3 * m.scale), dash: [4, 3]))
        }

        // Oggetti
        for prop in layout.props {
            let (px, pz) = geo.planPoint(prop.position)
            let c = m.point(px, pz)
            let fw = prop.kind.footprint.width * m.scale, fd = prop.kind.footprint.depth * m.scale
            var t = ctx
            t.translateBy(x: c.x, y: c.y)
            t.rotate(by: .degrees(prop.rotation))
            let isSel = selection == .prop(prop.id)
            if prop.kind.isMusician {
                let r = 0.28 * m.scale
                let body = Path(ellipseIn: CGRect(x: -r, y: -r * 0.6, width: r * 2, height: r * 1.2))
                t.fill(body, with: .color(prop.color.color.opacity(0.9)))
                t.fill(Path(ellipseIn: CGRect(x: -r * 0.4, y: -r * 0.4, width: r * 0.8, height: r * 0.8)), with: .color(Color(red: 0.8, green: 0.62, blue: 0.5)))
                t.stroke(body, with: .color(isSel ? .white : .white.opacity(0.4)), lineWidth: isSel ? 2 : 1)
                // freccia verso cui guarda
                var a = Path()
                a.move(to: CGPoint(x: 0, y: r * 0.6)); a.addLine(to: CGPoint(x: 0, y: r * 1.1))
                t.stroke(a, with: .color(.white.opacity(0.5)), lineWidth: 1)
            } else {
                let rect = CGRect(x: -fw / 2, y: -fd / 2, width: fw, height: fd)
                let shape = Path(roundedRect: rect, cornerRadius: min(4, fd / 4))
                t.fill(shape, with: .color(categoryColor(prop.kind.category).opacity(0.55)))
                t.stroke(shape, with: .color(isSel ? .white : .white.opacity(0.35)), lineWidth: isSel ? 2 : 1)
            }
            ctx.draw(Text(prop.name).font(.system(size: 9)).foregroundColor(.white.opacity(0.85)),
                     at: CGPoint(x: c.x, y: c.y + max(fd / 2, 0.3 * m.scale) + 7))
        }

        // Fari
        for f in show.fixtures {
            let pos = geo.position(of: f)
            let c = m.point(pos.x, pos.z)
            let st = states[f.id] ?? .off
            let profile = library.profile(id: f.profileID) ?? show.embeddedProfiles.first { $0.id == f.profileID }
            let shape = f.shape ?? FixtureShape.defaultShape(for: profile, mode: profile?.mode(named: f.modeName))
            let colorless = profile?.mode(named: f.modeName).map { $0.capabilities.colorMixing == .none || $0.capabilities.colorMixing == .whiteOnly } ?? false
            let col = (colorless ? RGB(1, 0.72, 0.42) : st.color).scaled(0.25 + 0.75 * st.intensity).color
            let s = max(8, 0.35 * m.scale)
            let isSel = selection == .fixture(f.id)
            let path: Path
            switch shape {
            case .movingHead: path = Path(roundedRect: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s), cornerRadius: s / 5)
            case .bar, .tube: path = Path(roundedRect: CGRect(x: c.x - s * 1.4, y: c.y - s / 5, width: s * 2.8, height: s / 2.5), cornerRadius: 2)
            case .strobe, .blinder: path = Path(roundedRect: CGRect(x: c.x - s * 0.8, y: c.y - s / 3, width: s * 1.6, height: s / 1.5), cornerRadius: 2)
            case .bulb, .laser: path = Path(ellipseIn: CGRect(x: c.x - s / 3, y: c.y - s / 3, width: s / 1.5, height: s / 1.5))
            default: path = Path(ellipseIn: CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s))
            }
            ctx.fill(path, with: .color(col))
            ctx.stroke(path, with: .color(isSel ? .white : Color(white: 0.7)), lineWidth: isSel ? 2.5 : 1)
            // direzione del fascio
            let dir = geo.orientation(of: f, shape: shape, profile: profile, state: st).direction
            let hl = (dir.x * dir.x + dir.z * dir.z).squareRoot()
            if hl > 0.05 && shape.beamAngle > 0 {
                var a = Path()
                a.move(to: c)
                a.addLine(to: CGPoint(x: c.x + dir.x / hl * s * 1.2, y: c.y + dir.z / hl * s * 1.2))
                ctx.stroke(a, with: .color(col.opacity(0.9)), lineWidth: 1.5)
            }
            if isSel || m.scale > 45 {
                ctx.draw(Text(f.name).font(.system(size: 8)).foregroundColor(.white.opacity(0.7)), at: CGPoint(x: c.x, y: c.y - s / 2 - 6))
            }
        }
    }

    private func categoryColor(_ c: PropCategory) -> Color {
        switch c {
        case .musicians: return .orange
        case .instruments: return Color(red: 0.6, green: 0.35, blue: 0.2)
        case .audio: return Color(white: 0.35)
        case .stage: return Color(red: 0.25, green: 0.3, blue: 0.5)
        }
    }

    private func drag(_ v: DragGesture.Value, size: CGSize) {
        let layout = model.show.layout
        let m = PlanMapping(dims: layout.dimensions, size: size)
        let geo = StageGeometry(layout.dimensions)
        let w = m.world(v.location)
        if dragging == nil {
            let s = m.world(v.startLocation)
            dragging = hitTest(x: s.x, z: s.z, scale: m.scale)
            model.stageSelection = dragging
            switch dragging {
            case .fixture(let id):
                if let f = model.show.fixtures.first(where: { $0.id == id }) {
                    let p = geo.planPoint(f.position); grabOffset = (s.x - p.x, s.z - p.z)
                }
            case .prop(let id):
                if let pr = layout.props.first(where: { $0.id == id }) {
                    let p = geo.planPoint(pr.position); grabOffset = (s.x - p.x, s.z - p.z)
                }
            case .none: break
            }
            return
        }
        guard abs(v.translation.width) + abs(v.translation.height) > 2 else { return }
        var np = geo.normalized(x: w.x - grabOffset.0, z: w.z - grabOffset.1)
        np.x = min(1.4, max(-0.4, np.x))
        np.y = min(2.5, max(-0.3, np.y))
        switch dragging {
        case .fixture(let id):
            if let i = model.show.fixtures.firstIndex(where: { $0.id == id }) { model.show.fixtures[i].position = np }
        case .prop(let id):
            var l = model.show.layout
            if let i = l.props.firstIndex(where: { $0.id == id }) {
                np.x = min(1.1, max(-0.1, np.x))
                l.props[i].position = np
                model.show.layout = l
            }
        case .none: break
        }
    }

    private func hitTest(x: Double, z: Double, scale: Double) -> StageSelection? {
        let layout = model.show.layout
        let geo = StageGeometry(layout.dimensions)
        let tol = max(0.3, 10 / scale)
        var best: (StageSelection, Double)?
        for f in model.show.fixtures {
            let p = geo.position(of: f)
            let dd = ((p.x - x) * (p.x - x) + (p.z - z) * (p.z - z)).squareRoot()
            if dd < tol && (best == nil || dd < best!.1) { best = (.fixture(f.id), dd) }
        }
        if let best { return best.0 }
        // oggetti: l'ultimo disegnato (in cima) vince
        for prop in layout.props.reversed() {
            let (px, pz) = geo.planPoint(prop.position)
            let a = -prop.rotation * .pi / 180
            let dx = x - px, dz = z - pz
            let lx = dx * cos(a) - dz * sin(a), lz = dx * sin(a) + dz * cos(a)
            let fw = max(prop.kind.footprint.width, 0.5) / 2, fd = max(prop.kind.footprint.depth, 0.5) / 2
            if abs(lx) <= fw && abs(lz) <= fd { return .prop(prop.id) }
        }
        return nil
    }
}

// MARK: - Inspector dello stage

struct StageInspector: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                switch model.stageSelection {
                case .prop(let id):
                    if let i = model.show.layout.props.firstIndex(where: { $0.id == id }) {
                        PropInspector(index: i)
                    }
                case .fixture(let id):
                    if let i = model.show.fixtures.firstIndex(where: { $0.id == id }) {
                        StageFixtureInspector(fixture: $model.show.fixtures[i])
                    }
                case .none:
                    overview
                }
            }
            .padding(12)
        }
    }

    private var overview: some View {
        let l = model.show.layout
        return VStack(alignment: .leading, spacing: 8) {
            Text("Stage").font(.headline)
            Label(l.venue.displayName, systemImage: l.venue.icon)
            Text(String(format: "Palco %.1f × %.1f m · piano a %.1f m · americana a %.1f m dal palco",
                        l.dimensions.width, l.dimensions.depth, l.dimensions.deckHeight, l.dimensions.trussHeight))
                .font(.caption).foregroundStyle(.secondary)
            Text("\(l.props.filter { $0.kind.isMusician }.count) musicisti · \(l.props.filter { !$0.kind.isMusician }.count) oggetti · \(model.show.fixtures.count) luci")
                .font(.caption)
            Divider()
            Text("Come si usa").font(.subheadline.weight(.semibold))
            Text("• Scegli la location e scrivi le misure reali del palco.\n• Aggiungi musicisti, strumenti e luci dai menu in alto: puoi metterne quanti vuoi.\n• Trascinali nella pianta (vista dall'alto, il pubblico è in basso).\n• Clicca un elemento per modificarlo qui: rotazione, colore, montaggio, altezza, puntamento.\n• Nella vista 3D trascina per ruotare, scorri per lo zoom, o scegli un'inquadratura.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct PropInspector: View {
    @EnvironmentObject var model: AppModel
    let index: Int

    private var prop: Binding<StageProp> {
        Binding(get: { model.show.layout.props[min(index, model.show.layout.props.count - 1)] },
                set: { v in var l = model.show.layout; if index < l.props.count { l.props[index] = v; model.show.layout = l } })
    }

    var body: some View {
        let geo = StageGeometry(model.show.layout.dimensions)
        let p = prop.wrappedValue
        VStack(alignment: .leading, spacing: 10) {
            Text(p.kind.displayName).font(.headline)
            TextField("Nome", text: prop.name)
            ColorPicker(p.kind.isMusician ? "Colore abiti" : "Colore", selection: Binding(get: { p.color.color }, set: { prop.wrappedValue.color = RGB(color: $0) }), supportsOpacity: false)
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text("Rotazione").font(.caption); Spacer(); Text("\(Int(p.rotation))°").font(.caption.monospacedDigit()) }
                Slider(value: prop.rotation, in: -180...180, step: 5)
            }
            metersRow(geo: geo, position: prop.position)
            HStack {
                Button { model.duplicateStageSelection() } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                Spacer()
                Button(role: .destructive) { model.deleteStageSelection() } label: { Label("Elimina", systemImage: "trash") }
            }
        }
    }
}

struct StageFixtureInspector: View {
    @EnvironmentObject var model: AppModel
    @Binding var fixture: PatchedFixture

    var body: some View {
        let geo = StageGeometry(model.show.layout.dimensions)
        let profile = model.library.profile(id: fixture.profileID)
        let autoShape = FixtureShape.defaultShape(for: profile, mode: profile?.mode(named: fixture.modeName))
        VStack(alignment: .leading, spacing: 10) {
            Text("Luce").font(.headline)
            TextField("Nome", text: $fixture.name)
            Text(profile?.displayName ?? fixture.profileID).font(.caption).foregroundStyle(.secondary)
            Text("Universo \(fixture.universe) · indirizzo \(fixture.address) · \(profile?.mode(named: fixture.modeName)?.capabilities.summary ?? "")")
                .font(.caption).foregroundStyle(.secondary)
            Picker("Forma", selection: $fixture.shape) {
                Text("Automatica (\(autoShape.displayName))").tag(FixtureShape?.none)
                ForEach(FixtureShape.allCases) { s in Text(s.displayName).tag(FixtureShape?.some(s)) }
            }
            Picker("Montaggio", selection: Binding(get: { fixture.mount ?? .truss }, set: { fixture.mount = $0 })) {
                ForEach(FixtureMount.allCases) { m in Text(m.displayName).tag(m) }
            }
            Picker("Puntamento", selection: $fixture.aim) {
                Text("Automatico").tag(FixtureAim?.none)
                ForEach(FixtureAim.allCases) { a in Text(a.displayName).tag(FixtureAim?.some(a)) }
            }
            Toggle("Altezza automatica", isOn: Binding(get: { fixture.height == nil },
                                                        set: { auto in fixture.height = auto ? nil : geo.position(of: fixture).y }))
            if fixture.height != nil {
                HStack {
                    Text("Altezza da terra").font(.caption)
                    Spacer()
                    TextField("", value: Binding(get: { fixture.height ?? 0 }, set: { fixture.height = max(0, $0) }),
                              format: .number.precision(.fractionLength(2))).frame(width: 60)
                    Text("m").font(.caption)
                }
            } else {
                Text(String(format: "Altezza attuale: %.2f m da terra", geo.position(of: fixture).y)).font(.caption).foregroundStyle(.secondary)
            }
            metersRow(geo: geo, position: $fixture.position)
            HStack {
                Button { model.duplicateStageSelection() } label: { Label("Duplica", systemImage: "plus.square.on.square") }
                Spacer()
                Button(role: .destructive) { model.deleteStageSelection() } label: { Label("Elimina", systemImage: "trash") }
            }
            Text("Indirizzo DMX, modo e gruppi si modificano in \"Patch e gruppi\".").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Posizione in metri dal centro del palco (x) e dal bordo del palco (profondità).
func metersRow(geo: StageGeometry, position: Binding<StagePosition>) -> some View {
    let p = geo.planPoint(position.wrappedValue)
    let d = geo.dimensions
    return VStack(alignment: .leading, spacing: 4) {
        Text("Posizione").font(.caption.weight(.semibold))
        HStack {
            Text("Dal centro").font(.caption)
            Spacer()
            TextField("", value: Binding(get: { p.x }, set: { position.wrappedValue = geo.normalized(x: $0, z: p.z) }),
                      format: .number.precision(.fractionLength(2))).frame(width: 60)
            Text("m").font(.caption)
        }
        HStack {
            Text("Dal bordo palco").font(.caption)
            Spacer()
            TextField("", value: Binding(get: { d.depth / 2 - p.z }, set: { position.wrappedValue = geo.normalized(x: p.x, z: d.depth / 2 - $0) }),
                      format: .number.precision(.fractionLength(2))).frame(width: 60)
            Text("m").font(.caption)
        }
        Text("Dal centro: negativo = sinistra (visto dal pubblico). Dal bordo: negativo = verso il pubblico.")
            .font(.caption2).foregroundStyle(.secondary)
    }
}

// MARK: - Anteprima nella vista "Timeline e palco"

struct StagePreview: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .topTrailing) {
            switch model.stagePreviewMode {
            case .threeD: Stage3DView()
            case .plan: StagePlanView()
            case .flat: StageView()
            }
            Picker("", selection: $model.stagePreviewMode) {
                ForEach(StagePreviewMode.allCases) { m in Text(m.title).tag(m) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 180)
            .padding(8)
        }
    }
}
#endif
