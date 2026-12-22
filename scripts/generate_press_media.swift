import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates crisp, 100% privacy-safe open-source showcase screenshots (1440x900)
// and an animated GIF walkthrough (docs/media/acrev-demo.gif) using only clean
// open-source demo fixtures (zero personal repos, zero credentials).

let outDir = URL(fileURLWithPath: "docs/media", isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let iconCG: CGImage? = {
    guard let img = NSImage(contentsOfFile: "assets/acrev_icon_source.png") else { return nil }
    return img.cgImage(forProposedRect: nil, context: nil, hints: nil)
}()

// Copy brand assets into docs/media/ for README & website
try? FileManager.default.removeItem(at: outDir.appendingPathComponent("acrev-wordmark.jpg"))
try? FileManager.default.copyItem(
    at: URL(fileURLWithPath: "assets/acrev_wordmark.jpg"),
    to: outDir.appendingPathComponent("acrev-wordmark.jpg")
)
try? FileManager.default.removeItem(at: outDir.appendingPathComponent("acrev-icon.png"))
try? FileManager.default.copyItem(
    at: URL(fileURLWithPath: "assets/acrev_icon_source.png"),
    to: outDir.appendingPathComponent("acrev-icon.png")
)

// MARK: - Drawing Primitives (Top-Down Flipped Coordinate System)

struct Palette {
    static let windowBg = NSColor(red: 0.085, green: 0.092, blue: 0.108, alpha: 1)
    static let sidebarBg = NSColor(red: 0.070, green: 0.076, blue: 0.090, alpha: 1)
    static let surface = NSColor(red: 0.115, green: 0.125, blue: 0.148, alpha: 1)
    static let surfaceAlt = NSColor(red: 0.098, green: 0.106, blue: 0.125, alpha: 1)
    static let heroTop = NSColor(red: 0.035, green: 0.055, blue: 0.105, alpha: 1)
    static let heroBot = NSColor(red: 0.055, green: 0.090, blue: 0.165, alpha: 1)
    static let border = NSColor(white: 1.0, alpha: 0.09)
    static let cyan = NSColor(red: 0.0, green: 0.78, blue: 1.0, alpha: 1)
    static let emerald = NSColor(red: 0.16, green: 0.86, blue: 0.54, alpha: 1)
    static let orange = NSColor(red: 0.98, green: 0.62, blue: 0.18, alpha: 1)
    static let red = NSColor(red: 0.95, green: 0.34, blue: 0.36, alpha: 1)
    static let purple = NSColor(red: 0.66, green: 0.48, blue: 0.98, alpha: 1)
    static let textPrimary = NSColor(white: 0.96, alpha: 1)
    static let textSecondary = NSColor(white: 0.62, alpha: 1)
    static let textTertiary = NSColor(white: 0.42, alpha: 1)
}

func fillRounded(_ rect: NSRect, radius: CGFloat, color: NSColor, stroke: NSColor? = nil, lineWidth: CGFloat = 1) {
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    color.setFill()
    path.fill()
    if let stroke {
        stroke.setStroke()
        path.lineWidth = lineWidth
        path.stroke()
    }
}

func drawText(_ str: String, at pt: NSPoint, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = Palette.textPrimary, mono: Bool = false) {
    let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    (str as NSString).draw(at: pt, withAttributes: attrs)
}

func drawPill(_ text: String, x: CGFloat, y: CGFloat, color: NSColor, bgAlpha: CGFloat = 0.16, fontSize: CGFloat = 10.5, mono: Bool = true) -> CGFloat {
    let font = mono ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .bold) : NSFont.systemFont(ofSize: fontSize, weight: .semibold)
    let size = (text as NSString).size(withAttributes: [.font: font])
    let w = size.width + 16
    let h = size.height + 7
    fillRounded(NSRect(x: x, y: y, width: w, height: h), radius: 6, color: color.withAlphaComponent(bgAlpha), stroke: color.withAlphaComponent(0.35), lineWidth: 0.8)
    (text as NSString).draw(at: NSPoint(x: x + 8, y: y + 3.5), withAttributes: [.font: font, .foregroundColor: color])
    return w
}

func drawWindowChrome(width: CGFloat, height: CGFloat, activeNavIndex: Int, title: String) {
    // Outer showcase backdrop (deep obsidian studio gradient)
    let bgGrad = NSGradient(starting: NSColor(red: 0.025, green: 0.036, blue: 0.064, alpha: 1), ending: NSColor(red: 0.015, green: 0.022, blue: 0.042, alpha: 1))
    bgGrad?.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 90)

    // Subtle radial cyan ambient glow behind window
    let glow = NSGradient(starting: Palette.cyan.withAlphaComponent(0.11), ending: NSColor.clear)
    glow?.draw(fromCenter: NSPoint(x: width * 0.5, y: height * 0.18), radius: 20, toCenter: NSPoint(x: width * 0.5, y: height * 0.18), radius: 520, options: [])

    // macOS App Window Frame
    let winRect = NSRect(x: 34, y: 26, width: width - 68, height: height - 52)
    fillRounded(winRect, radius: 14, color: Palette.windowBg, stroke: NSColor(white: 1, alpha: 0.14), lineWidth: 1.2)

    // Sidebar
    let sbRect = NSRect(x: winRect.minX, y: winRect.minY, width: 214, height: winRect.height)
    let sbPath = NSBezierPath(roundedRect: sbRect, xRadius: 14, yRadius: 14)
    Palette.sidebarBg.setFill()
    sbPath.fill()
    NSRect(x: sbRect.maxX - 14, y: sbRect.minY, width: 14, height: sbRect.height).fill()
    Palette.border.setFill()
    NSRect(x: sbRect.maxX, y: winRect.minY, width: 1, height: winRect.height).fill()

    // macOS Traffic Lights
    let tlColors: [NSColor] = [
        NSColor(red: 1.0, green: 0.37, blue: 0.34, alpha: 1),
        NSColor(red: 1.0, green: 0.74, blue: 0.18, alpha: 1),
        NSColor(red: 0.15, green: 0.79, blue: 0.25, alpha: 1),
    ]
    for (i, c) in tlColors.enumerated() {
        c.setFill()
        NSBezierPath(ovalIn: NSRect(x: winRect.minX + 18 + CGFloat(i) * 20, y: winRect.minY + 18, width: 12, height: 12)).fill()
    }

    // Sidebar Brand Lockup
    if let cg = iconCG, let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        let iconRect = CGRect(x: winRect.minX + 18, y: winRect.minY + 48, width: 26, height: 26)
        let clip = CGPath(roundedRect: iconRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        ctx.addPath(clip)
        ctx.clip()
        // Flip back for CGImage drawing in flipped NSGraphicsContext
        ctx.translateBy(x: 0, y: iconRect.minY + iconRect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: iconRect)
        ctx.restoreGState()
    }
    drawText("AC", at: NSPoint(x: winRect.minX + 52, y: winRect.minY + 51), size: 15, weight: .bold, color: .white)
    drawText("Rev", at: NSPoint(x: winRect.minX + 73, y: winRect.minY + 51), size: 15, weight: .bold, color: Palette.cyan)

    // Sidebar Navigation Items
    let navItems = [
        ("Merge Radar", ""),
        ("Reviews", "5"),
        ("Repositories", "3"),
        ("Agent Studio", "15"),
        ("Integrations", ""),
        ("Stats & Audit", ""),
    ]
    for (idx, item) in navItems.enumerated() {
        let ny = winRect.minY + 96 + CGFloat(idx) * 34
        let itemRect = NSRect(x: winRect.minX + 10, y: ny, width: 194, height: 28)
        if idx == activeNavIndex {
            fillRounded(itemRect, radius: 7, color: Palette.cyan.withAlphaComponent(0.18), stroke: Palette.cyan.withAlphaComponent(0.35), lineWidth: 0.8)
        }
        drawText(item.0, at: NSPoint(x: winRect.minX + 24, y: ny + 6), size: 12.5, weight: idx == activeNavIndex ? .semibold : .regular, color: idx == activeNavIndex ? .white : Palette.textSecondary)
        if !item.1.isEmpty {
            let bRect = NSRect(x: itemRect.maxX - 30, y: ny + 6, width: 22, height: 16)
            fillRounded(bRect, radius: 8, color: NSColor(white: 1, alpha: 0.10))
            drawText(item.1, at: NSPoint(x: bRect.minX + (item.1.count > 1 ? 4 : 7), y: ny + 7), size: 10, weight: .bold, color: Palette.textSecondary, mono: true)
        }
    }

    // Sidebar Footer Engine Status
    Palette.border.setFill()
    NSRect(x: winRect.minX + 12, y: winRect.maxY - 46, width: 190, height: 1).fill()
    Palette.emerald.setFill()
    NSBezierPath(ovalIn: NSRect(x: winRect.minX + 20, y: winRect.maxY - 28, width: 8, height: 8)).fill()
    drawText("Engine ready · 5.8 MB", at: NSPoint(x: winRect.minX + 34, y: winRect.maxY - 31), size: 11, weight: .medium, color: Palette.textSecondary)
    _ = drawPill("⌘K", x: winRect.minX + 170, y: winRect.maxY - 35, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 10)

    // Top Toolbar Bar
    let tbRect = NSRect(x: sbRect.maxX + 1, y: winRect.minY, width: winRect.width - 215, height: 48)
    Palette.border.setFill()
    NSRect(x: tbRect.minX, y: tbRect.maxY, width: tbRect.width, height: 1).fill()
    drawText(title, at: NSPoint(x: tbRect.minX + 20, y: tbRect.minY + 14), size: 15, weight: .semibold, color: .white)
    _ = drawPill("LOCAL-FIRST · Built for macOS", x: tbRect.maxX - 245, y: tbRect.minY + 13, color: Palette.emerald, bgAlpha: 0.14, fontSize: 9.5)
    _ = drawPill("+ Dispatch ⌘N", x: tbRect.maxX - 365, y: tbRect.minY + 13, color: Palette.cyan, bgAlpha: 0.16, fontSize: 10)
}

