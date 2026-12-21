#if os(macOS)
import SceneKit
import AppKit
import LightsCore

/// Costruisce in 3D (stile semplificato) gli ambienti delle location e il palco.
enum VenueBuilder {
    static func build(_ venue: VenueKind, _ d: StageDimensions) -> SCNNode {
        let root = SCNNode()
        let W = d.width, D = d.depth, deck = d.deckHeight
        let top = d.trussElevation
        let front = D / 2

        // Pavimento della sala
        let floorColor: NSColor
        switch venue {
        case .club: floorColor = nsColor(0.07, 0.07, 0.08)
        case .theatre: floorColor = nsColor(0.18, 0.05, 0.06)
        case .festival: floorColor = nsColor(0.08, 0.14, 0.06)
        case .alley: floorColor = nsColor(0.16, 0.16, 0.17)
        case .beachKiosk, .beachParty: floorColor = nsColor(0.42, 0.36, 0.25)
        case .piazza: floorColor = nsColor(0.3, 0.28, 0.25)
        case .rooftop: floorColor = nsColor(0.2, 0.2, 0.21)
        case .garden: floorColor = nsColor(0.1, 0.22, 0.08)
        case .church: floorColor = nsColor(0.35, 0.33, 0.3)
        }
        root.box(120, 0.1, 120, mat(floorColor), y: -0.1)

        // Palco
        let deckColor: NSColor = (venue == .beachKiosk || venue == .garden || venue == .theatre) ? nsColor(0.28, 0.17, 0.09) : nsColor(0.06, 0.06, 0.06)
        if deck > 0.01 {
            root.box(W, deck, D, mat(deckColor), y: 0)
            root.box(W, 0.02, D, mat(deckColor.blended(withFraction: 0.15, of: .white) ?? deckColor, shiny: true), y: deck)
        } else {
            root.box(W, 0.02, D, mat(deckColor), y: 0)
        }

        switch venue {
        case .club: club(root, W, D, deck, top)
        case .theatre: theatre(root, W, D, deck, top)
        case .festival: festival(root, W, D, deck, top)
        case .alley: alley(root, W, D, top)
        case .beachKiosk: beach(root, W, D, top, kiosk: true)
        case .beachParty: beach(root, W, D, top, kiosk: false)
        case .piazza: piazza(root, W, D, deck, top)
        case .rooftop: rooftop(root, W, D, top)
        case .garden: garden(root, W, D, top)
        case .church: church(root, W, D, deck, top)
        }
        _ = front
        return root
    }

    // MARK: Ambienti

    static func club(_ r: SCNNode, _ W: Double, _ D: Double, _ deck: Double, _ top: Double) {
        let brick = mat(nsColor(0.22, 0.1, 0.07))
        let dark = mat(nsColor(0.05, 0.05, 0.05))
        let h = top + 1.5
        r.box(W + 10, h, 0.3, brick, z: -D / 2 - 0.5)
        r.box(0.3, h, 22, brick, x: -(W / 2 + 5), z: 5)
        r.box(0.3, h, 22, brick, x: W / 2 + 5, z: 5)
        r.box(W + 10, 0.2, 22, dark, y: h, z: 5)
        // pannelli fonoassorbenti
        for i in 0..<4 {
            r.box(1.0, 1.4, 0.1, dark, x: -(W / 2 + 4.8), y: 1.2, z: Double(i) * 3 + 1)
            r.box(1.0, 1.4, 0.1, dark, x: W / 2 + 4.8, y: 1.2, z: Double(i) * 3 + 1)
        }
        // bancone in fondo alla sala
        r.box(5, 1.1, 0.8, mat(nsColor(0.3, 0.18, 0.1)), x: 0, z: D / 2 + 12)
        r.box(5, 0.04, 0.9, mat(nsColor(0.6, 0.45, 0.25), emission: nsColor(0.15, 0.08, 0.02), shiny: true), y: 1.1, z: D / 2 + 12)
        // transenna
        barrier(r, W, z: D / 2 + 1.5)
    }

