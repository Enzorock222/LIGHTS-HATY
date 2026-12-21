#if os(macOS)
import SwiftUI
import SceneKit
import AppKit
import LightsCore

enum CameraPreset: String, CaseIterable, Identifiable {
    case audience, foh, top, side, stage
    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .audience: return "Pubblico"
        case .foh: return "Regia (FOH)"
        case .top: return "Dall'alto"
        case .side: return "Laterale"
        case .stage: return "Dal palco"
        }
    }
}

/// Nodi di un faro nella scena, da aggiornare a ogni frame.
private final class FixtureNodes {
    let root = SCNNode()
    let yaw = SCNNode()
    let tilt = SCNNode()
    var beam: SCNNode?
    var beamMaterial: SCNMaterial?
    var lensMaterials: [SCNMaterial] = []
    var light: SCNLight?
    var shape: FixtureShape = .par
    var colorless = false
    var beamLength: Double = 8
}

/// Scena 3D: ambiente + palco + oggetti + fari. Si ricostruisce solo quando cambia la composizione;
/// a ogni frame aggiorna colori, intensità e movimento.
final class StageScene {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let envNode = SCNNode()
    private let content = SCNNode()
    private var fixtures: [UUID: FixtureNodes] = [:]
    private var envSignature: Int?
    private var signature: Int?
    var lastCameraToken = -1
    private var dims = StageDimensions(width: 8, depth: 5, deckHeight: 0.6, trussHeight: 3.2)
    private let maxRealLights = 16

    init() {
        scene.rootNode.addChildNode(envNode)
        scene.rootNode.addChildNode(content)
        let cam = SCNCamera()
        cam.zNear = 0.1
        cam.zFar = 400
        cam.fieldOfView = 50
        cam.wantsHDR = true
        cam.bloomIntensity = 0.8
        cam.bloomThreshold = 0.6
        cam.bloomBlurRadius = 8
        cameraNode.camera = cam
        scene.rootNode.addChildNode(cameraNode)
    }

    func sync(show: Show, library: FixtureLibrary) {
        let layout = show.layout
        var he = Hasher()
        he.combine(layout.venue)
        he.combine(layout.dimensions)
        let envSig = he.finalize()
        var h = Hasher()
        h.combine(envSig)
        h.combine(layout.props)
        h.combine(show.fixtures)
        let sig = h.finalize()
        if envSig != envSignature {
            envSignature = envSig
            buildEnvironment(layout)
        }
        guard sig != signature else { return }
        signature = sig
        rebuild(show: show, library: library)
    }

    /// Ambiente (location + palco): ricostruito solo se cambiano location o misure.
    private func buildEnvironment(_ layout: StageLayout) {
        envNode.childNodes.forEach { $0.removeFromParentNode() }
        dims = layout.dimensions

        // Cielo / ambiente
        if layout.venue.isOutdoor {
            scene.background.contents = gradientImage(top: NSColor(srgbRed: 0.02, green: 0.03, blue: 0.08, alpha: 1),
                                                      bottom: NSColor(srgbRed: 0.1, green: 0.1, blue: 0.2, alpha: 1))
        } else {
            scene.background.contents = NSColor.black
        }
        scene.fogStartDistance = 15
        scene.fogEndDistance = 120
        scene.fogColor = NSColor(white: 0.02, alpha: 1)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = layout.venue.isOutdoor ? 120 : 70
        ambient.light?.color = NSColor(srgbRed: 0.55, green: 0.6, blue: 0.8, alpha: 1)
        envNode.addChildNode(ambient)
        envNode.addChildNode(VenueBuilder.build(layout.venue, dims))
    }

