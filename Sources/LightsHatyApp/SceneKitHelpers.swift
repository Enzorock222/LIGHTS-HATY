#if os(macOS)
import SceneKit
import AppKit
import LightsCore

// Piccole utilità per costruire scene SceneKit con forme semplici.

func v3(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
    SCNVector3(CGFloat(x), CGFloat(y), CGFloat(z))
}

func nsColor(_ c: RGB, _ k: Double = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(min(1, c.r * k)), green: CGFloat(min(1, c.g * k)), blue: CGFloat(min(1, c.b * k)), alpha: 1)
}

func nsColor(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
    NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
}

func mat(_ color: NSColor, emission: NSColor? = nil, shiny: Bool = false) -> SCNMaterial {
    let m = SCNMaterial()
    m.diffuse.contents = color
    if let emission { m.emission.contents = emission }
    if shiny {
        m.specular.contents = NSColor(white: 0.8, alpha: 1)
        m.shininess = 0.6
    } else {
        m.specular.contents = NSColor(white: 0.1, alpha: 1)
    }
    return m
}

/// Materiale "luce": non illuminato, emissivo, che si somma alla scena (per fasci e lenti).
func lightMat(_ color: NSColor, additive: Bool) -> SCNMaterial {
    let m = SCNMaterial()
    m.lightingModel = .constant
    m.diffuse.contents = color
    m.emission.contents = color
    m.isDoubleSided = true
    if additive {
        m.blendMode = .add
        m.writesToDepthBuffer = false
    }
    return m
}

extension SCNNode {
    @discardableResult
    func add(_ geo: SCNGeometry, _ m: SCNMaterial, at p: SCNVector3 = SCNVector3Zero, euler: SCNVector3? = nil) -> SCNNode {
        geo.materials = [m]
        let n = SCNNode(geometry: geo)
        n.position = p
        if let euler { n.eulerAngles = euler }
        addChildNode(n)
        return n
    }

    /// Parallelepipedo appoggiato: `y` è la base.
    @discardableResult
    func box(_ w: Double, _ h: Double, _ d: Double, _ m: SCNMaterial, x: Double = 0, y: Double = 0, z: Double = 0, chamfer: Double = 0) -> SCNNode {
        add(SCNBox(width: CGFloat(w), height: CGFloat(h), length: CGFloat(d), chamferRadius: CGFloat(chamfer)), m, at: v3(x, y + h / 2, z))
    }

    /// Cilindro verticale appoggiato: `y` è la base.
    @discardableResult
    func cyl(_ r: Double, _ h: Double, _ m: SCNMaterial, x: Double = 0, y: Double = 0, z: Double = 0) -> SCNNode {
        add(SCNCylinder(radius: CGFloat(r), height: CGFloat(h)), m, at: v3(x, y + h / 2, z))
    }

    @discardableResult
    func sphere(_ r: Double, _ m: SCNMaterial, x: Double = 0, y: Double = 0, z: Double = 0) -> SCNNode {
        add(SCNSphere(radius: CGFloat(r)), m, at: v3(x, y, z))
    }
}

/// Un tratto di americana (truss) tra due punti, disegnato come trave reticolare stilizzata.
func trussSegment(from a: SCNVector3, to b: SCNVector3, material m: SCNMaterial) -> SCNNode {
    let node = SCNNode()
    let dx = Double(b.x - a.x), dy = Double(b.y - a.y), dz = Double(b.z - a.z)
    let len = (dx * dx + dy * dy + dz * dz).squareRoot()
    let mid = v3(Double(a.x) + dx / 2, Double(a.y) + dy / 2, Double(a.z) + dz / 2)
    node.position = mid
    // allinea l'asse Y del nodo al segmento
    let yAxis = SCNVector3(0, 1, 0)
    let dir = SCNVector3(CGFloat(dx / len), CGFloat(dy / len), CGFloat(dz / len))
    let cross = SCNVector3(yAxis.y * dir.z - yAxis.z * dir.y, yAxis.z * dir.x - yAxis.x * dir.z, yAxis.x * dir.y - yAxis.y * dir.x)
    let crossLen = (Double(cross.x * cross.x + cross.y * cross.y + cross.z * cross.z)).squareRoot()
    let dot = Double(dir.y)
    if crossLen > 1e-6 {
        node.rotation = SCNVector4(cross.x / CGFloat(crossLen), cross.y / CGFloat(crossLen), cross.z / CGFloat(crossLen), CGFloat(atan2(crossLen, dot)))
    } else if dot < 0 {
        node.rotation = SCNVector4(1, 0, 0, CGFloat.pi)
    }
    let s = 0.15
    for (ox, oz) in [(-s, -s), (s, -s), (-s, s), (s, s)] {
        node.add(SCNCylinder(radius: 0.02, height: CGFloat(len)), m, at: v3(ox, 0, oz))
    }
    // diagonali
    let steps = max(1, Int(len / 0.5))
    for i in 0..<steps {
        let y = -len / 2 + (Double(i) + 0.5) * len / Double(steps)
        let r = SCNCylinder(radius: 0.008, height: 0.42)
        node.add(r, m, at: v3(0, y, -s), euler: v3(0, 0, i % 2 == 0 ? 0.785 : -0.785))
        node.add(r.copy() as! SCNGeometry, m, at: v3(0, y, s), euler: v3(0, 0, i % 2 == 0 ? -0.785 : 0.785))
    }
    return node
}
#endif
