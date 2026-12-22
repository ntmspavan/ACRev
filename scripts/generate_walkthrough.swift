import AppKit
import AVFoundation
import CoreText
import CoreVideo
import ImageIO
import UniformTypeIdentifiers

// Produces docs/media/acrev-walkthrough.mp4 (H.264) and docs/media/acrev-demo.gif
// directly from live SwiftUI screenshots captured from the running ACRev.app.
let width = 1280, height = 800, fps: Int32 = 24
let mp4Output = URL(fileURLWithPath: "docs/media/acrev-walkthrough.mp4")
let gifOutput = URL(fileURLWithPath: "docs/media/acrev-demo.gif")
try? FileManager.default.removeItem(at: mp4Output)
try? FileManager.default.removeItem(at: gifOutput)

func loadCGImage(_ path: String) -> CGImage {
    guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("Missing artwork: \(path)")
    }
    return cg
}

func drawText(_ str: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, x: CGFloat, y: CGFloat, in ctx: CGContext) {
    let attributed = NSAttributedString(string: str, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
}

func renderSlide(art: CGImage, title: String, subtitle: String, width: Int, height: Int) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        fatalError("Unable to create slide context")
    }
    ctx.setFillColor(CGColor(red: 0.045, green: 0.055, blue: 0.08, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let available = CGRect(x: 16, y: 84, width: CGFloat(width - 32), height: CGFloat(height - 96))
    let scale = min(available.width / CGFloat(art.width), available.height / CGFloat(art.height))
    let r = CGRect(
        x: available.midX - CGFloat(art.width) * scale / 2,
        y: available.midY - CGFloat(art.height) * scale / 2,
        width: CGFloat(art.width) * scale,
        height: CGFloat(art.height) * scale
    )
    ctx.interpolationQuality = .high
    ctx.draw(art, in: r)

    drawText(title, size: 22, weight: .bold, color: .white, x: 28, y: 46, in: ctx)
    drawText(subtitle, size: 15, weight: .medium, color: NSColor(srgbRed: 0.35, green: 0.87, blue: 0.92, alpha: 1), x: 28, y: 20, in: ctx)
    drawText("ACRev v1.1 · LIVE MACOS APP", size: 12, weight: .semibold, color: .lightGray, x: CGFloat(width - 215), y: 20, in: ctx)
    return ctx.makeImage()!
}

let scenes: [(CGImage, Int, String, String)] = [
    (loadCGImage("docs/media/screen-merge-radar.png"), 5, "ACRev Command Center", "Queue GitHub PRs & GitLab MRs in isolated worktrees and track specialist agents live."),
    (loadCGImage("docs/media/screen-diff-evidence.png"), 6, "Multi-Agent Findings, Coverage & 1-Click Publish", "Inspect verified inline diffs, copy comments for your agent, or Preview & Post cleanly to GitHub/GitLab."),
    (loadCGImage("docs/media/screen-auto-detectors.png"), 5, "Auto-Detectors & Smart Model Routing", "Automatically pick specialists and route deep vs. standard models for OSS, Enterprise, or Developer mode."),
    (loadCGImage("docs/media/screen-agent-studio.png"), 5, "16 Starter Specialists + Custom Agents", "Security, Correctness, Blast Radius, Logic & Contract, Kubernetes, Intent — plus your own SKILL.md agents."),
    (loadCGImage("docs/media/screen-runtime-settings.png"), 5, "Bring Your Own Agent, CLI & Model", "Auto-detect Antigravity, Claude Code, Codex, Gemini CLI, OpenCode, Ollama, or custom gateways.")
]

// 1. Write H.264 MP4 Walkthrough
let writer = try AVAssetWriter(outputURL: mp4Output, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 2_200_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel
    ]
])
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
])
writer.add(input)
guard writer.startWriting() else { throw writer.error! }
writer.startSession(atSourceTime: .zero)

var gifFrames: [CGImage] = []
var frameIndex: Int64 = 0
for (art, seconds, title, subtitle) in scenes {
    let slide = renderSlide(art: art, title: title, subtitle: subtitle, width: width, height: height)
    gifFrames.append(renderSlide(art: art, title: title, subtitle: subtitle, width: 960, height: 600))
    for _ in 0..<(seconds * Int(fps)) {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
              CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let pixel = buffer else { fatalError("Unable to create video frame.") }
        CVPixelBufferLockBaseAddress(pixel, [])
        guard let ctx = CGContext(
            data: CVPixelBufferGetBaseAddress(pixel), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { fatalError("Unable to draw video frame.") }
        ctx.draw(slide, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(pixel, [])
        guard adaptor.append(pixel, withPresentationTime: CMTime(value: frameIndex, timescale: fps)) else { throw writer.error! }
        frameIndex += 1
    }
}
input.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
guard writer.status == .completed else { throw writer.error! }
print("Wrote \(mp4Output.lastPathComponent) (\(frameIndex / Int64(fps)) seconds)")

// 2. Write Animated GIF
guard let gifDest = CGImageDestinationCreateWithURL(gifOutput as CFURL, UTType.gif.identifier as CFString, gifFrames.count, nil) else {
    fatalError("Could not create GIF destination")
}
CGImageDestinationSetProperties(gifDest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
for frame in gifFrames {
    CGImageDestinationAddImage(gifDest, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 2.6]] as CFDictionary)
}
guard CGImageDestinationFinalize(gifDest) else { fatalError("Failed to finalize GIF") }
print("Wrote \(gifOutput.lastPathComponent) (\(gifFrames.count) frames)")