    static func theatre(_ r: SCNNode, _ W: Double, _ D: Double, _ deck: Double, _ top: Double) {
        let gold = mat(nsColor(0.55, 0.42, 0.18), shiny: true)
        let velvet = mat(nsColor(0.35, 0.02, 0.04))
        let black = mat(nsColor(0.03, 0.03, 0.03))
        let archH = top + 1
        // arco di proscenio
        r.box(1.2, archH, 0.8, gold, x: -(W / 2 + 0.6), z: D / 2 - 0.2)
        r.box(1.2, archH, 0.8, gold, x: W / 2 + 0.6, z: D / 2 - 0.2)
        r.box(W + 2.4, 1.4, 0.8, gold, y: archH, z: D / 2 - 0.2)
        // sipari laterali e mantovana
        r.box(1.5, archH, 0.3, velvet, x: -(W / 2 - 0.5), z: D / 2 - 0.7)
        r.box(1.5, archH, 0.3, velvet, x: W / 2 - 0.5, z: D / 2 - 0.7)
        r.box(W, 1.2, 0.3, velvet, y: archH - 1.2, z: D / 2 - 0.7)
        // fondale nero e quinte
        r.box(W + 4, archH + 2, 0.2, black, z: -D / 2 - 0.3)
        for i in 0..<3 {
            let z = -D / 2 + D * Double(i + 1) / 4
            r.box(1, archH, 0.1, black, x: -(W / 2 + 0.2), z: z)
            r.box(1, archH, 0.1, black, x: W / 2 + 0.2, z: z)
        }
        // muri di sala e palchetti
        let wall = mat(nsColor(0.3, 0.06, 0.07))
        r.box(0.3, archH + 4, 24, wall, x: -(W / 2 + 6), z: D / 2 + 12)
        r.box(0.3, archH + 4, 24, wall, x: W / 2 + 6, z: D / 2 + 12)
        for side in [-1.0, 1.0] {
            for lvl in 0..<2 {
                for i in 0..<4 {
                    let z = D / 2 + 4 + Double(i) * 4.5
                    let y = 3 + Double(lvl) * 2.6
                    r.box(1.2, 0.9, 3.8, gold, x: side * (W / 2 + 5.3), y: y, z: z)
                }
            }
        }
        // poltrone
        let seat = mat(nsColor(0.45, 0.03, 0.05))
        for row in 0..<10 {
            for col in stride(from: -W / 2 + 0.5, through: W / 2 - 0.5, by: 0.6) {
                r.box(0.5, 0.9, 0.5, seat, x: col, z: D / 2 + 3 + Double(row) * 1.0)
            }
        }
    }

    static func festival(_ r: SCNNode, _ W: Double, _ D: Double, _ deck: Double, _ top: Double) {
        let metal = mat(nsColor(0.6, 0.6, 0.62), shiny: true)
        let roofH = top + 2.5
        let xs = [-(W / 2 + 1.5), W / 2 + 1.5]
        let zs = [-D / 2 - 0.5, D / 2 + 0.3]
        for x in xs { for z in zs { r.addChildNode(trussSegment(from: v3(x, 0, z), to: v3(x, roofH, z), material: metal)) } }
        for z in zs { r.addChildNode(trussSegment(from: v3(xs[0], roofH, z), to: v3(xs[1], roofH, z), material: metal)) }
        for x in xs { r.addChildNode(trussSegment(from: v3(x, roofH, zs[0]), to: v3(x, roofH, zs[1]), material: metal)) }
        // tetto ad arco stilizzato
        let roof = SCNBox(width: CGFloat(W + 6), height: 0.3, length: CGFloat(D + 3), chamferRadius: 0.5)
        r.add(roof, mat(nsColor(0.04, 0.04, 0.05)), at: v3(0, roofH + 1.2, 0))
        // fondale
        r.box(W + 2, roofH, 0.2, mat(nsColor(0.04, 0.04, 0.05)), z: -D / 2 - 0.8)
        // ledwall laterali e PA
        let screen = mat(nsColor(0.02, 0.02, 0.04), emission: nsColor(0.05, 0.08, 0.2))
        for side in [-1.0, 1.0] {
            r.box(4.5, 3, 0.2, screen, x: side * (W / 2 + 5), y: deck + 1.5, z: D / 2 - 1)
            r.box(0.3, deck + 1.5, 0.3, metal, x: side * (W / 2 + 5), z: D / 2 - 1)
            for i in 0..<8 {
                r.box(1.0, 0.35, 0.7, mat(nsColor(0.05, 0.05, 0.05)), x: side * (W / 2 + 2.2), y: roofH - 1 - Double(i) * 0.38, z: D / 2)
            }
        }
        barrier(r, W + 4, z: D / 2 + 2)
        // torre di regia
        r.box(4, 3, 3, mat(nsColor(0.1, 0.1, 0.1)), z: D / 2 + 22)
    }

