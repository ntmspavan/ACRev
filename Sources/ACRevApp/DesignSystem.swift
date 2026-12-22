import ACRevIPC
import SwiftUI

// MARK: - ACRev Brand Emblem & Wordmark

extension Color {
    static let acrevCyan = Color(red: 0.0, green: 0.76, blue: 1.0)
    static let acrevObsidian = Color(red: 0.031, green: 0.047, blue: 0.082)
}

@MainActor
private enum ACRevBrandAssets {
    static let iconImage: NSImage? = {
        if let url = Bundle.main.url(forResource: "ACRevIcon", withExtension: "png") {
            return NSImage(contentsOf: url)
        }
        return nil
    }()

    static let wordmarkImage: NSImage? = {
        if let url = Bundle.main.url(forResource: "ACRevWordmark", withExtension: "jpg") {
            return NSImage(contentsOf: url)
        }
        return nil
    }()
}

struct ACRevEmblem: View {
    var size: CGFloat = 44

    var body: some View {
        let cornerR = size * 0.24
        let shape = RoundedRectangle(cornerRadius: cornerR, style: .continuous)

        Group {
            if let nsImage = ACRevBrandAssets.iconImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .scaleEffect(1.03)
            } else {
                ZStack {
                    Color.acrevObsidian
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(Color.acrevCyan)
                }
            }
        }
        .frame(width: size, height: size)
        .background(Color.acrevObsidian)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(Color.acrevCyan.opacity(0.28), lineWidth: max(0.75, size * 0.02))
        )
        .shadow(color: Color.black.opacity(0.32), radius: size * 0.14, y: size * 0.05)
    }
}

struct ACRevWordmarkText: View {
    var size: CGFloat = 20
    var primaryColor: Color = .primary
    var suffix: String? = nil

    var body: some View {
        HStack(spacing: 0) {
            Text("AC")
                .foregroundStyle(primaryColor)
            Text("Rev")
                .foregroundStyle(Color.acrevCyan)
            if let suffix {
                Text(suffix)
                    .foregroundStyle(primaryColor)
            }
        }
        .font(.system(size: size, weight: .bold))
    }
}

struct ACRevWordmarkBanner: View {
    var height: CGFloat = 92

    var body: some View {
        if let nsImage = ACRevBrandAssets.wordmarkImage {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(height: height)
                .accessibilityLabel("ACRev — Agentic Code Review")
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.acrevCyan.opacity(0.20), lineWidth: 1)
                )
        } else {
            HStack(spacing: 12) {
                ACRevEmblem(size: height * 0.6)
                ACRevWordmarkText(size: height * 0.34, primaryColor: .white)
            }
        }
    }
}

// MARK: - Compact Interactive Live Pipeline Rail (Replaces Tall Static Flowchart)

struct LivePipelineRailView: View {
    let repoCount: Int
    let inFlightCount: Int
    let activeAgentsCount: Int
    let activeRoles: Set<SpecialistRole>
    let findingsCount: Int
    let awaitingCount: Int
    let readyCount: Int
    let onSelectStage: (String) -> Void