func drawMergeRadarGraphic(in rect: NSRect, phase: CGFloat) {
    fillRounded(rect, radius: 12, color: NSColor(red: 0.03, green: 0.045, blue: 0.08, alpha: 0.85), stroke: Palette.cyan.withAlphaComponent(0.24), lineWidth: 1)
    let core = NSPoint(x: rect.minX + rect.width * 0.52, y: rect.midY)
    let merge = NSPoint(x: rect.minX + rect.width * 0.87, y: rect.midY)

    // Expanding sonar ring
    let pulseR = 20 + phase.truncatingRemainder(dividingBy: 1.0) * 44
    Palette.cyan.withAlphaComponent((1 - phase.truncatingRemainder(dividingBy: 1.0)) * 0.30).setStroke()
    let ring = NSBezierPath(ovalIn: NSRect(x: core.x - pulseR, y: core.y - pulseR, width: pulseR * 2, height: pulseR * 2))
    ring.lineWidth = 1.1
    ring.stroke()

    let rails: [(String, CGFloat, NSColor)] = [
        ("SEC", 0.16, Palette.cyan),
        ("COR", 0.30, Palette.emerald),
        ("REL", 0.44, Palette.cyan),
        ("CONC", 0.58, Palette.orange),
        ("DB", 0.72, Palette.emerald),
        ("TEST", 0.86, Palette.emerald),
    ]
    for (idx, r) in rails.enumerated() {
        let start = NSPoint(x: rect.minX + 16, y: rect.minY + rect.height * r.1)
        let c1 = NSPoint(x: rect.minX + rect.width * 0.28, y: start.y)
        let c2 = NSPoint(x: rect.minX + rect.width * 0.34, y: core.y)
        let path = NSBezierPath()
        path.move(to: start)
        path.curve(to: core, controlPoint1: c1, controlPoint2: c2)
        r.2.withAlphaComponent(0.65).setStroke()
        path.lineWidth = 1.5
        path.stroke()

        r.2.setFill()
        NSBezierPath(ovalIn: NSRect(x: start.x - 3.5, y: start.y - 3.5, width: 7, height: 7)).fill()
        drawText(r.0, at: NSPoint(x: start.x + 8, y: start.y - 6), size: 8.5, weight: .bold, color: NSColor(white: 0.9, alpha: 0.85), mono: true)

        // Traveling packet
        let u = (phase + CGFloat(idx) * 0.17).truncatingRemainder(dividingBy: 1.0)
        let inv = 1 - u
        let px = inv*inv*inv*start.x + 3*inv*inv*u*c1.x + 3*inv*u*u*c2.x + u*u*u*core.x
        let py = inv*inv*inv*start.y + 3*inv*inv*u*c1.y + 3*inv*u*u*c2.y + u*u*u*core.y
        r.2.setFill()
        NSBezierPath(ovalIn: NSRect(x: px - 3.2, y: py - 3.2, width: 6.4, height: 6.4)).fill()
    }

    // Main convergence spine
    let spine = NSBezierPath()
    spine.move(to: core)
    spine.line(to: merge)
    Palette.emerald.setStroke()
    spine.lineWidth = 2.4
    spine.stroke()

    let mu = (phase * 1.1).truncatingRemainder(dividingBy: 1.0)
    let mx = core.x + (merge.x - core.x) * mu
    Palette.emerald.setFill()
    NSBezierPath(ovalIn: NSRect(x: mx - 3.5, y: core.y - 3.5, width: 7, height: 7)).fill()

    // Central Agent Visor Pill
    fillRounded(NSRect(x: core.x - 28, y: core.y - 20, width: 56, height: 40), radius: 11, color: NSColor(red: 0.05, green: 0.09, blue: 0.16, alpha: 1), stroke: Palette.cyan, lineWidth: 1.6)
    drawText("⟨✓⟩", at: NSPoint(x: core.x - 16, y: core.y - 10), size: 15, weight: .bold, color: Palette.cyan, mono: true)

    // Right Verified Merge Diamond
    let d: CGFloat = 17
    let dia = NSBezierPath()
    dia.move(to: NSPoint(x: merge.x, y: merge.y - d))
    dia.line(to: NSPoint(x: merge.x + d, y: merge.y))
    dia.line(to: NSPoint(x: merge.x, y: merge.y + d))
    dia.line(to: NSPoint(x: merge.x - d, y: merge.y))
    dia.close()
    Palette.emerald.withAlphaComponent(0.24).setFill()
    dia.fill()
    Palette.emerald.setStroke()
    dia.lineWidth = 1.8
    dia.stroke()
    drawText("✓", at: NSPoint(x: merge.x - 5.5, y: merge.y - 8), size: 14, weight: .bold, color: Palette.emerald)
    drawText("MERGE", at: NSPoint(x: merge.x - 16, y: merge.y + d + 5), size: 8, weight: .bold, color: Palette.emerald, mono: true)
}

// MARK: - Screen 1: Merge Radar