    static func alley(_ r: SCNNode, _ W: Double, _ D: Double, _ top: Double) {
        let plaster = mat(nsColor(0.45, 0.35, 0.28))
        let plaster2 = mat(nsColor(0.38, 0.32, 0.3))
        let window = mat(nsColor(0.1, 0.08, 0.05), emission: nsColor(0.55, 0.38, 0.15))
        // angolo: palazzo dietro e a sinistra, vicolo che si apre a destra
        r.box(W + 8, 12, 0.5, plaster, x: -2, z: -D / 2 - 0.4)
        r.box(0.5, 12, 20, plaster2, x: -(W / 2 + 2), z: 5)
        r.box(0.5, 12, 14, plaster, x: W / 2 + 5, z: 10)
        for i in 0..<4 {
            for lvl in 0..<3 {
                let lit = (i + lvl) % 3 != 0
                r.box(0.8, 1.2, 0.1, lit ? window : mat(nsColor(0.08, 0.08, 0.1)), x: -W / 2 - 1 + Double(i) * 2.2, y: 3.5 + Double(lvl) * 2.8, z: -D / 2 - 0.1)
                r.box(0.1, 1.2, 0.8, (i + lvl) % 2 == 0 ? window : mat(nsColor(0.08, 0.08, 0.1)), x: -(W / 2 + 1.7), y: 3.5 + Double(lvl) * 2.8, z: Double(i) * 3 + 2)
            }
        }
        // lampione
        let iron = mat(nsColor(0.05, 0.05, 0.05))
        r.cyl(0.06, 4, iron, x: W / 2 + 1.5, z: D / 2 + 1)
        r.sphere(0.22, lightMat(nsColor(1, 0.75, 0.4), additive: false), x: W / 2 + 1.5, y: 4.1, z: D / 2 + 1)
        let lamp = SCNNode()
        lamp.light = SCNLight()
        lamp.light?.type = .omni
        lamp.light?.color = nsColor(1, 0.7, 0.4)
        lamp.light?.intensity = 300
        lamp.light?.attenuationEndDistance = 12
        lamp.position = v3(W / 2 + 1.5, 4, D / 2 + 1)
        r.addChildNode(lamp)
        // tavolini all'aperto
        for i in 0..<3 {
            let x = -1.5 + Double(i) * 2
            r.cyl(0.4, 0.04, mat(nsColor(0.6, 0.6, 0.6), shiny: true), x: x, y: 0.72, z: D / 2 + 3)
            r.cyl(0.04, 0.72, iron, x: x, z: D / 2 + 3)
        }
    }

    static func beach(_ r: SCNNode, _ W: Double, _ D: Double, _ top: Double, kiosk: Bool) {
        // mare dietro il palco
        let sea = mat(nsColor(0.02, 0.08, 0.16), shiny: true)
        r.box(160, 0.05, 60, sea, y: -0.02, z: -D / 2 - 35)
        let wood = mat(nsColor(0.45, 0.3, 0.16))
        if kiosk {
            // chiosco in legno accanto al palco
            let x0 = W / 2 + 3.5
            r.box(4, 1.1, 2.5, wood, x: x0, z: 0)
            r.box(4.4, 0.06, 2.9, mat(nsColor(0.55, 0.4, 0.22), shiny: true), x: x0, y: 1.1, z: 0)
            for (dx, dz) in [(-2.0, -1.3), (2.0, -1.3), (-2.0, 1.3), (2.0, 1.3)] { r.cyl(0.07, 2.8, wood, x: x0 + dx, z: dz) }
            r.add(SCNBox(width: 5, height: 0.12, length: 3.6, chamferRadius: 0), mat(nsColor(0.6, 0.5, 0.3)), at: v3(x0, 2.9, 0), euler: v3(0.15, 0, 0))
            // tettoia sul palco in canne
            for (dx, dz) in [(-W / 2, -D / 2), (W / 2, -D / 2), (-W / 2, D / 2), (W / 2, D / 2)] { r.cyl(0.08, top + 0.3, wood, x: dx, z: dz) }
        } else {
            // falò e pali con festoni
            r.cyl(0.6, 0.15, mat(nsColor(0.15, 0.1, 0.08)), x: W / 2 + 4, z: D / 2 + 6)
            r.add(SCNCone(topRadius: 0, bottomRadius: 0.45, height: 0.9), lightMat(nsColor(1, 0.45, 0.1), additive: false), at: v3(W / 2 + 4, 0.6, D / 2 + 6))
            let fire = SCNNode()
            fire.light = SCNLight(); fire.light?.type = .omni; fire.light?.color = nsColor(1, 0.5, 0.15); fire.light?.intensity = 400
            fire.light?.attenuationEndDistance = 10
            fire.position = v3(W / 2 + 4, 1.2, D / 2 + 6)
            r.addChildNode(fire)
        }
        // palme
        for (x, z) in [(-(W / 2 + 4), -1.0), (W / 2 + 7, 4.0), (-(W / 2 + 7), 8.0)] { palm(r, x: x, z: z) }
        // ombrelloni
        for i in 0..<4 {
            let x = -W / 2 + Double(i) * (W / 3)
            r.cyl(0.04, 2.2, mat(nsColor(0.8, 0.8, 0.8)), x: x, z: D / 2 + 9)
            r.add(SCNCone(topRadius: 0.05, bottomRadius: 1.3, height: 0.5), mat(i % 2 == 0 ? nsColor(0.7, 0.2, 0.15) : nsColor(0.85, 0.8, 0.7)),
                  at: v3(x, 2.3, D / 2 + 9))
        }
    }