    /// Oggetti, americane e fari.
    private func rebuild(show: Show, library: FixtureLibrary) {
        content.childNodes.forEach { $0.removeFromParentNode() }
        fixtures = [:]
        let layout = show.layout
        let geo = StageGeometry(dims)

        // Oggetti
        for p in layout.props {
            let node = PropBuilder.build(p)
            let (x, z) = geo.planPoint(p.position)
            node.position = v3(x, geo.floorHeight(at: p.position), z)
            node.eulerAngles = v3(0, -p.rotation * .pi / 180, 0)
            content.addChildNode(node)
        }

        // Americane: una per ogni "fila" di fari appesi
        let metal = mat(nsColor(0.55, 0.55, 0.57), shiny: true)
        let trussFix = show.fixtures.filter { geo.resolvedMount($0) == .truss }
        var rows: [Double: (Double, Double, Double)] = [:]  // z → (minX, maxX, height)
        for f in trussFix {
            let p = geo.position(of: f)
            let key = (p.z * 2).rounded() / 2
            let cur = rows[key] ?? (p.x, p.x, p.y)
            rows[key] = (min(cur.0, p.x), max(cur.1, p.x), max(cur.2, p.y))
        }
        for (z, r) in rows {
            let y = r.2 + 0.35
            let x0 = min(r.0 - 0.6, -dims.width / 2), x1 = max(r.1 + 0.6, dims.width / 2)
            content.addChildNode(trussSegment(from: v3(x0, y, z), to: v3(x1, y, z), material: metal))
            if layout.venue != .theatre && layout.venue != .festival {
                for x in [x0, x1] {
                    content.addChildNode(trussSegment(from: v3(x, 0, z), to: v3(x, y, z), material: metal))
                }
            }
        }

        // Fari
        var lightCount = 0
        for f in show.fixtures {
            let profile = library.profile(id: f.profileID) ?? show.embeddedProfiles.first { $0.id == f.profileID }
            let mode = profile?.mode(named: f.modeName)
            let shape = f.shape ?? FixtureShape.defaultShape(for: profile, mode: mode)
            let fn = FixtureNodes()
            fn.shape = shape
            fn.colorless = (mode?.capabilities.colorMixing ?? .none) == .none || mode?.capabilities.colorMixing == .whiteOnly
            let pos = geo.position(of: f)
            fn.root.position = v3(pos.x, pos.y, pos.z)
            fn.root.addChildNode(fn.yaw)
            fn.yaw.addChildNode(fn.tilt)
            content.addChildNode(fn.root)
            let mount = geo.resolvedMount(f)
            if mount == .stand {
                let floor = geo.floorHeight(at: f.position)
                fn.root.addChildNode(standNode(height: pos.y - floor))
            }
            fn.beamLength = max(4, min(30, pos.y * 1.6 + 3))
            buildBody(fn, shape: shape, mount: mount, base: geo.baseOrientation(of: f, shape: shape))
            if shape.beamAngle > 0 && lightCount < maxRealLights {
                let ln = SCNNode()
                let l = SCNLight()
                l.type = .spot
                l.spotInnerAngle = CGFloat(shape.beamAngle * 0.6)
                l.spotOuterAngle = CGFloat(shape.beamAngle * 1.3)
                l.attenuationStartDistance = 1
                l.attenuationEndDistance = CGFloat(fn.beamLength * 1.6)
                l.intensity = 0
                ln.light = l
                ln.eulerAngles = v3(-.pi / 2, 0, 0) // il faretto SceneKit punta lungo -Z: lo giriamo verso -Y
                fn.tilt.addChildNode(ln)
                fn.light = l
                lightCount += 1
            } else if shape.beamAngle == 0 && lightCount < maxRealLights {
                let ln = SCNNode()
                let l = SCNLight()
                l.type = .omni
                l.attenuationStartDistance = 0.5
                l.attenuationEndDistance = shape == .strobe ? 14 : 5
                l.intensity = 0
                ln.light = l
                ln.position = v3(0, -0.2, 0)
                fn.tilt.addChildNode(ln)
                fn.light = l
                lightCount += 1
            }
            fixtures[f.id] = fn
        }
    }