func renderMergeRadar(phase: CGFloat = 0.35) -> CGImage {
    let W: CGFloat = 1440, H: CGFloat = 900
    let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        drawWindowChrome(width: W, height: H, activeNavIndex: 0, title: "Merge Radar")
        let cx: CGFloat = 272, cw: CGFloat = W - 332

        // Hero Banner
        let heroRect = NSRect(x: cx, y: 94, width: cw, height: 222)
        let grad = NSGradient(starting: Palette.heroTop, ending: Palette.heroBot)
        let heroPath = NSBezierPath(roundedRect: heroRect, xRadius: 14, yRadius: 14)
        grad?.draw(in: heroPath, angle: 0)
        Palette.cyan.withAlphaComponent(0.24).setStroke()
        heroPath.lineWidth = 1.1
        heroPath.stroke()

        drawText("● PRINCIPAL-WORKSTATION · PROFILE: STANDARD • 3 AGENTS LIVE", at: NSPoint(x: cx + 24, y: heroRect.minY + 18), size: 10.5, weight: .bold, color: Palette.emerald, mono: true)
        drawText("AC", at: NSPoint(x: cx + 24, y: heroRect.minY + 42), size: 28, weight: .bold, color: .white)
        drawText("Rev", at: NSPoint(x: cx + 64, y: heroRect.minY + 42), size: 28, weight: .bold, color: Palette.cyan)
        drawText(" Merge Radar", at: NSPoint(x: cx + 174, y: heroRect.minY + 42), size: 28, weight: .bold, color: .white)
        drawText("Agentic code review · Your agents, your models, your evidence.", at: NSPoint(x: cx + 24, y: heroRect.minY + 82), size: 13, color: Palette.textSecondary)

        // 5 KPI Tiles
        let kpis = [("ATTENTION", "2", Palette.orange), ("READY TO SHIP", "2", Palette.emerald), ("IN FLIGHT", "1", Palette.cyan), ("COVERAGE", "97%", NSColor(red: 0.45, green: 0.78, blue: 1, alpha: 1)), ("LOCAL AI", "Ollama", NSColor.white)]
        for (i, k) in kpis.enumerated() {
            let kr = NSRect(x: cx + 24 + CGFloat(i) * 116, y: heroRect.minY + 112, width: 106, height: 50)
            fillRounded(kr, radius: 8, color: NSColor(white: 1, alpha: 0.06), stroke: NSColor(white: 1, alpha: 0.10))
            drawText(k.0, at: NSPoint(x: kr.minX + 10, y: kr.minY + 7), size: 8.5, weight: .bold, color: Palette.textSecondary, mono: true)
            drawText(k.1, at: NSPoint(x: kr.minX + 10, y: kr.minY + 23), size: 16, weight: .bold, color: k.2, mono: true)
        }

        // Action pills
        var bx = cx + 24
        bx += drawPill("Dispatch PRs / MRs", x: bx, y: heroRect.minY + 176, color: Palette.cyan, bgAlpha: 0.24, fontSize: 11, mono: false) + 10
        bx += drawPill("Paste Clipboard & Run", x: bx, y: heroRect.minY + 176, color: .white, bgAlpha: 0.10, fontSize: 11, mono: false) + 10
        bx += drawPill("Approve 2 Clean", x: bx, y: heroRect.minY + 176, color: Palette.emerald, bgAlpha: 0.22, fontSize: 11, mono: false) + 10
        _ = drawPill("GitHub Connected · @oss-dev", x: bx, y: heroRect.minY + 176, color: Palette.emerald, bgAlpha: 0.14, fontSize: 11, mono: false)

        // Creative Merge Radar on right of Hero
        drawMergeRadarGraphic(in: NSRect(x: heroRect.maxX - 310, y: heroRect.minY + 18, width: 288, height: 186), phase: phase)

        // Compact Interactive 5-Stage Live Pipeline Rail
        let railRect = NSRect(x: cx, y: 332, width: cw, height: 76)
        fillRounded(railRect, radius: 12, color: Palette.surface, stroke: Palette.border)
        let stages = [
            ("01", "Context & Diff", "3 repos", "Git worktrees · Skills", Palette.textSecondary),
            ("02", "Review plan", "3 live", "Security, Concurrency", Palette.cyan),
            ("03", "Evidence Judge", "5 verified", "Challenge · Deduplicate", Palette.purple),
            ("04", "Human Approval", "2 waiting", "Explicit publish gate", Palette.orange),
            ("05", "Ready & Shipped", "2 clean", "Sanitized & audited", Palette.emerald),
        ]
        let sw = (cw - 64) / 5
        for (i, s) in stages.enumerated() {
            let sr = NSRect(x: cx + 10 + CGFloat(i) * (sw + 11), y: railRect.minY + 9, width: sw, height: 58)
            fillRounded(sr, radius: 8, color: s.4.withAlphaComponent(i == 1 ? 0.14 : 0.06), stroke: s.4.withAlphaComponent(i == 1 ? 0.45 : 0.18))
            drawText(s.0, at: NSPoint(x: sr.minX + 10, y: sr.minY + 7), size: 9, weight: .bold, color: Palette.textTertiary, mono: true)
            drawText(s.2, at: NSPoint(x: sr.maxX - 72, y: sr.minY + 7), size: 10, weight: .bold, color: s.4, mono: true)
            drawText(s.1, at: NSPoint(x: sr.minX + 10, y: sr.minY + 22), size: 11.5, weight: .semibold, color: .white)
            drawText(s.3, at: NSPoint(x: sr.minX + 10, y: sr.minY + 38), size: 10, color: Palette.textSecondary)
        }

        // Live Running Agents Strip
        drawText("Currently Running Agents", at: NSPoint(x: cx, y: 424), size: 14, weight: .bold, color: .white)
        let liveCards = [
            ("Security Reviewer", "acme/exporter-runtime#128", "Ollama · qwen2.5-coder", 0.72),
            ("Concurrency Reviewer", "acme/exporter-runtime#128", "Antigravity CLI (agy)", 0.58),
            ("Reliability Reviewer", "acme/exporter-runtime#128", "Ollama · qwen3.5:9b", 0.44),
        ]
        let lw = (cw - 24) / 3
        for (i, lc) in liveCards.enumerated() {
            let lr = NSRect(x: cx + CGFloat(i) * (lw + 12), y: 448, width: lw, height: 74)
            fillRounded(lr, radius: 10, color: Palette.surface, stroke: Palette.cyan.withAlphaComponent(0.32))
            drawText(lc.0, at: NSPoint(x: lr.minX + 14, y: lr.minY + 12), size: 12.5, weight: .semibold, color: .white)
            drawText(lc.1, at: NSPoint(x: lr.minX + 14, y: lr.minY + 30), size: 10.5, color: Palette.textSecondary, mono: true)
            _ = drawPill(lc.2, x: lr.maxX - 154, y: lr.minY + 11, color: Palette.cyan, bgAlpha: 0.14, fontSize: 9.5)
            // Animated progress bar
            let barBg = NSRect(x: lr.minX + 14, y: lr.maxY - 16, width: lr.width - 28, height: 5)
            fillRounded(barBg, radius: 2.5, color: NSColor(white: 1, alpha: 0.08))
            let prog = min(0.95, CGFloat(lc.3) + (phase - 0.35) * 0.25)
            fillRounded(NSRect(x: barBg.minX, y: barBg.minY, width: barBg.width * max(0.18, prog), height: 5), radius: 2.5, color: Palette.cyan)
        }

        // Actionable 3-Column Triage Board
        drawText("Actionable Triage Board", at: NSPoint(x: cx, y: 540), size: 14, weight: .bold, color: .white)
        let cols: [(String, NSColor, [(String, String, String, NSColor)])] = [
            ("Needs Attention", Palette.orange, [
                ("acme/payments-service#412", "Add idempotency key to refund webhook", "BLOCKED · 2 findings", Palette.red),
                ("platform/billing-worker!91", "Migrate invoice ledger table to partitioned schema", "ADVISORIES · 2 findings", Palette.orange),
            ]),
            ("Ready to Ship", Palette.emerald, [
                ("acme/payments-service#410", "Add structured metrics labels for checkout latency", "PASS CLEAN · 0 findings", Palette.emerald),
                ("acme/auth-gateway#184", "Document OAuth device flow timeout defaults", "PASS CLEAN · 0 findings", Palette.emerald),
            ]),
            ("In Flight", Palette.cyan, [
                ("acme/exporter-runtime#128", "Fix connection pool leak on TLS timeout error path", "3 AGENTS RUNNING · Worktree OK", Palette.cyan),
            ]),
        ]
        for (i, col) in cols.enumerated() {
            let colR = NSRect(x: cx + CGFloat(i) * (lw + 12), y: 564, width: lw, height: 280)
            fillRounded(colR, radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
            drawText(col.0, at: NSPoint(x: colR.minX + 14, y: colR.minY + 12), size: 12.5, weight: .bold, color: col.1)
            for (j, card) in col.2.enumerated() {
                let cr = NSRect(x: colR.minX + 12, y: colR.minY + 42 + CGFloat(j) * 108, width: colR.width - 24, height: 96)
                fillRounded(cr, radius: 9, color: Palette.surface, stroke: Palette.border)
                drawText(card.0, at: NSPoint(x: cr.minX + 12, y: cr.minY + 10), size: 11.5, weight: .semibold, color: .white, mono: true)
                _ = drawPill("A 98%", x: cr.maxX - 56, y: cr.minY + 8, color: Palette.emerald, bgAlpha: 0.14, fontSize: 9.5)
                drawText(card.1, at: NSPoint(x: cr.minX + 12, y: cr.minY + 34), size: 11, color: Palette.textSecondary)
                _ = drawPill(card.2, x: cr.minX + 12, y: cr.minY + 62, color: card.3, bgAlpha: 0.16, fontSize: 9.5)
            }
        }
        return true
    }
    return img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

// MARK: - Screen 2: Reviews — 4-Column Diff & Verified Evidence

func renderDiffAndEvidence() -> CGImage {
    let W: CGFloat = 1440, H: CGFloat = 900
    let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        drawWindowChrome(width: W, height: H, activeNavIndex: 1, title: "Reviews · 4-Column Diff & Evidence")
        let qx: CGFloat = 250, qw: CGFloat = 290
        let dx: CGFloat = qx + qw + 1, dw: CGFloat = W - 34 - dx

        // Left Queue Pane
        fillRounded(NSRect(x: qx, y: 75, width: qw, height: H - 101), radius: 0, color: Palette.surfaceAlt)
        Palette.border.setFill()
        NSRect(x: qx + qw, y: 75, width: 1, height: H - 101).fill()

        _ = drawPill("All", x: qx + 12, y: 88, color: Palette.cyan, bgAlpha: 0.22, fontSize: 10, mono: false)
        _ = drawPill("10m ago ▾", x: qx + 56, y: 88, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 10, mono: false)
        _ = drawPill("Newest ▾", x: qx + 138, y: 88, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 10, mono: false)
        _ = drawPill("All Repos ▾", x: qx + 12, y: 118, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 10, mono: false)
        _ = drawPill("All Users ▾", x: qx + 104, y: 118, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 10, mono: false)

        let queueItems = [
            ("acme/payments-service#412", "Add idempotency key to refund webhook", "BLOCKED", "2 kept · @alex · 4m ago", Palette.red, true),
            ("acme/exporter-runtime#128", "Fix connection leak on TLS error path", "ANALYZING", "1 kept · @maya · 10m ago", Palette.cyan, false),
            ("platform/billing-worker!91", "Partition invoice ledger migration", "ADVISORIES", "2 kept · @dev · 2h ago", Palette.orange, false),
            ("acme/payments-service#410", "Checkout latency metric tags", "PASS CLEAN", "0 kept · @sara · 1d ago", Palette.emerald, false),
        ]
        for (i, q) in queueItems.enumerated() {
            let yr = NSRect(x: qx + 10, y: 158 + CGFloat(i) * 94, width: qw - 20, height: 84)
            fillRounded(yr, radius: 9, color: q.5 ? Palette.cyan.withAlphaComponent(0.14) : Palette.surface, stroke: q.5 ? Palette.cyan.withAlphaComponent(0.45) : Palette.border)
            drawText(q.0, at: NSPoint(x: yr.minX + 10, y: yr.minY + 10), size: 11, weight: .semibold, color: .white, mono: true)
            drawText(q.1, at: NSPoint(x: yr.minX + 10, y: yr.minY + 30), size: 11, color: Palette.textSecondary)
            _ = drawPill(q.2, x: yr.minX + 10, y: yr.minY + 54, color: q.4, bgAlpha: 0.18, fontSize: 9)
            drawText(q.3, at: NSPoint(x: yr.minX + 94, y: yr.minY + 57), size: 9.5, color: Palette.textTertiary)
        }

        // Right Detail Header
        let hdr = NSRect(x: dx + 18, y: 88, width: dw - 36, height: 146)
        drawText("acme/payments-service#412", at: NSPoint(x: hdr.minX, y: hdr.minY), size: 14, weight: .bold, color: Palette.cyan, mono: true)
        _ = drawPill("Awaiting Approval", x: hdr.minX + 230, y: hdr.minY - 2, color: Palette.orange, bgAlpha: 0.18, fontSize: 10, mono: false)
        _ = drawPill("Preview & Post", x: hdr.maxX - 240, y: hdr.minY - 2, color: .white, bgAlpha: 0.12, fontSize: 10.5, mono: false)
        _ = drawPill("Approve & Publish", x: hdr.maxX - 130, y: hdr.minY - 2, color: Palette.emerald, bgAlpha: 0.24, fontSize: 10.5, mono: false)

        drawText("Add idempotency key to refund webhook handler", at: NSPoint(x: hdr.minX, y: hdr.minY + 26), size: 18, weight: .bold, color: .white)
        drawText("feat/refund-idempotency → main · SHA 9f41c8a2 · Worktree: job-412 (14.2 MB) · Ollama · qwen2.5-coder:14b", at: NSPoint(x: hdr.minX, y: hdr.minY + 52), size: 11, color: Palette.textSecondary, mono: true)

        // Risk & Adjudicator Box
        let adjBox = NSRect(x: hdr.minX, y: hdr.minY + 76, width: hdr.width, height: 64)
        fillRounded(adjBox, radius: 9, color: Palette.surface, stroke: Palette.red.withAlphaComponent(0.32))
        _ = drawPill("GATE: BLOCKED", x: adjBox.minX + 12, y: adjBox.minY + 10, color: Palette.red, bgAlpha: 0.22, fontSize: 10)
        _ = drawPill("RISK: HIGH (88)", x: adjBox.minX + 124, y: adjBox.minY + 10, color: Palette.orange, bgAlpha: 0.18, fontSize: 10)
        drawText("Router: Financial / payment surface + Auth webhook verification modified -> Security, Correctness, Database, Testing", at: NSPoint(x: adjBox.minX + 12, y: adjBox.minY + 38), size: 10.5, color: Palette.textSecondary)

        // Verified Finding Evidence Card
        let cardR = NSRect(x: hdr.minX, y: 252, width: hdr.width, height: 224)
        fillRounded(cardR, radius: 12, color: Palette.surface, stroke: Palette.red.withAlphaComponent(0.35))
        _ = drawPill("CRITICAL", x: cardR.minX + 14, y: cardR.minY + 14, color: Palette.red, bgAlpha: 0.28, fontSize: 10)
        drawText("Sources/Payments/WebhookHandler.swift:64", at: NSPoint(x: cardR.minX + 94, y: cardR.minY + 16), size: 12, weight: .semibold, color: .white, mono: true)
        _ = drawPill("VERIFIED IN DIFF", x: cardR.minX + 398, y: cardR.minY + 14, color: Palette.emerald, bgAlpha: 0.18, fontSize: 9.5)
        _ = drawPill("94% conf", x: cardR.minX + 522, y: cardR.minY + 14, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 9.5)
        _ = drawPill("Approve", x: cardR.maxX - 150, y: cardR.minY + 13, color: Palette.emerald, bgAlpha: 0.24, fontSize: 10.5, mono: false)
        _ = drawPill("Dismiss", x: cardR.maxX - 76, y: cardR.minY + 13, color: Palette.textSecondary, bgAlpha: 0.14, fontSize: 10.5, mono: false)

        drawText("HMAC signature verified with non-constant-time == and checked after JSON decode", at: NSPoint(x: cardR.minX + 14, y: cardR.minY + 46), size: 14, weight: .bold, color: .white)
        drawText("Timing side-channel leaks valid signature bytes; untrusted payload is parsed before verifying X-Webhook-Signature.", at: NSPoint(x: cardR.minX + 14, y: cardR.minY + 70), size: 11.5, color: Palette.textSecondary)

        // Embedded dark code snippet
        let snip = NSRect(x: cardR.minX + 14, y: cardR.minY + 96, width: cardR.width - 28, height: 112)
        fillRounded(snip, radius: 8, color: NSColor(red: 0.04, green: 0.05, blue: 0.075, alpha: 1), stroke: Palette.border)
        drawText("  62   let payload = try decoder.decode(RefundEvent.self, from: body)", at: NSPoint(x: snip.minX + 12, y: snip.minY + 10), size: 11.5, color: Palette.textSecondary, mono: true)
        fillRounded(NSRect(x: snip.minX + 4, y: snip.minY + 32, width: snip.width - 8, height: 22), radius: 4, color: Palette.red.withAlphaComponent(0.18))
        drawText("- 64   guard headerSig == expectedHMAC(body, secret) else { return .unauthorized }", at: NSPoint(x: snip.minX + 12, y: snip.minY + 35), size: 11.5, color: Palette.red, mono: true)
        fillRounded(NSRect(x: snip.minX + 4, y: snip.minY + 58, width: snip.width - 8, height: 22), radius: 4, color: Palette.emerald.withAlphaComponent(0.18))
        drawText("+ 64   guard constantTimeEqual(headerSig, expectedHMAC(body, secret)) else { return .unauthorized }", at: NSPoint(x: snip.minX + 12, y: snip.minY + 61), size: 11.5, color: Palette.emerald, mono: true)
        drawText("  65   let payload = try decoder.decode(RefundEvent.self, from: body) // parse only after verified", at: NSPoint(x: snip.minX + 12, y: snip.minY + 86), size: 11.5, color: Palette.textSecondary, mono: true)

        // 4-Column Side-by-Side Native AppKit Diff Table Preview
        let diffR = NSRect(x: hdr.minX, y: 494, width: hdr.width, height: 350)
        fillRounded(diffR, radius: 12, color: NSColor(red: 0.055, green: 0.062, blue: 0.080, alpha: 1), stroke: Palette.border)
        drawText("4-Column Native AppKit Diff Viewer · Sources/Payments/WebhookHandler.swift (+18 / -6)", at: NSPoint(x: diffR.minX + 14, y: diffR.minY + 12), size: 11.5, weight: .semibold, color: Palette.textSecondary, mono: true)
        Palette.border.setFill()
        NSRect(x: diffR.minX, y: diffR.minY + 36, width: diffR.width, height: 1).fill()
        NSRect(x: diffR.midX, y: diffR.minY + 36, width: 1, height: diffR.height - 36).fill()

        let diffRows: [(String, String, NSColor?, String, String, NSColor?)] = [
            ("59", "func handleRefund(_ req: Request) async throws {", nil, "59", "func handleRefund(_ req: Request) async throws {", nil),
            ("60", "    let body = try await req.body.collect()", nil, "60", "    let body = try await req.body.collect()", nil),
            ("61", "    let event = try JSONDecoder().decode(body)", Palette.red.withAlphaComponent(0.15), "61", "    guard let sig = req.headers[\"X-Signature\"] else {", Palette.emerald.withAlphaComponent(0.15)),
            ("62", "    if sig != computeHMAC(body) { throw AuthError() }", Palette.red.withAlphaComponent(0.15), "62", "        throw Abort(.unauthorized)", Palette.emerald.withAlphaComponent(0.15)),
            ("63", "    try await ledger.applyRefund(event.id)", nil, "63", "    }", Palette.emerald.withAlphaComponent(0.15)),
            ("64", "    return .ok", nil, "64", "    guard hmacEqual(sig, expected) else { throw .unauth }", Palette.emerald.withAlphaComponent(0.15)),
            ("", "", nil, "65", "    let event = try JSONDecoder().decode(body)", Palette.emerald.withAlphaComponent(0.15)),
            ("65", "}", nil, "66", "    try await ledger.applyIdempotent(event.key)", Palette.emerald.withAlphaComponent(0.15)),
            ("", "", nil, "67", "    return .ok", nil),
            ("", "", nil, "68", "}", nil),
        ]
        for (idx, row) in diffRows.enumerated() {
            let ry = diffR.minY + 46 + CGFloat(idx) * 28
            if let lc = row.2 { fillRounded(NSRect(x: diffR.minX + 2, y: ry - 2, width: diffR.width / 2 - 4, height: 24), radius: 2, color: lc) }
            if let rc = row.5 { fillRounded(NSRect(x: diffR.midX + 2, y: ry - 2, width: diffR.width / 2 - 4, height: 24), radius: 2, color: rc) }
            drawText(row.0, at: NSPoint(x: diffR.minX + 12, y: ry + 2), size: 10.5, color: Palette.textTertiary, mono: true)
            drawText(row.1, at: NSPoint(x: diffR.minX + 42, y: ry + 2), size: 10.5, color: Palette.textPrimary, mono: true)
            drawText(row.3, at: NSPoint(x: diffR.midX + 12, y: ry + 2), size: 10.5, color: Palette.textTertiary, mono: true)
            drawText(row.4, at: NSPoint(x: diffR.midX + 42, y: ry + 2), size: 10.5, color: Palette.textPrimary, mono: true)
        }
        return true
    }
    return img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

// MARK: - Screen 3: Agent Studio & Dynamic Repo Context

func renderAgentStudio() -> CGImage {
    let W: CGFloat = 1440, H: CGFloat = 900
    let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        drawWindowChrome(width: W, height: H, activeNavIndex: 3, title: "Agent Studio · Reviewer Skills")
        let cx: CGFloat = 272, cw: CGFloat = W - 332
        drawText("Agent Studio", at: NSPoint(x: cx, y: 87), size: 20, weight: .bold, color: .white)
        drawText("Manage file-based reviewers and repository context.", at: NSPoint(x: cx, y: 116), size: 12, color: Palette.textSecondary)
        _ = drawPill("Skills Folder  ↗", x: cx + cw - 332, y: 89, color: Palette.cyan, bgAlpha: 0.14, mono: false)
        _ = drawPill("Reload", x: cx + cw - 202, y: 89, color: Palette.textSecondary, mono: false)
        _ = drawPill("+ New Skill", x: cx + cw - 109, y: 89, color: Palette.emerald, bgAlpha: 0.23, mono: false)

        let listR = NSRect(x: cx, y: 151, width: 277, height: 686)
        fillRounded(listR, radius: 11, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("15 SKILL FOLDERS", at: NSPoint(x: listR.minX + 14, y: listR.minY + 12), size: 11, weight: .semibold, color: Palette.textSecondary, mono: true)
        let entries = [
            ("API Compatibility", "api_compatibility", true), ("Architecture", "architecture", true),
            ("Code Quality", "code_quality", true), ("Concurrency", "concurrency", true),
            ("Correctness", "correctness", true), ("Database", "database", true),
            ("Documentation", "documentation", true), ("Performance", "performance", true),
            ("Reliability", "reliability", true), ("Requirements", "requirements", true),
            ("Security", "security", true), ("Credential & Telemetry Leak Check", "secret-leak-prevention", false),
            ("Parameterized SQL Guard", "sql-injection-guard", false), ("Swift Concurrency Safety", "swift-concurrency-safety", false),
            ("Testing", "testing", true)
        ]
        for (i, sp) in entries.enumerated() {
            let sr = NSRect(x: listR.minX + 8, y: listR.minY + 38 + CGFloat(i) * 42, width: listR.width - 16, height: 39)
            fillRounded(sr, radius: 6, color: sp.1 == "security" ? Palette.cyan.withAlphaComponent(0.14) : Palette.surfaceAlt, stroke: sp.1 == "security" ? Palette.cyan.withAlphaComponent(0.40) : nil)
            (sp.2 ? Palette.emerald : Palette.textTertiary).setFill()
            NSBezierPath(ovalIn: NSRect(x: sr.minX + 9, y: sr.minY + 12, width: 7, height: 7)).fill()
            drawText(sp.0, at: NSPoint(x: sr.minX + 23, y: sr.minY + 4), size: 11.5, weight: .semibold)
            drawText(sp.1, at: NSPoint(x: sr.minX + 23, y: sr.minY + 21), size: 9.5, color: Palette.textSecondary, mono: true)
        }
        let edX = cx + 296, edW = cw - 296
        drawText("Security", at: NSPoint(x: edX + 5, y: 156), size: 24, weight: .bold)
        drawText("skills/security/SKILL.md", at: NSPoint(x: edX + 5, y: 190), size: 12, color: Palette.textSecondary, mono: true)
        _ = drawPill("Save SKILL.md", x: edX + edW - 120, y: 161, color: Palette.emerald, bgAlpha: 0.24, mono: false)
        let config = NSRect(x: edX, y: 225, width: edW, height: 217)
        fillRounded(config, radius: 10, color: Palette.surface, stroke: Palette.border)
        drawText("Reviewer configuration", at: NSPoint(x: edX + 15, y: 240), size: 15, weight: .semibold)
        for (i, pair) in [("Name", "Security"), ("Description", "Authentication, authorization, injection and credential safety"), ("File globs", "*")].enumerated() {
            let cy = config.minY + 47 + CGFloat(i) * 34
            drawText(pair.0, at: NSPoint(x: edX + 15, y: cy), size: 11, color: Palette.textSecondary)
            fillRounded(NSRect(x: edX + 132, y: cy - 4, width: edW - 150, height: 27), radius: 5, color: Palette.surfaceAlt, stroke: Palette.border)
            drawText(pair.1, at: NSPoint(x: edX + 142, y: cy), size: 11.5, mono: i == 2)
        }
        _ = drawPill("✓ Enabled", x: edX + 15, y: config.minY + 151, color: Palette.emerald, mono: false)
        _ = drawPill("Severity: Critical", x: edX + 132, y: config.minY + 151, color: Palette.red, mono: false)
        drawText("Select the agent runtime when submitting a review. Custom reviewers can match file globs.", at: NSPoint(x: edX + 15, y: config.minY + 185), size: 11, color: Palette.textSecondary)

        let editor = NSRect(x: edX, y: 460, width: edW, height: 377)
        fillRounded(editor, radius: 10, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Review instructions", at: NSPoint(x: edX + 15, y: editor.minY + 14), size: 15, weight: .semibold)
        let lines = [
            "# Security",
            "",
            "- Trace attacker-controlled input to sensitive sinks.",
            "  Check SQL, shell, templates, paths, requests and deserialization.",
            "- Validate authentication and authorization on changed routes.",
            "  Check token scope, signature verification and isolation.",
            "- Look for credentials and personal data in logs or telemetry.",
            "  Explain exploit prerequisites and impact.",
            "",
            "## Findings",
            "Report defects introduced by the change with concrete evidence,",
            "file and line, severity, impact, and suggested fix.",
            "If no supported findings exist, return an empty list."
        ]
        for (i, line) in lines.enumerated() {
            drawText(line, at: NSPoint(x: edX + 15, y: editor.minY + 51 + CGFloat(i) * 22), size: 12.5, color: line.hasPrefix("#") ? Palette.cyan : Palette.textPrimary, mono: true)
        }
        return true
    }
    return img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

// MARK: - Screen 4: Integrations — 1-Click GitHub Browser OAuth & Local AI

func renderIntegrations() -> CGImage {
    let W: CGFloat = 1440, H: CGFloat = 900
    let img = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        drawWindowChrome(width: W, height: H, activeNavIndex: 4, title: "Integrations · GitHub Browser OAuth & BYOA/BYOM")
        let cx: CGFloat = 272, cw: CGFloat = W - 332

        // GitHub Browser OAuth Hero Card
        let ghR = NSRect(x: cx, y: 94, width: cw, height: 248)
        let grad = NSGradient(starting: Palette.heroTop, ending: Palette.heroBot)
        let ghPath = NSBezierPath(roundedRect: ghR, xRadius: 14, yRadius: 14)
        grad?.draw(in: ghPath, angle: 0)
        Palette.cyan.withAlphaComponent(0.30).setStroke()
        ghPath.lineWidth = 1.1
        ghPath.stroke()

        drawText("Connect Personal GitHub", at: NSPoint(x: cx + 22, y: ghR.minY + 18), size: 19, weight: .bold, color: .white)
        _ = drawPill("RFC 8628 DEVICE FLOW · ZERO SERVER", x: cx + 266, y: ghR.minY + 20, color: Palette.cyan, bgAlpha: 0.16, fontSize: 9.5)
        drawText("Sign in via GitHub Browser OAuth (no client secret needed), reuse existing `gh` CLI auth, or open a pre-filled token page in 1 click.", at: NSPoint(x: cx + 22, y: ghR.minY + 48), size: 12, color: Palette.textSecondary)

        _ = drawPill("Browser OAuth (Device Flow)", x: cx + 22, y: ghR.minY + 82, color: Palette.cyan, bgAlpha: 0.24, fontSize: 11, mono: false)
        _ = drawPill("1-Click Browser Token", x: cx + 218, y: ghR.minY + 82, color: Palette.textSecondary, bgAlpha: 0.12, fontSize: 11, mono: false)
        _ = drawPill("Reuse `gh` CLI Auth", x: ghR.maxX - 180, y: ghR.minY + 82, color: .white, bgAlpha: 0.12, fontSize: 11, mono: false)

        // Verification Banner
        let verR = NSRect(x: cx + 22, y: ghR.minY + 122, width: cw - 44, height: 84)
        fillRounded(verR, radius: 10, color: Palette.cyan.withAlphaComponent(0.12), stroke: Palette.cyan.withAlphaComponent(0.45))
        drawText("PASTE THIS CODE IN GITHUB BROWSER TAB (ALREADY COPIED TO CLIPBOARD)", at: NSPoint(x: verR.minX + 16, y: verR.minY + 12), size: 9.5, weight: .bold, color: Palette.cyan, mono: true)
        drawText("RVOP-7K4M", at: NSPoint(x: verR.minX + 16, y: verR.minY + 34), size: 28, weight: .bold, color: .white, mono: true)
        _ = drawPill("Waiting for GitHub approval…", x: verR.maxX - 426, y: verR.minY + 30, color: Palette.emerald, bgAlpha: 0.14, fontSize: 11, mono: false)
        _ = drawPill("Open github.com/login/device ↗", x: verR.maxX - 216, y: verR.minY + 30, color: Palette.cyan, bgAlpha: 0.24, fontSize: 11, mono: false)

        drawText("Tokens are stored strictly in macOS Keychain (never in SQLite, logs, or telemetry). Read and publish tokens stay separated.", at: NSPoint(x: cx + 22, y: ghR.maxY - 26), size: 11, color: Palette.textTertiary)

        // Active AI Execution Runtime Card
        let aiR = NSRect(x: cx, y: 362, width: cw, height: 110)
        fillRounded(aiR, radius: 12, color: Palette.surface, stroke: Palette.emerald.withAlphaComponent(0.35))
        drawText("Active AI Execution Runtime (Zero-Friction Local & Cloud)", at: NSPoint(x: cx + 18, y: aiR.minY + 14), size: 14, weight: .bold, color: .white)
        drawText("● Local Ollama Ready · 4 models detected on 127.0.0.1:11434 (qwen2.5-coder:14b, qwen3.5:9b, qwen3.8:27b-mlx)", at: NSPoint(x: cx + 18, y: aiR.minY + 46), size: 12.5, weight: .semibold, color: Palette.emerald)
        drawText("Choose a local Ollama model for on-device inference. Check your model and gateway settings before sharing code.", at: NSPoint(x: cx + 18, y: aiR.minY + 72), size: 11.5, color: Palette.textSecondary)
        _ = drawPill("+ Add Cloud Model / Gateway", x: aiR.maxX - 220, y: aiR.minY + 38, color: Palette.cyan, bgAlpha: 0.18, fontSize: 11, mono: false)

        // Safe Local CLI Discovery Grid
        let discR = NSRect(x: cx, y: 492, width: cw, height: 350)
        fillRounded(discR, radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Safe macOS Tool Discovery (Stat-Only · Never Executes Shell Startup Scripts)", at: NSPoint(x: cx + 18, y: discR.minY + 14), size: 14, weight: .bold, color: .white)

        let tools = [
            ("git", "Found · /usr/bin/git", true, Palette.emerald),
            ("ollama", "Found · 4 local models", true, Palette.emerald),
            ("agy (Antigravity)", "Tier 2 · Opt-in CLI", true, Palette.cyan),
            ("claude", "Tier 2 · Claude Code CLI", false, Palette.textSecondary),
            ("codex", "Tier 2 · Codex CLI", false, Palette.textSecondary),
            ("gemini", "Tier 2 · Gemini CLI", false, Palette.textSecondary),
            ("opencode", "Tier 2 · OpenCode CLI", false, Palette.textSecondary),
            ("gh / glab", "Optional · Auth Reuse", false, Palette.textSecondary),
        ]
        let tw = (cw - 56) / 2
        for (i, t) in tools.enumerated() {
            let col = CGFloat(i % 2)
            let row = CGFloat(i / 2)
            let tr = NSRect(x: cx + 18 + col * (tw + 20), y: discR.minY + 52 + row * 68, width: tw, height: 54)
            fillRounded(tr, radius: 9, color: Palette.surface, stroke: t.2 ? t.3.withAlphaComponent(0.32) : Palette.border)
            drawText(t.0, at: NSPoint(x: tr.minX + 14, y: tr.minY + 10), size: 12.5, weight: .bold, color: .white, mono: true)
            drawText(t.1, at: NSPoint(x: tr.minX + 14, y: tr.minY + 29), size: 11, color: Palette.textSecondary)
            _ = drawPill(t.2 ? "READY" : "OPTIONAL", x: tr.maxX - 88, y: tr.minY + 15, color: t.3, bgAlpha: 0.16, fontSize: 9.5)
        }
        return true
    }
    return img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

// Illustrated settings preview. All test states below are sample UI data.
func renderRuntimeSettings() -> CGImage {
    let W: CGFloat = 1440, H: CGFloat = 900
    let image = NSImage(size: NSSize(width: W, height: H), flipped: true) { _ in
        NSGradient(starting: Palette.heroTop, ending: Palette.heroBot)?.draw(in: NSRect(x: 0, y: 0, width: W, height: H), angle: 90)
        let window = NSRect(x: 70, y: 28, width: 1300, height: 844)
        fillRounded(window, radius: 16, color: Palette.windowBg, stroke: Palette.border, lineWidth: 1.5)
        for (index, color) in [Palette.red, Palette.orange, Palette.emerald].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 92 + CGFloat(index) * 20, y: 50, width: 12, height: 12)).fill()
        }
        drawText("ACRev Settings", at: NSPoint(x: 640, y: 47), size: 16, weight: .semibold)
        _ = drawPill("ILLUSTRATED WORKSPACE", x: 1124, y: 47, color: Palette.textSecondary, fontSize: 10)
        let tabs = ["General", "Integrations", "Execution", "Security", "Telemetry", "Doctor", "Reset"]
        for (i, tab) in tabs.enumerated() {
            let tx = 280 + CGFloat(i) * 128
            if i == 1 { fillRounded(NSRect(x: tx - 11, y: 77, width: 116, height: 34), radius: 7, color: Palette.cyan.withAlphaComponent(0.17)) }
            drawText(tab, at: NSPoint(x: tx, y: 84), size: 13, weight: i == 1 ? .bold : .medium, color: i == 1 ? Palette.cyan : Palette.textSecondary)
        }
        let left: CGFloat = 108, right: CGFloat = 790
        drawText("Review execution", at: NSPoint(x: left, y: 137), size: 26, weight: .bold)
        drawText("Discover installed tools and verify a real response before sending repository data.", at: NSPoint(x: left, y: 171), size: 13, color: Palette.textSecondary)
        _ = drawPill("↻ Refresh Detection", x: 1159, y: 150, color: Palette.cyan, fontSize: 12, mono: false)
        let purpose = NSRect(x: left, y: 210, width: 1224, height: 170)
        fillRounded(purpose, radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Workspace purpose & automatic routing", at: NSPoint(x: left + 18, y: 226), size: 16, weight: .semibold)
        let modes = [("Individual Developer", "Intent & logic"), ("Open Source Contributor", "Forks, contracts & tests"), ("Enterprise Engineering", "Requirements & impact")]
        for (i, mode) in modes.enumerated() {
            let x = left + 18 + CGFloat(i) * 396
            fillRounded(NSRect(x: x, y: 257, width: 378, height: 63), radius: 9, color: i == 1 ? Palette.cyan.withAlphaComponent(0.12) : Palette.surface, stroke: i == 1 ? Palette.cyan.withAlphaComponent(0.7) : Palette.border)
            drawText(mode.0, at: NSPoint(x: x + 13, y: 267), size: 14, weight: .semibold)
            drawText(mode.1, at: NSPoint(x: x + 13, y: 291), size: 12, color: Palette.textSecondary)
        }
        _ = drawPill("✓ Risk-adaptive reviewer selection", x: left + 18, y: 336, color: Palette.emerald, fontSize: 12, mono: false)
        drawText("16 enabled starter skills · extensible folder library", at: NSPoint(x: left + 325, y: 343), size: 12, color: Palette.textSecondary)
        let agents = NSRect(x: left, y: 399, width: 662, height: 430)
        let connected = NSRect(x: right, y: 399, width: 542, height: 430)
        fillRounded(agents, radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        fillRounded(connected, radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Agent CLI runtimes", at: NSPoint(x: left + 18, y: 415), size: 16, weight: .semibold)
        drawText("Test a synthetic two-line review", at: NSPoint(x: left + 18, y: 438), size: 11, color: Palette.textSecondary)
        let runtimes: [(String, String, NSColor)] = [
            ("Antigravity CLI (agy)", "ACTIVE · Test Review passed (10.0s)", Palette.emerald),
            ("Claude Code CLI", "Installed · run 'claude auth login'", Palette.orange),
            ("Codex CLI", "Installed · quota/rate-limit aware", Palette.textSecondary),
            ("Gemini CLI", "Installed · JSON + code 41 checks", Palette.textSecondary),
            ("OpenCode CLI", "Installed · --archived + Ollama ready", Palette.textSecondary),
            ("Custom CLI Adapter", "Bring any executable returning JSON", Palette.cyan)
        ]
        for (i, runtime) in runtimes.enumerated() {
            let y = 468 + CGFloat(i) * 48
            fillRounded(NSRect(x: left + 15, y: y, width: 632, height: 42), radius: 8, color: Palette.surface, stroke: Palette.border)
            drawText(runtime.0, at: NSPoint(x: left + 27, y: y + 5), size: 12.5, weight: .semibold)
            drawText(runtime.1, at: NSPoint(x: left + 27, y: y + 23), size: 10.5, color: runtime.2)
            _ = drawPill("Test Review", x: left + 492, y: y + 9, color: Palette.cyan, fontSize: 10.5, mono: false)
        }
        drawText("Test All Active · manual executable paths · scoped API-key forwarding", at: NSPoint(x: left + 18, y: 780), size: 11, color: Palette.textSecondary)
        drawText("Providers & model gateways", at: NSPoint(x: right + 18, y: 415), size: 16, weight: .semibold)
        let endpoints: [(String, String, String)] = [
            ("Public GitHub", "Anonymous public PR access", "Test Connection"),
            ("Okta / enterprise OIDC", "Issuer discovery · configuration required", "Test Issuer"),
            ("Local Ollama", "Loopback · choose installed model", "Test Review"),
            ("Custom / LiteLLM gateway", "Standard model + optional deeper model", "Configure")
        ]
        for (i, item) in endpoints.enumerated() {
            let y = 455 + CGFloat(i) * 70
            fillRounded(NSRect(x: right + 15, y: y, width: 512, height: 60), radius: 8, color: Palette.surface, stroke: Palette.border)
            drawText(item.0, at: NSPoint(x: right + 28, y: y + 8), size: 13, weight: .semibold)
            drawText(item.1, at: NSPoint(x: right + 28, y: y + 29), size: 10.5, color: Palette.textSecondary)
            _ = drawPill(item.2, x: right + 386, y: y + 15, color: Palette.cyan, fontSize: 10, mono: false)
        }
        drawText("Deeper model: security, contracts, impact", at: NSPoint(x: right + 18, y: 752), size: 12, color: Palette.textSecondary)
        _ = drawPill("Apply Execution Settings", x: right + 337, y: 785, color: Palette.cyan, fontSize: 11, mono: false)
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

func savePNG(_ cg: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: cg)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("PNG encoding failed")
    }
    try data.write(to: url)
    print("Wrote \(url.path) (\(data.count) bytes)")
}

func resizeCGImage(_ cg: CGImage, width: Int, height: Int) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    return ctx.makeImage()!
}

func renderAutoDetectors() -> CGImage {
    let image = NSImage(size: NSSize(width: 1440, height: 900), flipped: true) { _ in
        let grad = NSGradient(starting: Palette.heroTop, ending: Palette.windowBg)
        grad?.draw(in: NSRect(x: 0, y: 0, width: 1440, height: 900), angle: 90)
        fillRounded(NSRect(x: 78, y: 40, width: 1284, height: 820), radius: 14, color: Palette.windowBg, stroke: NSColor(white: 1, alpha: 0.14))
        for (i, color) in [Palette.red, Palette.orange, Palette.emerald].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: 100 + CGFloat(i) * 20, y: 58, width: 12, height: 12)).fill()
        }
        drawText("ACRev Settings  ·  Auto-Detectors & Smart Agent Routing", at: NSPoint(x: 180, y: 56), size: 14, weight: .semibold, color: Palette.textSecondary)
        let tabs = ["General", "Integrations", "Auto-Detectors", "Execution", "Security", "Telemetry", "Doctor", "Reset"]
        for (i, tab) in tabs.enumerated() {
            let x: CGFloat = 180 + CGFloat(i) * 126
            if i == 2 { fillRounded(NSRect(x: x - 8, y: 92, width: 118, height: 28), radius: 7, color: Palette.cyan.withAlphaComponent(0.18)) }
            drawText(tab, at: NSPoint(x: x + 4, y: 98), size: 12, weight: i == 2 ? .semibold : .regular, color: i == 2 ? Palette.cyan : Palette.textSecondary)
        }
        let left: CGFloat = 118
        drawText("Workspace Mode & Code-Change Auto-Detectors", at: NSPoint(x: left, y: 146), size: 22, weight: .bold)
        drawText("Pick Open Source, Enterprise, or Developer defaults — and auto-route both specialists and model tiers (DEEP vs STD) from every diff.", at: NSPoint(x: left, y: 178), size: 12.5, color: Palette.textSecondary)

        // 3 Mode Cards
        let modes: [(String, String, Bool)] = [
            ("Individual Developer", "Fast loop · Intent, Correctness, Logic & Contract", false),
            ("Open Source Contributor", "Public PRs · fork awareness, API compat & tests", false),
            ("Enterprise Engineering", "Custom hosts, Okta SSO, K8s, Security & Blast Radius", true)
        ]
        for (i, mode) in modes.enumerated() {
            let x = left + CGFloat(i) * 408
            fillRounded(NSRect(x: x, y: 214, width: 390, height: 82), radius: 10, color: mode.2 ? Palette.cyan.withAlphaComponent(0.14) : Palette.surface, stroke: mode.2 ? Palette.cyan : Palette.border, lineWidth: mode.2 ? 1.5 : 1)
            drawText(mode.0, at: NSPoint(x: x + 16, y: 228), size: 14, weight: .semibold)
            drawText(mode.1, at: NSPoint(x: x + 16, y: 254), size: 11.5, color: Palette.textSecondary)
            if mode.2 { _ = drawPill("ACTIVE", x: x + 308, y: 225, color: Palette.emerald, fontSize: 9.5) }
        }

        // 8 Auto-Detector Toggles Grid
        fillRounded(NSRect(x: left, y: 316, width: 1206, height: 216), radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Automatic Code-Change Detectors & Model-Tier Auto-Routing", at: NSPoint(x: left + 18, y: 332), size: 15, weight: .semibold)
        let detectors: [(String, String)] = [
            ("Kubernetes, Helm & IaC", "Routes Kubernetes, Blast Radius, Security & Reliability"),
            ("Auth, Security, Okta & Payments", "Routes Security, Correctness, Testing & Blast Radius"),
            ("Database Queries & Migrations", "Routes Database, Reliability, Performance & Logic/Contract"),
            ("API, Protobuf & Route Contracts", "Routes API Compatibility, Logic/Contract & Blast Radius"),
            ("Concurrency, Locks & Workers", "Routes Concurrency, Performance, Reliability & Contract"),
            ("Intent & Requirements Drift", "Validates PR title/description + repo context vs diff"),
            ("Open-Source Forks & Conventions", "Detects external fork PRs, compat & regression tests"),
            ("Custom Agent SKILL.md Globs", "Triggers unlimited custom Agent Studio skills by glob")
        ]
        for (i, d) in detectors.enumerated() {
            let col = CGFloat(i % 2)
            let row = CGFloat(i / 2)
            let dx = left + 18 + col * 594
            let dy = 368 + row * 38
            _ = drawPill("ON", x: dx, y: dy, color: Palette.emerald, fontSize: 9)
            drawText(d.0, at: NSPoint(x: dx + 46, y: dy + 1), size: 12.5, weight: .semibold)
            drawText(d.1, at: NSPoint(x: dx + 276, y: dy + 2), size: 11, color: Palette.textSecondary)
        }

        // Live Smart Agent + Model Auto-Router Preview
        fillRounded(NSRect(x: left, y: 552, width: 1206, height: 274), radius: 12, color: Palette.surfaceAlt, stroke: Palette.border)
        drawText("Live Smart Agent & Model Auto-Router Preview", at: NSPoint(x: left + 18, y: 570), size: 15, weight: .semibold)
        fillRounded(NSRect(x: left + 18, y: 604, width: 1170, height: 38), radius: 8, color: Palette.surface, stroke: Palette.cyan.withAlphaComponent(0.4))
        drawText("deploy/k8s/deployment.yaml, internal/auth/okta_sso.go", at: NSPoint(x: left + 32, y: 615), size: 12.5, weight: .medium, color: Palette.cyan, mono: true)

        let routed: [(String, Bool)] = [
            ("Kubernetes", true), ("Security", true), ("Correctness", true),
            ("Blast Radius", true), ("Logic & Contract", true), ("Intent", true),
            ("Reliability", true), ("Architecture", false), ("Requirements", false), ("Testing", false)
        ]
        var rx: CGFloat = left + 18
        var ry: CGFloat = 660
        for item in routed {
            let label = "\(item.0) · \(item.1 ? "DEEP" : "STD")"
            let color = item.1 ? Palette.purple : Palette.textSecondary
            let w = drawPill(label, x: rx, y: ry, color: color, bgAlpha: item.1 ? 0.18 : 0.10, fontSize: 11)
            rx += w + 10
            if rx > left + 1060 { rx = left + 18; ry += 36 }
        }
        drawText("↳ Kubernetes manifest or workload detected  ·  Authentication / access-control surface modified", at: NSPoint(x: left + 22, y: 748), size: 11.5, color: Palette.textSecondary)
        drawText("↳ Repository context injected: languages, CODEOWNERS, churn hotspots, and AGENTS.md conventions", at: NSPoint(x: left + 22, y: 772), size: 11.5, color: Palette.emerald)
        drawText("↳ Model auto-routing: 7 deep-tier specialist(s), 3 standard-tier specialist(s)", at: NSPoint(x: left + 22, y: 796), size: 11.5, color: Palette.purple)
        return true
    }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
}

if CommandLine.arguments.contains("--settings-only") {
    try savePNG(renderRuntimeSettings(), to: outDir.appendingPathComponent("screen-runtime-settings.png"))
    try savePNG(renderAutoDetectors(), to: outDir.appendingPathComponent("screen-auto-detectors.png"))
    exit(0)
}

// 1. Write five crisp 1440x900 PNG illustrations
let s1 = renderMergeRadar(phase: 0.35)
let s2 = renderDiffAndEvidence()
let s3 = renderAgentStudio()
let s4 = renderIntegrations()

try savePNG(s1, to: outDir.appendingPathComponent("screen-merge-radar.png"))
try savePNG(s2, to: outDir.appendingPathComponent("screen-diff-evidence.png"))
try savePNG(s3, to: outDir.appendingPathComponent("screen-agent-studio.png"))
try savePNG(s4, to: outDir.appendingPathComponent("screen-github-oauth.png"))
try savePNG(renderRuntimeSettings(), to: outDir.appendingPathComponent("screen-runtime-settings.png"))
try savePNG(renderAutoDetectors(), to: outDir.appendingPathComponent("screen-auto-detectors.png"))

// 2. Write smooth animated GIF walkthrough (960x600 for crisp fast loading on GitHub & Reddit!)
let gifURL = outDir.appendingPathComponent("acrev-demo.gif")
let frames: [(CGImage, Double)] = [
    (renderMergeRadar(phase: 0.12), 0.45),
    (renderMergeRadar(phase: 0.36), 0.45),
    (renderMergeRadar(phase: 0.62), 0.45),
    (renderMergeRadar(phase: 0.88), 0.65),
    (s2, 2.2),
    (s3, 2.2),
    (s4, 2.2),
]

guard let dest = CGImageDestinationCreateWithURL(gifURL as CFURL, UTType.gif.identifier as CFString, frames.count, nil) else {
    fatalError("Failed to create GIF destination")
}
let gifProps: [CFString: Any] = [
    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
]
CGImageDestinationSetProperties(dest, gifProps as CFDictionary)

for (frame, delay) in frames {
    let scaled = resizeCGImage(frame, width: 960, height: 600)
    let frameProps: [CFString: Any] = [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]
    ]
    CGImageDestinationAddImage(dest, scaled, frameProps as CFDictionary)
}
guard CGImageDestinationFinalize(dest) else {
    fatalError("Failed to finalize animated GIF")
}
let gifSize = (try? FileManager.default.attributesOfItem(atPath: gifURL.path)[.size] as? Int) ?? 0
print("Wrote \(gifURL.path) (\(gifSize) bytes, \(frames.count) frames)")