    static func palm(_ r: SCNNode, x: Double, z: Double) {
        let trunk = mat(nsColor(0.35, 0.25, 0.15))
        r.add(SCNCylinder(radius: 0.16, height: 6), trunk, at: v3(x, 3, z), euler: v3(0, 0, 0.08))
        let leaf = mat(nsColor(0.1, 0.3, 0.12))
        for i in 0..<7 {
            let a = Double(i) / 7 * 2 * .pi
            r.add(SCNBox(width: 0.5, height: 0.04, length: 2.4, chamferRadius: 0.1), leaf,
                  at: v3(x + 0.25 + sin(a) * 1.0, 6.0, z + cos(a) * 1.0), euler: v3(0.35, a, 0))
        }
    }

    static func piazza(_ r: SCNNode, _ W: Double, _ D: Double, _ deck: Double, _ top: Double) {
        let colors = [nsColor(0.55, 0.42, 0.3), nsColor(0.6, 0.5, 0.38), nsColor(0.5, 0.36, 0.28), nsColor(0.62, 0.55, 0.45)]
        let window = mat(nsColor(0.1, 0.08, 0.05), emission: nsColor(0.5, 0.35, 0.15))
        // facciata di chiesa dietro il palco
        let stone = mat(nsColor(0.62, 0.58, 0.5))
        r.box(W + 6, 16, 1, stone, z: -D / 2 - 3)
        r.add(SCNPyramid(width: CGFloat(W + 6), height: 3, length: 1), stone, at: v3(0, 16, -D / 2 - 3))
        for i in 0..<4 { r.cyl(0.4, 9, stone, x: -W / 2 - 1 + Double(i) * (W + 2) / 3, z: -D / 2 - 2.3) }
        // palazzi ai lati
        for side in [-1.0, 1.0] {
            for i in 0..<4 {
                let h = 10 + Double((i * 7) % 5)
                let z = Double(i) * 7 - 2
                r.box(6, h, 6.5, mat(colors[(i + (side > 0 ? 1 : 0)) % colors.count]), x: side * (W / 2 + 9), z: z)
                for lvl in 0..<3 where (i + lvl) % 2 == 0 {
                    r.box(0.1, 1.3, 0.9, window, x: side * (W / 2 + 5.95), y: 2.5 + Double(lvl) * 3, z: z)
                }
            }
        }
        // fontana
        r.cyl(2, 0.6, stone, z: D / 2 + 18)
        r.cyl(1.8, 0.05, mat(nsColor(0.1, 0.25, 0.35), shiny: true), y: 0.6, z: D / 2 + 18)
        barrier(r, W, z: D / 2 + 2)
    }

    static func rooftop(_ r: SCNNode, _ W: Double, _ D: Double, _ top: Double) {
        let glass = mat(nsColor(0.05, 0.08, 0.1), shiny: true)
        // parapetto in vetro
        r.box(W + 14, 1.1, 0.05, glass, z: -D / 2 - 2)
        r.box(0.05, 1.1, 20, glass, x: -(W / 2 + 7), z: 6)
        r.box(0.05, 1.1, 20, glass, x: W / 2 + 7, z: 6)
        // skyline lontano con finestre illuminate
        let tower = mat(nsColor(0.06, 0.06, 0.09))
        let win = lightMat(nsColor(0.9, 0.75, 0.45), additive: false)
        for i in 0..<14 {
            let x = -45 + Double(i) * 7 + Double((i * 13) % 5)
            let h = 15 + Double((i * 17) % 30)
            let z = -60 - Double((i * 11) % 25)
            r.box(5, h, 5, tower, x: x, y: -20, z: z)
            for k in 0..<6 where (i + k) % 3 != 0 {
                r.box(0.6, 0.5, 0.05, win, x: x - 1.5 + Double(k % 3) * 1.4, y: -20 + h - 2 - Double(k / 3) * 3, z: z + 2.53)
            }
        }
        // divanetti
        for i in 0..<3 {
            r.box(2, 0.45, 0.8, mat(nsColor(0.8, 0.78, 0.72)), x: -3 + Double(i) * 3, z: D / 2 + 5)
        }
        stringLights(r, from: v3(-(W / 2 + 6), 3.5, D / 2 + 1), to: v3(W / 2 + 6, 3.5, D / 2 + 9), bulbs: 18)
    }