    private func standNode(height: Double) -> SCNNode {
        let n = SCNNode()
        let m = mat(nsColor(0.08, 0.08, 0.08))
        n.add(SCNCylinder(radius: 0.025, height: CGFloat(max(0.1, height))), m, at: v3(0, -height / 2, 0))
        for a in [0.0, 2.09, 4.19] {
            n.add(SCNCylinder(radius: 0.015, height: 0.6), m, at: v3(sin(a) * 0.22, -height + 0.22, cos(a) * 0.22), euler: v3(cos(a) * 0.6, 0, -sin(a) * 0.6))
        }
        return n
    }

    private func buildBody(_ fn: FixtureNodes, shape: FixtureShape, mount: FixtureMount, base: BeamOrientation) {
        let body = mat(nsColor(0.07, 0.07, 0.08), shiny: true)
        let lens = lightMat(.black, additive: false)
        fn.lensMaterials = [lens]
        // Staffa di aggancio all'americana
        if mount == .truss { fn.root.add(SCNBox(width: 0.12, height: 0.25, length: 0.12, chamferRadius: 0), body, at: v3(0, 0.22, 0)) }

        switch shape {
        case .movingHead:
            let up = base.tilt > .pi / 2   // a terra: base sotto
            fn.root.add(SCNBox(width: 0.4, height: 0.16, length: 0.32, chamferRadius: 0.03), body, at: v3(0, up ? -0.42 : 0.42, 0))
            fn.yaw.add(SCNBox(width: 0.06, height: 0.4, length: 0.12, chamferRadius: 0.02), body, at: v3(-0.2, up ? -0.18 : 0.18, 0))
            fn.yaw.add(SCNBox(width: 0.06, height: 0.4, length: 0.12, chamferRadius: 0.02), body, at: v3(0.2, up ? -0.18 : 0.18, 0))
            fn.tilt.add(SCNCylinder(radius: 0.14, height: 0.42), body, at: v3(0, 0.02, 0))
            fn.tilt.add(SCNCylinder(radius: 0.11, height: 0.01), lens, at: v3(0, -0.2, 0))
        case .par:
            fn.tilt.add(SCNCylinder(radius: 0.13, height: 0.32), body, at: v3(0, 0.12, 0))
            fn.tilt.add(SCNCylinder(radius: 0.115, height: 0.01), lens, at: v3(0, -0.045, 0))
        case .fresnel:
            fn.tilt.add(SCNCylinder(radius: 0.16, height: 0.38), body, at: v3(0, 0.15, 0))
            fn.tilt.add(SCNCylinder(radius: 0.13, height: 0.01), lens, at: v3(0, -0.045, 0))
            for a in [0.0, .pi / 2, .pi, 3 * .pi / 2] {
                fn.tilt.add(SCNBox(width: 0.3, height: 0.12, length: 0.005, chamferRadius: 0), body,
                            at: v3(sin(a) * 0.17, -0.1, cos(a) * 0.17), euler: v3(0, a, 0))
            }
        case .profile:
            fn.tilt.add(SCNCylinder(radius: 0.1, height: 0.6), body, at: v3(0, 0.25, 0))
            fn.tilt.add(SCNCylinder(radius: 0.08, height: 0.01), lens, at: v3(0, -0.055, 0))
        case .bar:
            fn.tilt.add(SCNBox(width: 1.0, height: 0.1, length: 0.12, chamferRadius: 0.01), body, at: v3(0, 0.05, 0))
            fn.tilt.add(SCNBox(width: 0.94, height: 0.01, length: 0.08, chamferRadius: 0), lens, at: v3(0, -0.005, 0))
        case .tube:
            let along = mount == .stand ? v3(0, 0, 0) : v3(0, 0, .pi / 2)
            let n = fn.root.add(SCNCylinder(radius: 0.03, height: 1.2), lens, at: mount == .stand ? v3(0, 0.6, 0) : v3(0, 0, 0), euler: along)
            _ = n
        case .strobe:
            fn.tilt.add(SCNBox(width: 0.5, height: 0.12, length: 0.25, chamferRadius: 0.02), body, at: v3(0, 0.06, 0))
            fn.tilt.add(SCNBox(width: 0.44, height: 0.01, length: 0.18, chamferRadius: 0), lens, at: v3(0, -0.005, 0))
        case .blinder:
            fn.tilt.add(SCNBox(width: 0.6, height: 0.2, length: 0.32, chamferRadius: 0.02), body, at: v3(0, 0.1, 0))
            for x in [-0.15, 0.15] { fn.tilt.add(SCNCylinder(radius: 0.11, height: 0.01), lens, at: v3(x, -0.005, 0)) }
        case .bulb:
            fn.root.add(SCNCylinder(radius: 0.005, height: 0.3), body, at: v3(0, 0.15, 0))
            fn.root.add(SCNSphere(radius: 0.07), lens, at: v3(0, -0.05, 0))
        case .laser:
            fn.tilt.add(SCNBox(width: 0.25, height: 0.15, length: 0.3, chamferRadius: 0.02), body, at: v3(0, 0.1, 0))
            fn.tilt.add(SCNCylinder(radius: 0.02, height: 0.01), lens, at: v3(0, 0.02, 0))
        }

        // Fascio
        if shape.beamAngle > 0 {
            let L = shape == .laser ? 40 : fn.beamLength
            let r = max(0.01, tan(shape.beamAngle * .pi / 360) * L)
            let cone = SCNCone(topRadius: shape == .laser ? 0.005 : 0.08, bottomRadius: CGFloat(r), height: CGFloat(L))
            let m = lightMat(.black, additive: true)
            let beam = fn.tilt.add(cone, m, at: v3(0, -L / 2 - 0.05, 0))
            fn.beam = beam
            fn.beamMaterial = m
        }
        fn.yaw.eulerAngles = v3(0, base.yaw, 0)
        fn.tilt.eulerAngles = v3(base.tilt, 0, 0)
    }

