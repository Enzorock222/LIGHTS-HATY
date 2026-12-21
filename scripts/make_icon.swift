// Genera un'icona PNG 1024×1024 per l'app (eseguito da build_dmg.sh su macOS).
import AppKit

let size = 1024.0
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let rect = CGRect(x: 0, y: 0, width: size, height: size)
let bg = NSBezierPath(roundedRect: rect.insetBy(dx: 80, dy: 80), xRadius: 180, yRadius: 180)
NSColor(calibratedRed: 0.07, green: 0.06, blue: 0.12, alpha: 1).setFill()
bg.fill()
bg.addClip()
// fasci di luce colorati
let colors: [NSColor] = [.systemPink, .systemTeal, .systemPurple, .systemOrange]
for (i, c) in colors.enumerated() {
    let x = 230.0 + Double(i) * 190
    let beam = NSBezierPath()
    beam.move(to: NSPoint(x: x - 18, y: 800))
    beam.line(to: NSPoint(x: x + 18, y: 800))
    beam.line(to: NSPoint(x: x + 120 - Double(i) * 50, y: 120))
    beam.line(to: NSPoint(x: x - 120 - Double(i) * 50, y: 120))
    beam.close()
    let g = NSGradient(starting: c.withAlphaComponent(0.95), ending: c.withAlphaComponent(0.05))!
    g.draw(in: beam, angle: -90)
    NSColor.white.setFill()
    NSBezierPath(ovalIn: NSRect(x: x - 34, y: 770, width: 68, height: 68)).fill()
}
_ = ctx
img.unlockFocus()
let tiff = img.tiffRepresentation!
let rep = NSBitmapImageRep(data: tiff)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
