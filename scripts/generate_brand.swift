import AppKit
import CoreGraphics

// Original ACRev artwork: independent reviewer paths converge on a single evidence mark.
let out = URL(fileURLWithPath: "assets", isDirectory: true)
let navy = NSColor(srgbRed: 0.035, green: 0.055, blue: 0.10, alpha: 1)
let slate = NSColor(srgbRed: 0.075, green: 0.115, blue: 0.18, alpha: 1)
let blue = NSColor(srgbRed: 0.21, green: 0.58, blue: 0.98, alpha: 1)
let aqua = NSColor(srgbRed: 0.25, green: 0.92, blue: 0.88, alpha: 1)

func stroke(_ points: [NSPoint], color: NSColor, width: CGFloat) {
    let path = NSBezierPath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.line(to: point) }
    path.lineWidth = width
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    color.setStroke()
    path.stroke()
}

func drawMark(in rect: NSRect) {
    let scale = rect.width / 512
    NSGraphicsContext.saveGraphicsState()
    let transform = NSAffineTransform()
    transform.translateX(by: rect.minX, yBy: rect.minY)
    transform.scale(by: scale)
    transform.concat()

    let frame = NSRect(x: 0, y: 0, width: 512, height: 512)
    let shape = NSBezierPath(roundedRect: frame, xRadius: 118, yRadius: 118)
    NSGradient(starting: slate, ending: navy)?.draw(in: shape, angle: 120)
    shape.addClip()
    let glow = NSGradient(starting: blue.withAlphaComponent(0.17), ending: navy.withAlphaComponent(0))
    glow?.draw(fromCenter: NSPoint(x: 260, y: 245), radius: 16, toCenter: NSPoint(x: 260, y: 245), radius: 230, options: [])
    let inset = NSBezierPath(roundedRect: frame.insetBy(dx: 6, dy: 6), xRadius: 112, yRadius: 112)
    NSColor.white.withAlphaComponent(0.10).setStroke()
    inset.lineWidth = 3
    inset.stroke()

    let join = NSPoint(x: 222, y: 261)
    let nodes = [NSPoint(x: 118, y: 143), NSPoint(x: 118, y: 261), NSPoint(x: 118, y: 379)]
    stroke([nodes[0], NSPoint(x: 171, y: 143), NSPoint(x: 171, y: 213), join], color: blue, width: 18)
    stroke([nodes[1], join], color: blue, width: 18)
    stroke([nodes[2], NSPoint(x: 171, y: 379), NSPoint(x: 171, y: 309), join], color: blue, width: 18)
    for node in nodes {
        let circle = NSBezierPath(ovalIn: NSRect(x: node.x - 16, y: node.y - 16, width: 32, height: 32))
        navy.setFill(); circle.fill()
        blue.setStroke(); circle.lineWidth = 9; circle.stroke()
    }
    stroke([join, NSPoint(x: 291, y: 330), NSPoint(x: 408, y: 182)], color: aqua.withAlphaComponent(0.12), width: 56)
    stroke([join, NSPoint(x: 291, y: 330), NSPoint(x: 408, y: 182)], color: aqua, width: 31)
    NSGraphicsContext.restoreGraphicsState()
}

func save(_ image: NSImage, to name: String, type: NSBitmapImageRep.FileType) throws {
    guard let bitmap = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)),
          let data = bitmap.representation(using: type, properties: type == .jpeg ? [.compressionFactor: 0.94] : [:]) else {
        fatalError("Could not encode ACRev logo")
    }
    try data.write(to: out.appendingPathComponent(name))
}

let icon = NSImage(size: NSSize(width: 512, height: 512), flipped: true) { rect in
    drawMark(in: rect)
    return true
}
try save(icon, to: "acrev_icon_source.png", type: .png)

let banner = NSImage(size: NSSize(width: 1440, height: 480), flipped: true) { rect in
    NSGradient(starting: slate, ending: navy)?.draw(in: rect, angle: 20)
    drawMark(in: NSRect(x: 95, y: 75, width: 330, height: 330))
    let wordmark = NSMutableAttributedString(string: "AC", attributes: [
        .font: NSFont.systemFont(ofSize: 145, weight: .bold),
        .foregroundColor: NSColor.white,
        .kern: -7
    ])
    wordmark.append(NSAttributedString(string: "Rev", attributes: [
        .font: NSFont.systemFont(ofSize: 145, weight: .bold),
        .foregroundColor: aqua,
        .kern: -7
    ]))
    wordmark.draw(at: NSPoint(x: 474, y: 105))
    let secondary = NSColor(srgbRed: 0.73, green: 0.83, blue: 0.91, alpha: 1)
    let tagline = NSMutableAttributedString(string: "")
    for (part, highlighted) in [("A", true), ("gentic ", false), ("C", true), ("ode ", false), ("Rev", true), ("iew", false)] {
        tagline.append(NSAttributedString(string: part, attributes: [
            .font: NSFont.systemFont(ofSize: 50, weight: highlighted ? .bold : .medium),
            .foregroundColor: highlighted ? aqua : secondary
        ]))
    }
    tagline.draw(at: NSPoint(x: 482, y: 286))
    return true
}
try save(banner, to: "acrev_wordmark.jpg", type: .jpeg)
print("Wrote ACRev icon and wordmark")
