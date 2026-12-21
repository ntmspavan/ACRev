import AppKit
import AVFoundation
import CoreText
import CoreVideo

// Produce a short, privacy-safe illustrated product walkthrough from the generated demo previews.
// The recording intentionally does not imply that fixture reviews were executed by live agents.
let width = 1280, height = 800, fps: Int32 = 24
let output = URL(fileURLWithPath: "docs/media/acrev-walkthrough.mp4")
try? FileManager.default.removeItem(at: output)
let writer = try AVAssetWriter(outputURL: output, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: width,
    AVVideoHeightKey: height,
    AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 1_800_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264MainAutoLevel
    ]
])
input.expectsMediaDataInRealTime = false
let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferWidthKey as String: width,
    kCVPixelBufferHeightKey as String: height,
    kCVPixelBufferCGImageCompatibilityKey as String: true,
    kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
])
writer.add(input)
guard writer.startWriting() else { throw writer.error! }
writer.startSession(atSourceTime: .zero)

func image(_ path: String) -> CGImage {
    guard let img = NSImage(contentsOfFile: path), let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
        fatalError("Missing artwork: \(path)")
    }
    return cg
}
func text(_ str: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, x: CGFloat, y: CGFloat, in ctx: CGContext) {
    let attributed = NSAttributedString(string: str, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
}
let scenes: [(CGImage, Int, String, String)] = [
    (image("assets/acrev_wordmark.jpg"), 5, "ACRev · Agentic Code Review", "Illustrated product walkthrough · demo fixtures"),
    (image("docs/media/screen-merge-radar.png"), 10, "Coordinate your review team", "Queue changes and follow specialists in the command center."),
    (image("docs/media/screen-diff-evidence.png"), 10, "Inspect findings in context", "Read the changed lines and decide which findings deserve approval."),
    (image("docs/media/screen-agent-studio.png"), 12, "Add a specialist with one folder", "Create skills/<name>/SKILL.md, reload the library, and select the enabled reviewer."),
    (image("docs/media/screen-github-oauth.png"), 8, "Bring your own execution", "Connect GitHub and choose your existing agent or model runtime.")
]
var frameIndex: Int64 = 0
for (art, seconds, title, subtitle) in scenes {
    for _ in 0..<(seconds * Int(fps)) {
        while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.005) }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
              let pixel = buffer else { fatalError("Unable to create video frame.") }
        CVPixelBufferLockBaseAddress(pixel, [])
        guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: CVPixelBufferGetBytesPerRow(pixel), space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            fatalError("Unable to draw video frame.")
        }
        ctx.setFillColor(CGColor(red: 0.035, green: 0.055, blue: 0.09, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let available = CGRect(x: 0, y: 80, width: width, height: height - 80)
        let scale = min(available.width / CGFloat(art.width), available.height / CGFloat(art.height))
        let r = CGRect(x: available.midX - CGFloat(art.width) * scale / 2, y: available.midY - CGFloat(art.height) * scale / 2,
                       width: CGFloat(art.width) * scale, height: CGFloat(art.height) * scale)
        ctx.interpolationQuality = .high
        ctx.draw(art, in: r)
        text(title, size: 24, weight: .bold, color: .white, x: 32, y: 48, in: ctx)
        text(subtitle, size: 16, weight: .medium, color: NSColor(srgbRed: 0.35, green: 0.87, blue: 0.89, alpha: 1), x: 32, y: 20, in: ctx)
        text("DEMO ILLUSTRATION", size: 13, weight: .semibold, color: .lightGray, x: 1080, y: 20, in: ctx)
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
print("Wrote \(output.lastPathComponent) (\(frameIndex / Int64(fps)) seconds)")