    /// Aggiorna colori, intensità e movimento (chiamato a ogni frame).
    func update(show: Show, states: [UUID: FixtureState], library: FixtureLibrary, time: TimeInterval) {
        let geo = StageGeometry(dims)
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0
        for f in show.fixtures {
            guard let fn = fixtures[f.id] else { continue }
            let st = states[f.id] ?? .off
            var level = st.intensity
            if st.strobe > 0 {
                let hz = 2 + st.strobe * 18
                if (time * hz).truncatingRemainder(dividingBy: 1) > 0.35 { level = 0 }
            }
            // i fari senza miscelazione colore emettono bianco caldo (alogeno/incandescenza)
            let color = fn.colorless ? RGB(1, 0.72, 0.42) : st.color
            let lensColor = nsColor(color, level * 1.6)
            for m in fn.lensMaterials {
                m.emission.contents = lensColor
                m.diffuse.contents = lensColor
            }
            if let bm = fn.beamMaterial {
                let k = fn.shape == .laser ? 1.2 : (fn.shape == .movingHead ? 0.32 : 0.2)
                bm.emission.contents = nsColor(color, level * k)
                bm.diffuse.contents = nsColor(color, level * k)
                fn.beam?.isHidden = level < 0.01
            }
            if let l = fn.light {
                l.color = nsColor(color)
                l.intensity = CGFloat(level * (fn.shape == .strobe ? 2500 : (fn.shape == .bulb ? 300 : 1400)))
            }
            if fn.shape == .movingHead {
                let profile = library.profile(id: f.profileID)
                let o = geo.orientation(of: f, shape: .movingHead, profile: profile, state: st)
                fn.yaw.eulerAngles = v3(0, o.yaw, 0)
                fn.tilt.eulerAngles = v3(o.tilt, 0, 0)
                if let beam = fn.beam, let cone = beam.geometry as? SCNCone {
                    let L = fn.beamLength
                    let angle = 6 + st.zoom * 30
                    cone.bottomRadius = CGFloat(max(0.05, tan(angle * .pi / 360) * L))
                    fn.light?.spotOuterAngle = CGFloat(angle * 1.3)
                    fn.light?.spotInnerAngle = CGFloat(angle * 0.6)
                }
            }
        }
        SCNTransaction.commit()
    }

