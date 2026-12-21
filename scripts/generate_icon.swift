import AppKit
import CoreGraphics
import Foundation

// Generates the ReviewOPS native macOS AppIcon.icns from the user-selected
// assets/reviewops_icon_source.png artwork (robotic agent head, cyan checkmark visor,
// code brackets, and orbiting Git-branch specialist nodes).
let args = CommandLine.arguments
let outPath = args.count > 1 ? args[1] : "build/AppIcon.icns"
let srcPath = args.count > 2 ? args[2] : "assets/reviewops_icon_source.png"

let icnsChunks: [(String, Int)] = [
    ("icp4", 16),
    ("icp5", 32),
    ("ic11", 32),
    ("ic12", 64),
    ("ic07", 128),
    ("ic13", 256),
    ("ic08", 256),
    ("ic14", 512),
    ("ic09", 512),
    ("ic10", 1024),
]

guard let nsImage = NSImage(contentsOfFile: srcPath),
      let sourceCG = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("error: could not load icon source image at \(srcPath)\n", stderr)
    exit(1)
}

func renderIcon(px: Int) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Unable to create CGContext")
    }

    ctx.interpolationQuality = .high

    let s = CGFloat(px)
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = s * 0.22
    let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Clip to standard macOS squircle
    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()

    // Base deep obsidian matching the logo artwork (#080C15)
    ctx.setFillColor(CGColor(red: 0.031, green: 0.047, blue: 0.082, alpha: 1.0))
    ctx.fill(rect)

    // Aspect-fill draw with slight 1.03x zoom so edges never show any seam
    let srcW = CGFloat(sourceCG.width)
    let srcH = CGFloat(sourceCG.height)
    let scale = max(rect.width / srcW, rect.height / srcH) * 1.03
    let drawW = srcW * scale
    let drawH = srcH * scale
    let drawRect = CGRect(
        x: rect.midX - drawW * 0.5,
        y: rect.midY - drawH * 0.5,
        width: drawW,
        height: drawH
    )
    ctx.draw(sourceCG, in: drawRect)

    // Subtle top-lit glass rim stroke for refined macOS Dock depth
    let rimRect = rect.insetBy(dx: max(0.5, s * 0.005), dy: max(0.5, s * 0.005))
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: radius * 0.98, cornerHeight: radius * 0.98, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(CGColor(red: 0.75, green: 0.90, blue: 1.0, alpha: 0.16))
    ctx.setLineWidth(max(1.0, s * 0.010))
    ctx.strokePath()

    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else { fatalError("makeImage failed") }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])!
}

var body = Data()
for (typeCode, px) in icnsChunks {
    let pngData = renderIcon(px: px)
    var chunkLen = UInt32(8 + pngData.count).bigEndian
    body.append(Data(typeCode.utf8))
    withUnsafeBytes(of: &chunkLen) { body.append(contentsOf: $0) }
    body.append(pngData)
}

var icns = Data("icns".utf8)
var totalLen = UInt32(8 + body.count).bigEndian
withUnsafeBytes(of: &totalLen) { icns.append(contentsOf: $0) }
icns.append(body)

let outURL = URL(fileURLWithPath: outPath)
try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try icns.write(to: outURL)
print("Generated ReviewOPS ICNS from \(srcPath): \(outPath) (\(icns.count) bytes)")