    var body: some View {
        HStack(spacing: 8) {
            stageCard(
                id: "context",
                step: "01",
                title: "Context & Diff",
                metric: "\(repoCount) repos",
                detail: "Git worktrees · Skills",
                icon: "folder.badge.gearshape",
                tint: .secondary,
                pulsing: false
            )
            chevron
            stageCard(
                id: "swarm",
                step: "02",
                title: "Review plan",
                metric: activeAgentsCount > 0 ? "\(activeAgentsCount) live" : "\(inFlightCount) active",
                detail: activeRoles.isEmpty ? "Risk-adaptive router" : activeRoles.map(\.displayName).sorted().prefix(2).joined(separator: ", "),
                icon: "cpu.fill",
                tint: activeAgentsCount > 0 ? Color.acrevCyan : Color.accentColor,
                pulsing: activeAgentsCount > 0
            )
            chevron
            stageCard(
                id: "judge",
                step: "03",
                title: "Check the diff",
                metric: "\(findingsCount) findings",
                detail: "Inspect cited lines",
                icon: "checkmark.shield.fill",
                tint: findingsCount > 0 ? .purple : .secondary,
                pulsing: false
            )
            chevron
            stageCard(
                id: "approval",
                step: "04",
                title: "Human Approval",
                metric: "\(awaitingCount) waiting",
                detail: "Approve or dismiss",
                icon: "person.badge.shield.checkmark.fill",
                tint: awaitingCount > 0 ? .orange : .secondary,
                pulsing: false
            )
            chevron
            stageCard(
                id: "shipped",
                step: "05",
                title: "Completed",
                metric: "\(readyCount) reviews",
                detail: "No findings reported",
                icon: "paperplane.circle.fill",
                tint: readyCount > 0 ? Color(red: 0.16, green: 0.80, blue: 0.48) : .secondary,
                pulsing: false
            )
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
    }

    private func stageCard(
        id: String,
        step: String,
        title: String,
        metric: String,
        detail: String,
        icon: String,
        tint: Color,
        pulsing: Bool
    ) -> some View {
        Button {
            onSelectStage(id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(step)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Image(systemName: icon)
                        .font(.caption2)
                        .foregroundStyle(tint)
                    Spacer(minLength: 2)
                    if pulsing {
                        LivePulseDot(color: tint, size: 4.5, pulsing: true)
                    }
                    Text(metric)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .foregroundStyle(tint)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(tint.opacity(pulsing ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(tint.opacity(pulsing ? 0.40 : 0.14), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Animated Live Pulse Indicator

struct LivePulseDot: View {
    let color: Color
    var size: CGFloat = 8
    var pulsing: Bool = true
    @State private var animate = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(0.45))
                    .frame(width: size * 2.2, height: size * 2.2)
                    .scaleEffect(animate ? 1.15 : 0.6)
                    .opacity(animate ? 0.0 : 0.85)
                    .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: animate)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear {
            if pulsing { animate = true }
        }
    }
}

// MARK: - ACRev Creative Merge Radar (Original Git-Branch Agent Convergence Visual)

struct ACRevMergeRadarView: View {
    let activeRoles: Set<SpecialistRole>
    let failedRoles: Set<SpecialistRole>
    let hasFindingsRoles: Set<SpecialistRole>

    private let railSpecs: [(role: SpecialistRole, label: String, yRatio: CGFloat, icon: String)] = [
        (.security, "SEC", 0.16, "shield.lefthalf.filled"),
        (.correctness, "COR", 0.31, "checkmark.seal"),
        (.reliability, "REL", 0.46, "bolt.shield"),
        (.concurrency, "CONC", 0.61, "arrow.triangle.branch"),
        (.database, "DB", 0.76, "cylinder.split.1x2"),
        (.testing, "TEST", 0.90, "testtube.2"),
    ]

    var body: some View {
        VStack(spacing: 8) {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let w = size.width
                    let h = size.height
                    let coreCenter = CGPoint(x: w * 0.50, y: h * 0.52)
                    let mergePoint = CGPoint(x: w * 0.87, y: h * 0.52)

                    // Subtle technical micro-grid
                    let gridStep: CGFloat = 18
                    var gx: CGFloat = 6
                    while gx < w {
                        var vline = Path()
                        vline.move(to: CGPoint(x: gx, y: 0))
                        vline.addLine(to: CGPoint(x: gx, y: h))
                        ctx.stroke(vline, with: .color(Color.white.opacity(0.03)), lineWidth: 0.5)
                        gx += gridStep
                    }

                    // Ambient sonar glow behind the Agent Visor Core
                    let coreGlowRect = CGRect(x: coreCenter.x - 58, y: coreCenter.y - 58, width: 116, height: 116)
                    ctx.fill(
                        Path(ellipseIn: coreGlowRect),
                        with: .radialGradient(
                            Gradient(colors: [Color.acrevCyan.opacity(0.24), Color.clear]),
                            center: coreCenter,
                            startRadius: 8,
                            endRadius: 58
                        )
                    )

                    // Expanding subtle radar ring
                    let pulsePhase = CGFloat(t.truncatingRemainder(dividingBy: 2.6) / 2.6)
                    let pulseR = 20 + pulsePhase * 46
                    ctx.stroke(
                        Path(ellipseIn: CGRect(x: coreCenter.x - pulseR, y: coreCenter.y - pulseR, width: pulseR * 2, height: pulseR * 2)),
                        with: .color(Color.acrevCyan.opacity(Double(1 - pulsePhase) * 0.28)),
                        lineWidth: 1.0
                    )

                    // 6 incoming Git feature-branch traces -> Agent Core -> Merge Commit
                    for (idx, spec) in railSpecs.enumerated() {
                        let startPt = CGPoint(x: 10, y: h * spec.yRatio)
                        let ctrl1 = CGPoint(x: w * 0.24, y: startPt.y)
                        let ctrl2 = CGPoint(x: w * 0.30, y: coreCenter.y)

                        var branch = Path()
                        branch.move(to: startPt)
                        branch.addCurve(to: coreCenter, control1: ctrl1, control2: ctrl2)

                        let isFailed = failedRoles.contains(spec.role)
                        let isActive = activeRoles.contains(spec.role)
                        let hasFinding = hasFindingsRoles.contains(spec.role)
                        let color: Color = isFailed ? .red : (isActive ? Color.acrevCyan : (hasFinding ? .orange : Color(red: 0.22, green: 0.90, blue: 0.62)))

                        ctx.stroke(
                            branch,
                            with: .color(color.opacity(isActive ? 0.85 : 0.32)),
                            style: StrokeStyle(lineWidth: isActive ? 1.8 : 1.0, lineCap: .round)
                        )

                        // Source commit dot + specialist label
                        let dotR: CGFloat = isActive ? 4.2 : 3.0
                        ctx.fill(Path(ellipseIn: CGRect(x: startPt.x - dotR, y: startPt.y - dotR, width: dotR * 2, height: dotR * 2)), with: .color(color))
                        ctx.draw(
                            Text(spec.label)
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .foregroundColor(.white.opacity(isActive ? 0.95 : 0.68)),
                            at: CGPoint(x: startPt.x + 22, y: startPt.y - 6)
                        )

                        // Traveling data packet along cubic Bezier curve
                        let speed = isActive ? 0.62 : 0.26
                        let u = CGFloat((t * speed + Double(idx) * 0.17).truncatingRemainder(dividingBy: 1.0))
                        let inv = 1 - u
                        let px = inv * inv * inv * startPt.x + 3 * inv * inv * u * ctrl1.x + 3 * inv * u * u * ctrl2.x + u * u * u * coreCenter.x
                        let py = inv * inv * inv * startPt.y + 3 * inv * inv * u * ctrl1.y + 3 * inv * u * u * ctrl2.y + u * u * u * coreCenter.y
                        let pR: CGFloat = isActive ? 3.2 : 2.1
                        ctx.fill(Path(ellipseIn: CGRect(x: px - pR, y: py - pR, width: pR * 2, height: pR * 2)), with: .color(color.opacity(0.95)))
                    }

                    // Converged main spine: Agent Core -> Emerald Merge Check Diamond
                    var spine = Path()
                    spine.move(to: coreCenter)
                    spine.addLine(to: mergePoint)
                    ctx.stroke(
                        spine,
                        with: .linearGradient(
                            Gradient(colors: [Color.acrevCyan, Color(red: 0.16, green: 0.90, blue: 0.56)]),
                            startPoint: coreCenter,
                            endPoint: mergePoint
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )

                    // Flowing emerald consensus packet on spine
                    let mu = CGFloat((t * 0.55).truncatingRemainder(dividingBy: 1.0))
                    let mx = coreCenter.x + (mergePoint.x - coreCenter.x) * mu
                    ctx.fill(
                        Path(ellipseIn: CGRect(x: mx - 3.2, y: coreCenter.y - 3.2, width: 6.4, height: 6.4)),
                        with: .color(Color(red: 0.22, green: 0.96, blue: 0.64))
                    )

                    // Central Agent Core pill with code brackets "< >"
                    let coreRect = CGRect(x: coreCenter.x - 24, y: coreCenter.y - 20, width: 48, height: 40)
                    let corePath = Path(roundedRect: coreRect, cornerRadius: 12, style: .continuous)
                    ctx.fill(corePath, with: .color(Color(red: 0.05, green: 0.09, blue: 0.16)))
                    ctx.stroke(corePath, with: .color(Color.acrevCyan.opacity(0.85)), lineWidth: 1.5)
                    ctx.draw(
                        Text("⟨✓⟩")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundColor(Color.acrevCyan),
                        at: coreCenter
                    )

                    // Right Verified Merge Commit Diamond
                    let dSize: CGFloat = 15
                    var diamond = Path()
                    diamond.move(to: CGPoint(x: mergePoint.x, y: mergePoint.y - dSize))
                    diamond.addLine(to: CGPoint(x: mergePoint.x + dSize, y: mergePoint.y))
                    diamond.addLine(to: CGPoint(x: mergePoint.x, y: mergePoint.y + dSize))
                    diamond.addLine(to: CGPoint(x: mergePoint.x - dSize, y: mergePoint.y))
                    diamond.closeSubpath()
                    ctx.fill(diamond, with: .color(Color(red: 0.10, green: 0.80, blue: 0.46).opacity(0.24)))
                    ctx.stroke(diamond, with: .color(Color(red: 0.22, green: 0.94, blue: 0.62)), lineWidth: 1.6)
                    ctx.draw(
                        Text("MERGE")
                            .font(.system(size: 7, weight: .bold, design: .monospaced))
                            .foregroundColor(Color(red: 0.45, green: 0.98, blue: 0.72)),
                        at: CGPoint(x: mergePoint.x, y: mergePoint.y + dSize + 10)
                    )
                    ctx.draw(
                        Text("✓")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(Color(red: 0.35, green: 0.98, blue: 0.68)),
                        at: mergePoint
                    )
                }
            }
            .frame(width: 248, height: 156)
            .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.acrevCyan.opacity(0.18), lineWidth: 1))

            HStack(spacing: 10) {
                legendDot("Clean", Color(red: 0.22, green: 0.90, blue: 0.62))
                legendDot("Findings", .orange)
                legendDot("Failed", .red)
                legendDot("Active", Color.acrevCyan)
            }
            .font(.system(size: 9.5, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.75))
        }
    }

    private func legendDot(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
        }
    }
}

// MARK: - Selected reviewer completion

struct ReviewerCompletionBadge: View {
    let score: Int