    static func garden(_ r: SCNNode, _ W: Double, _ D: Double, _ top: Double) {
        let trunk = mat(nsColor(0.3, 0.2, 0.12))
        let leaves = mat(nsColor(0.08, 0.22, 0.1))
        for (x, z, s) in [(-(W / 2 + 4), -2.0, 1.0), (W / 2 + 4, -1.0, 1.2), (-(W / 2 + 7), 8.0, 1.4), (W / 2 + 8, 10.0, 1.1), (0.0, -D / 2 - 6, 1.6)] {
            r.cyl(0.2 * s, 2.5 * s, trunk, x: x, z: z)
            r.sphere(1.8 * s, leaves, x: x, y: 3.6 * s, z: z)
        }
        // pergola con luci a festone sopra gli invitati
        let wood = mat(nsColor(0.85, 0.82, 0.75))
        for (dx, dz) in [(-W / 2 - 1, D / 2 + 1), (W / 2 + 1, D / 2 + 1), (-W / 2 - 1, D / 2 + 12), (W / 2 + 1, D / 2 + 12)] {
            r.cyl(0.08, 3.5, wood, x: dx, z: dz)
        }
        for i in 0..<4 {
            let z = D / 2 + 1 + Double(i) * 3.6
            stringLights(r, from: v3(-W / 2 - 1, 3.4, z), to: v3(W / 2 + 1, 3.4, z), bulbs: 12)
        }
        // tavoli rotondi con tovaglie bianche
        for i in 0..<6 {
            let x = -W / 2 + 1 + Double(i % 3) * (W - 2) / 2
            let z = D / 2 + 4 + Double(i / 3) * 4
            r.cyl(0.8, 0.75, mat(nsColor(0.92, 0.92, 0.9)), x: x, z: z)
        }
    }

    static func church(_ r: SCNNode, _ W: Double, _ D: Double, _ deck: Double, _ top: Double) {
        let stone = mat(nsColor(0.55, 0.52, 0.47))
        let h = top + 6
        r.box(W + 6, h, 0.5, stone, z: -D / 2 - 1.5)
        // abside: finestra colorata
        r.box(2, 4, 0.1, lightMat(nsColor(0.25, 0.15, 0.45), additive: false), y: h - 6, z: -D / 2 - 1.2)
        for side in [-1.0, 1.0] {
            r.box(0.5, h, 30, stone, x: side * (W / 2 + 5), z: 12)
            for i in 0..<6 { r.cyl(0.45, h - 1, stone, x: side * (W / 2 + 2), z: Double(i) * 4.5 - D / 2) }
        }
        r.box(W + 10, 0.5, 30, stone, y: h, z: 12)
        let pew = mat(nsColor(0.3, 0.18, 0.1))
        for row in 0..<9 {
            for side in [-1.0, 1.0] {
                r.box(W / 2 - 0.8, 0.9, 0.5, pew, x: side * (W / 4 + 0.4), z: D / 2 + 3 + Double(row) * 1.3)
            }
        }
    }

    // MARK: Elementi comuni

    static func barrier(_ r: SCNNode, _ W: Double, z: Double) {
        let m = mat(nsColor(0.5, 0.5, 0.52), shiny: true)
        r.box(W + 2, 0.06, 0.06, m, y: 1.1, z: z)
        r.box(W + 2, 0.06, 0.06, m, y: 0.3, z: z)
        for x in stride(from: -(W / 2 + 1), through: W / 2 + 1, by: 1) { r.cyl(0.02, 1.1, m, x: x, z: z) }
    }

    static func stringLights(_ r: SCNNode, from a: SCNVector3, to b: SCNVector3, bulbs: Int) {
        let bulb = lightMat(nsColor(1, 0.8, 0.45), additive: false)
        for i in 0...bulbs {
            let t = Double(i) / Double(bulbs)
            let sag = 0.4 * sin(t * .pi)
            let p = v3(Double(a.x) + (Double(b.x) - Double(a.x)) * t, Double(a.y) + (Double(b.y) - Double(a.y)) * t - sag,
                       Double(a.z) + (Double(b.z) - Double(a.z)) * t)
            r.add(SCNSphere(radius: 0.05), bulb, at: p)
        }
    }
}

// MARK: - Oggetti sul palco