    func placeCamera(_ preset: CameraPreset) {
        let W = dims.width, D = dims.depth, top = dims.trussElevation
        let target: SCNVector3
        switch preset {
        case .audience:
            cameraNode.position = v3(0, 1.7, D / 2 + max(8, W * 0.9))
            target = v3(0, dims.deckHeight + 1.8, 0)
        case .foh:
            cameraNode.position = v3(0, top * 0.8 + 2, D / 2 + max(16, W * 1.6))
            target = v3(0, dims.deckHeight + 1.5, 0)
        case .top:
            cameraNode.position = v3(0, top + max(10, W * 1.2), D / 2 + 4)
            target = v3(0, 0, 0)
        case .side:
            cameraNode.position = v3(W / 2 + max(8, W), dims.deckHeight + 3, D / 2 + 3)
            target = v3(0, dims.deckHeight + 1.5, 0)
        case .stage:
            cameraNode.position = v3(0, dims.deckHeight + 1.7, -D / 2 + 0.5)
            target = v3(0, 2, D / 2 + 10)
        }
        cameraNode.look(at: target)
    }

    private func gradientImage(top: NSColor, bottom: NSColor) -> NSImage {
        let img = NSImage(size: NSSize(width: 4, height: 256))
        img.lockFocus()
        NSGradient(starting: bottom, ending: top)?.draw(in: NSRect(x: 0, y: 0, width: 4, height: 256), angle: 90)
        img.unlockFocus()
        return img
    }
}

/// Vista SceneKit dentro SwiftUI.
struct Stage3DRepresentable: NSViewRepresentable {
    let show: Show
    let states: [UUID: FixtureState]
    let time: TimeInterval
    let library: FixtureLibrary
    let libraryVersion: Int
    let camera: CameraPreset
    let cameraToken: Int

    func makeCoordinator() -> StageScene { StageScene() }

    func makeNSView(context: Context) -> SCNView {
        let v = SCNView()
        v.scene = context.coordinator.scene
        v.allowsCameraControl = true
        v.backgroundColor = .black
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 60
        context.coordinator.sync(show: show, library: library)
        context.coordinator.placeCamera(camera)
        context.coordinator.lastCameraToken = cameraToken
        v.pointOfView = context.coordinator.cameraNode
        context.coordinator.update(show: show, states: states, library: library, time: time)
        return v
    }

    func updateNSView(_ v: SCNView, context: Context) {
        let c = context.coordinator
        _ = libraryVersion
        c.sync(show: show, library: library)
        if c.lastCameraToken != cameraToken {
            c.lastCameraToken = cameraToken
            c.placeCamera(camera)
            v.pointOfView = c.cameraNode
        }
        c.update(show: show, states: states, library: library, time: time)
    }
}

/// Vista 3D completa con scelta dell'inquadratura.
struct Stage3DView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var playback: PlaybackState
    var showControls = true

    var body: some View {
        ZStack(alignment: .topLeading) {
            Stage3DRepresentable(show: model.show, states: playback.states, time: playback.time, library: model.library,
                                 libraryVersion: model.libraryVersion, camera: model.cameraPreset, cameraToken: model.cameraToken)
            if showControls {
                HStack(spacing: 6) {
                    ForEach(CameraPreset.allCases) { p in
                        Button(p.displayName) {
                            model.cameraPreset = p
                            model.cameraToken += 1
                        }
                        .controlSize(.small)
                    }
                    Text("Trascina per ruotare · scorri per lo zoom").font(.caption2).foregroundStyle(.secondary)
                }
                .padding(6)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                .padding(8)
            }
        }
    }
}
#endif