    var body: some View {
        let tint: Color = score == 100 ? .green : .orange
        Text("\(score)% done")
            .font(.caption2.weight(.bold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

// MARK: - Stage Pipeline Strip

struct StagePipelineStrip: View {
    let status: ReviewStatus
    private let stages = ["Fetch", "Worktree", "Context", "AI Review", "Filter", "Ready"]

    private var completedIndex: Int {
        switch status {
        case .queued: 0
        case .preparing: 1
        case .running: 3
        case .awaitingApproval, .completed, .published: stages.count
        case .failed, .partialFailure, .cancelled, .stale: 0
        }
    }

    var body: some View {
        if [.failed, .partialFailure, .cancelled, .stale].contains(status) {
            Label(status.displayName, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(status == .failed || status == .partialFailure ? Color.red : Color.orange)
        } else {
            HStack(spacing: 6) {
                ForEach(Array(stages.enumerated()), id: \.offset) { idx, name in
                    HStack(spacing: 4) {
                        Image(systemName: idx < completedIndex ? "checkmark.circle.fill" : (idx == completedIndex && status.isActive ? "circle.dotted" : "circle.fill"))
                            .font(.system(size: 10))
                            .foregroundStyle(idx <= completedIndex ? (status.isActive && idx == completedIndex ? Color.blue : Color.green) : Color.secondary.opacity(0.4))
                        Text(name)
                            .font(.caption2.weight(idx <= completedIndex ? .semibold : .regular))
                            .foregroundStyle(idx <= completedIndex ? .primary : .secondary)
                    }
                    if idx < stages.count - 1 {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 8))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }
}

// MARK: - Hero Obsidian Surface

struct HeroBannerStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.07, blue: 0.14),
                        Color(red: 0.06, green: 0.11, blue: 0.21),
                        Color(red: 0.04, green: 0.08, blue: 0.16),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.22), radius: 14, y: 6)
    }
}

extension View {
    func heroBannerStyle() -> some View {
        modifier(HeroBannerStyle())
    }
}