enum PropBuilder {
    static let skin = mat(nsColor(0.75, 0.57, 0.45))
    static let black = mat(nsColor(0.04, 0.04, 0.04))
    static let chrome = mat(nsColor(0.7, 0.7, 0.72), shiny: true)
    static let brass = mat(nsColor(0.75, 0.6, 0.25), shiny: true)
    static let wood = mat(nsColor(0.5, 0.28, 0.12), shiny: true)

    static func build(_ prop: StageProp) -> SCNNode {
        let n = SCNNode()
        let main = mat(nsColor(prop.color), shiny: prop.kind.category == .instruments)
        switch prop.kind {
        case .singer, .backingVocalist:
            figure(n, main)
            n.cyl(0.02, 0.15, black, x: 0.12, y: 1.35, z: 0.18)
        case .guitarist: figure(n, main); guitar(n, body: mat(nsColor(0.6, 0.12, 0.1), shiny: true), neck: 0.55)
        case .bassist: figure(n, main); guitar(n, body: mat(nsColor(0.12, 0.12, 0.14), shiny: true), neck: 0.75)
        case .violinist:
            figure(n, main)
            n.add(SCNBox(width: 0.2, height: 0.05, length: 0.35, chamferRadius: 0.03), wood, at: v3(-0.12, 1.42, 0.12), euler: v3(0, 0.5, 0.4))
        case .saxophonist:
            figure(n, main)
            n.add(SCNCylinder(radius: 0.04, height: 0.6), brass, at: v3(0.05, 1.0, 0.2), euler: v3(0.2, 0, 0))
            n.add(SCNCone(topRadius: 0.04, bottomRadius: 0.09, height: 0.15), brass, at: v3(0.05, 0.72, 0.28))
        case .trumpeter:
            figure(n, main)
            n.add(SCNCylinder(radius: 0.025, height: 0.45), brass, at: v3(0, 1.45, 0.35), euler: v3(1.4, 0, 0))
            n.add(SCNCone(topRadius: 0.025, bottomRadius: 0.08, height: 0.12), brass, at: v3(0, 1.47, 0.6), euler: v3(1.4, 0, 0))
        case .drummer, .pianist:
            seatedFigure(n, main)
        case .cellist:
            seatedFigure(n, main)
            n.add(SCNBox(width: 0.45, height: 0.75, length: 0.22, chamferRadius: 0.1), wood, at: v3(0, 0.55, 0.32))
            n.cyl(0.015, 0.6, wood, x: 0, y: 0.9, z: 0.32)
        case .keyboardist, .percussionist, .dj, .musician: figure(n, main)
        case .drumKit: drums(n, main)
        case .keyboard:
            n.add(SCNBox(width: 0.05, height: 1.0, length: 0.05, chamferRadius: 0), black, at: v3(-0.4, 0.42, 0), euler: v3(0.55, 0, 0))
            n.add(SCNBox(width: 0.05, height: 1.0, length: 0.05, chamferRadius: 0), black, at: v3(-0.4, 0.42, 0), euler: v3(-0.55, 0, 0))
            n.add(SCNBox(width: 0.05, height: 1.0, length: 0.05, chamferRadius: 0), black, at: v3(0.4, 0.42, 0), euler: v3(0.55, 0, 0))
            n.add(SCNBox(width: 0.05, height: 1.0, length: 0.05, chamferRadius: 0), black, at: v3(0.4, 0.42, 0), euler: v3(-0.55, 0, 0))
            n.box(1.3, 0.1, 0.38, main, y: 0.85)
            n.box(1.2, 0.02, 0.15, mat(nsColor(0.92, 0.92, 0.9)), y: 0.95, z: 0.08)
        case .grandPiano:
            for (x, z) in [(-0.6, -0.8), (0.6, -0.8), (0, 0.9)] { n.cyl(0.05, 0.62, main, x: x, z: z) }
            n.box(1.5, 0.32, 2.0, main, y: 0.62)
            n.add(SCNBox(width: 1.45, height: 0.03, length: 1.9, chamferRadius: 0), main, at: v3(-0.35, 1.25, -0.05), euler: v3(0, 0, 0.65))
            n.box(1.3, 0.03, 0.2, mat(nsColor(0.92, 0.92, 0.9)), y: 0.9, z: 1.05)
        case .uprightPiano:
            n.box(1.5, 1.25, 0.6, main)
            n.box(1.35, 0.03, 0.2, mat(nsColor(0.92, 0.92, 0.9)), y: 0.72, z: 0.38)
        case .guitarAmp, .bassAmp:
            let h = prop.kind == .bassAmp ? 1.2 : 0.55
            n.box(prop.kind.footprint.width, h, prop.kind.footprint.depth, main)
            n.box(prop.kind.footprint.width - 0.08, h - 0.16, 0.01, mat(nsColor(0.2, 0.2, 0.2)), y: 0.06, z: prop.kind.footprint.depth / 2)
            if prop.kind == .guitarAmp { n.box(0.7, 0.25, 0.3, black, y: h) }
        case .congas:
            for (i, x) in [-0.3, 0.0, 0.3].enumerated() {
                n.cyl(0.14 - Double(i) * 0.015, 0.75 + Double(i % 2) * 0.05, wood, x: x)
            }
        case .micStand:
            n.cyl(0.18, 0.02, black)
            n.cyl(0.012, 1.45, black)
            n.sphere(0.035, black, y: 1.48, z: 0.03)
        case .guitarStand:
            n.box(0.6, 0.05, 0.3, black)
            for x in [-0.15, 0.15] {
                n.add(SCNBox(width: 0.3, height: 0.42, length: 0.07, chamferRadius: 0.05), mat(nsColor(0.6, 0.35, 0.12), shiny: true), at: v3(x, 0.3, 0), euler: v3(-0.2, 0, 0))
                n.add(SCNBox(width: 0.05, height: 0.5, length: 0.03, chamferRadius: 0), black, at: v3(x, 0.75, -0.05), euler: v3(-0.2, 0, 0))
            }
        case .harp:
            n.add(SCNBox(width: 0.1, height: 1.7, length: 0.12, chamferRadius: 0.03), brass, at: v3(0, 0.85, -0.3))
            n.add(SCNBox(width: 0.12, height: 1.6, length: 0.25, chamferRadius: 0.05), wood, at: v3(0, 0.8, 0.15), euler: v3(0.35, 0, 0))
            n.add(SCNBox(width: 0.1, height: 0.1, length: 0.7, chamferRadius: 0.03), brass, at: v3(0, 1.65, -0.05))
        case .doubleBass:
            n.add(SCNBox(width: 0.6, height: 1.1, length: 0.25, chamferRadius: 0.15), wood, at: v3(0, 0.6, 0))
            n.cyl(0.025, 0.8, black, y: 1.15)
        case .monitorWedge:
            n.add(SCNBox(width: 0.6, height: 0.35, length: 0.45, chamferRadius: 0.02), main, at: v3(0, 0.2, 0), euler: v3(-0.45, 0, 0))
        case .paSpeaker:
            n.cyl(0.02, 1.2, chrome)
            n.box(0.5, 0.8, 0.4, main, y: 1.2)
            n.box(0.44, 0.7, 0.01, mat(nsColor(0.15, 0.15, 0.15)), y: 1.25, z: 0.2)
        case .subwoofer:
            n.box(0.8, 0.6, 0.8, main)
        case .lineArray:
            for i in 0..<6 { n.box(1.2, 0.33, 0.7, main, y: Double(i) * 0.36) }
        case .djBooth:
            n.box(2.0, 1.0, 0.8, main)
            n.box(2.0, 0.01, 0.8, mat(nsColor(0.1, 0.1, 0.1), emission: nsColor(0.05, 0.05, 0.12)), y: 1.0)
            for x in [-0.6, 0, 0.6] { n.cyl(0.15, 0.04, chrome, x: x, y: 1.0) }
        case .mixingDesk:
            n.box(1.2, 0.85, 0.8, black)
            n.add(SCNBox(width: 1.2, height: 0.05, length: 0.8, chamferRadius: 0), mat(nsColor(0.2, 0.2, 0.22), emission: nsColor(0.05, 0.1, 0.05)), at: v3(0, 0.9, 0), euler: v3(0.25, 0, 0))
        case .riser:
            n.box(2.0, 0.4, 2.0, main)
            n.box(2.0, 0.02, 2.0, mat(nsColor(0.15, 0.15, 0.15)), y: 0.4)
        case .ledWall:
            n.box(4, 0.3, 0.3, black)
            n.box(4, 2.5, 0.15, mat(nsColor(0.02, 0.02, 0.03), emission: nsColor(0.12, 0.05, 0.25)), y: 0.3)
        case .backdrop:
            n.box(8, 5, 0.05, mat(nsColor(0.08, 0.08, 0.1)))
        case .hazer:
            n.box(0.5, 0.3, 0.3, main)
            n.add(SCNSphere(radius: 0.6), lightMat(nsColor(0.06, 0.06, 0.07), additive: true), at: v3(0, 0.6, 0.5))
        case .fan:
            n.box(0.5, 0.5, 0.15, main)
            n.cyl(0.2, 0.02, chrome, y: 0.25, z: 0.08)
        case .plant:
            n.cyl(0.25, 0.4, mat(nsColor(0.5, 0.3, 0.2)))
            n.sphere(0.45, main, y: 0.85)
        case .barCounter:
            n.box(3.0, 1.1, 0.8, main)
            n.box(3.1, 0.05, 0.9, mat(nsColor(0.6, 0.45, 0.25), shiny: true), y: 1.1)
        }
        return n
    }

    /// Persona in piedi, rivolta verso +z (il pubblico).
    static func figure(_ n: SCNNode, _ clothes: SCNMaterial) {
        let pants = mat(nsColor(0.08, 0.08, 0.1))
        n.cyl(0.07, 0.85, pants, x: -0.1)
        n.cyl(0.07, 0.85, pants, x: 0.1)
        n.add(SCNBox(width: 0.42, height: 0.6, length: 0.22, chamferRadius: 0.08), clothes, at: v3(0, 1.15, 0))
        n.add(SCNCylinder(radius: 0.05, height: 0.6), clothes, at: v3(-0.26, 1.15, 0.05), euler: v3(0.3, 0, 0.1))
        n.add(SCNCylinder(radius: 0.05, height: 0.6), clothes, at: v3(0.26, 1.15, 0.05), euler: v3(0.3, 0, -0.1))
        n.sphere(0.11, skin, y: 1.6)
    }

    static func seatedFigure(_ n: SCNNode, _ clothes: SCNMaterial) {
        n.cyl(0.18, 0.5, black)                          // sgabello
        let pants = mat(nsColor(0.08, 0.08, 0.1))
        n.add(SCNBox(width: 0.38, height: 0.14, length: 0.45, chamferRadius: 0.05), pants, at: v3(0, 0.57, 0.18))
        n.cyl(0.06, 0.5, pants, x: -0.1, z: 0.38)
        n.cyl(0.06, 0.5, pants, x: 0.1, z: 0.38)
        n.add(SCNBox(width: 0.42, height: 0.55, length: 0.22, chamferRadius: 0.08), clothes, at: v3(0, 0.92, 0))
        n.add(SCNCylinder(radius: 0.05, height: 0.5), clothes, at: v3(-0.25, 0.95, 0.15), euler: v3(1.0, 0, 0))
        n.add(SCNCylinder(radius: 0.05, height: 0.5), clothes, at: v3(0.25, 0.95, 0.15), euler: v3(1.0, 0, 0))
        n.sphere(0.11, skin, y: 1.35)
    }

    static func guitar(_ n: SCNNode, body: SCNMaterial, neck: Double) {
        n.add(SCNBox(width: 0.34, height: 0.42, length: 0.07, chamferRadius: 0.08), body, at: v3(0.02, 1.0, 0.17), euler: v3(0, 0, 0.9))
        n.add(SCNBox(width: 0.05, height: CGFloat(neck), length: 0.03, chamferRadius: 0), wood, at: v3(-0.25 - neck * 0.25, 1.2 + neck * 0.15, 0.17), euler: v3(0, 0, 0.9))
    }

    static func drums(_ n: SCNNode, _ shell: SCNMaterial) {
        let head = mat(nsColor(0.9, 0.9, 0.88))
        // cassa (asse verso il pubblico)
        n.add(SCNCylinder(radius: 0.28, height: 0.45), shell, at: v3(0, 0.28, 0.2), euler: v3(.pi / 2, 0, 0))
        n.add(SCNCylinder(radius: 0.27, height: 0.01), head, at: v3(0, 0.28, 0.43), euler: v3(.pi / 2, 0, 0))
        // rullante, tom, timpano
        n.cyl(0.18, 0.15, shell, x: -0.35, y: 0.55, z: 0.0)
        n.cyl(0.17, 0.01, head, x: -0.35, y: 0.7, z: 0.0)
        n.cyl(0.13, 0.2, shell, x: -0.12, y: 0.68, z: 0.2)
        n.cyl(0.14, 0.2, shell, x: 0.15, y: 0.68, z: 0.2)
        n.cyl(0.2, 0.4, shell, x: 0.45, y: 0.15, z: -0.05)
        for (x, y, z, r) in [(-0.65, 0.9, 0.05, 0.17), (-0.55, 1.35, 0.25, 0.23), (0.55, 1.4, 0.25, 0.25), (0.75, 1.2, -0.1, 0.28)] {
            n.cyl(0.012, y, chrome, x: x, z: z)
            n.cyl(r, 0.01, brass, x: x, y: y, z: z)
        }
    }
}
#endif
