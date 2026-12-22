import ACRevIPC
import SwiftUI

/// Flagship Command Center inspired by the user's reference screenshots, reimagined cleanly
/// for open-source BYOA/BYOM/BYOG ACRev with zero corporate names or mock leaks.
struct CommandCenterView: View {
    @Bindable var store: AppStore
    @Environment(\.openSettings) private var openSettings

    private var activeRoles: Set<SpecialistRole> {
        Set(store.liveRunningAgentEntries.map { $0.run.role })
    }
    private var failedRoles: Set<SpecialistRole> {
        var roles = Set<SpecialistRole>()
        for job in store.jobs {
            for run in job.agentRuns where run.status == .failed { roles.insert(run.role) }
        }
        return roles
    }
    private var findingRoles: Set<SpecialistRole> {
        var roles = Set<SpecialistRole>()
        for job in store.jobs where job.findingsCount > 0 {
            for run in job.agentRuns where run.status == .succeeded { roles.insert(run.role) }
        }
        return roles
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroBanner

                LivePipelineRailView(
                    repoCount: store.repositories.count,
                    inFlightCount: store.inFlightJobs.count,
                    activeAgentsCount: store.liveRunningAgentEntries.count,
                    activeRoles: activeRoles,
                    findingsCount: store.jobs.reduce(0) { $0 + $1.findingsCount },
                    awaitingCount: store.attentionJobs.count,
                    readyCount: store.readyCleanJobs.count
                ) { stage in
                    switch stage {
                    case "context":
                        store.selectedSection = .repositories
                    case "swarm":
                        store.queueFilter = .active
                        store.selectedSection = .reviews
                    case "judge", "approval":
                        store.queueFilter = .awaitingApproval
                        store.selectedSection = .reviews
                    case "shipped":
                        store.queueFilter = .history
                        store.selectedSection = .reviews
                    default:
                        store.selectedSection = .reviews
                    }
                }

                if !store.liveRunningAgentEntries.isEmpty {
                    liveAgentsPanel
                }

                triageBoard

                repoCoverageStrip

                specialistTelemetryGrid
            }
            .padding(20)
        }
        .navigationTitle("Merge Radar")
        .toolbar {
            ToolbarItemGroup {
                if store.isDemoMode {
                    Label("Offline Demo", systemImage: "wifi.slash")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.12), in: Capsule())
                }
                Button {
                    openSettings()
                } label: {
                    Label("Runtimes & Detectors", systemImage: "slider.horizontal.3")
                }
                Button {
                    store.showOnboarding = true
                } label: {
                    Label("Setup", systemImage: "sparkles")
                }
                Button {
                    store.showBatchSheet = true
                } label: {
                    Label("Dispatch", systemImage: "plus")
                }
                .keyboardShortcut("n", modifiers: .command)
            }
        }
    }

    // MARK: - Dark Obsidian Hero Banner + Rotating Swarm Globe

    private var heroBanner: some View {
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    LivePulseDot(color: store.serviceStatus.running ? .green : .red, size: 7, pulsing: store.serviceStatus.running)
                    Text("\(store.settings.workspaceName.uppercased()) · MODE: \(store.settings.reviewPurpose.shortBadge) · RUNTIME: \(store.settings.reviewAgentKind.shortName.uppercased())")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.40, green: 0.94, blue: 0.72))
                    if !store.liveRunningAgentEntries.isEmpty {
                        Text("• \(store.liveRunningAgentEntries.count) AGENTS LIVE")
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(.cyan)
                    }
                }

                HStack(spacing: 12) {
                    ACRevEmblem(size: 36)
                    ACRevWordmarkText(size: 28, primaryColor: .white, suffix: " Merge Radar")
                }

                Text("Context Engine → Review Planner → Specialist Reviewers → Evidence Validator & Judge → Human Approval.")
                    .font(.subheadline)
                    .foregroundStyle(Color.white.opacity(0.72))
                    .lineLimit(2)

                // 5 Compact KPI Tiles matching screenshot visual rhythm
                HStack(spacing: 10) {
                    heroKPI(label: "ATTENTION", value: "\(store.attentionJobs.count)", tint: .orange)
                    heroKPI(label: "NO FINDINGS", value: "\(store.readyCleanJobs.count)", tint: Color(red: 0.30, green: 0.92, blue: 0.66))
                    heroKPI(label: "IN FLIGHT", value: "\(store.inFlightJobs.count)", tint: .cyan)
                    heroKPI(label: "REVIEW COMPLETION", value: store.averageCoverageScore.map { "\($0)%" } ?? "—", tint: Color(red: 0.45, green: 0.78, blue: 1.0))
                    heroKPI(label: "FLEET SPEND", value: String(format: "$%.2f", store.totalFleetSpendUSD), tint: .white)
                }

                // Crisp Action Pill CTAs
                HStack(spacing: 10) {
                    Button {
                        store.showBatchSheet = true
                    } label: {
                        Label("Dispatch PRs / MRs", systemImage: "paperplane.fill")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.14, green: 0.56, blue: 0.98))

                    Button {
                        Task { await store.pasteClipboardAndRun() }
                    } label: {
                        Label("Paste Clipboard & Run", systemImage: "doc.on.clipboard")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)

                    Button {
                        store.selectedSection = .reviews
                        store.queueFilter = .history
                        if let job = store.readyCleanJobs.first {
                            Task { await store.selectJob(job.id) }
                        }
                    } label: {
                        Label("View completed reviews", systemImage: "checklist")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(red: 0.12, green: 0.68, blue: 0.44))
                    .disabled(store.readyCleanJobs.isEmpty)

                    if let ghUser = store.connectedGitHubUser {
                        Button {
                            store.selectedSection = .repositories
                        } label: {
                            Label("@\(ghUser.login) · \(store.githubRepos.count) repos", systemImage: "checkmark.circle.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(Color(red: 0.30, green: 0.92, blue: 0.66))
                    } else {
                        Button {
                            store.selectedSection = .integrations
                        } label: {
                            Label("Connect GitHub", systemImage: "person.badge.key.fill")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(Color.acrevCyan)
                    }
                }
            }

            Spacer(minLength: 12)

            ACRevMergeRadarView(
                activeRoles: activeRoles,
                failedRoles: failedRoles,
                hasFindingsRoles: findingRoles
            )
        }
        .padding(24)
        .heroBannerStyle()
    }

    private func heroKPI(label: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.white.opacity(0.55))
            Text(value)
                .font(.system(size: 16, weight: .bold).monospacedDigit())
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
    }

    // MARK: - Live Currently Running Agents Fleet

    private var liveAgentsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                LivePulseDot(color: .cyan, size: 7, pulsing: true)
                Text("Currently Running Agents (\(store.liveRunningAgentEntries.count))")
                    .font(.headline)
                Spacer()
                Text("Isolated worktrees · decisions saved locally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                ForEach(store.liveRunningAgentEntries, id: \.run.id) { entry in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: entry.run.role.sfSymbol)
                                .foregroundStyle(.cyan)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("\(entry.run.role.displayName) Reviewer")
                                    .font(.subheadline.weight(.semibold))
                                Text("\(entry.job.pr.repoName)#\(String(entry.job.pr.prNumber))")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(entry.run.agentKind.shortName)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.cyan)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.cyan.opacity(0.14), in: Capsule())
                        }

                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(.cyan)

                        HStack {
                            Text(entry.job.activeStage ?? "Analyzing diff...")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(entry.run.inputTokens) tok · $\(String(format: "%.3f", entry.run.estimatedCostUSD))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.cyan.opacity(0.28), lineWidth: 1))
                    .onTapGesture {
                        Task { await store.openReviewInDetail(entry.job.id) }
                    }
                }
            }
        }
    }

    // MARK: - 3-Column Actionable Triage Board

    private var triageBoard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Actionable Triage Board")
                    .font(.headline)
                Spacer()
                Button("Open Full Queue →") {
                    store.selectedSection = .reviews
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            HStack(alignment: .top, spacing: 14) {
                triageColumn(
                    title: "Needs Attention",
                    subtitle: "Findings or failed runs",
                    symbol: "exclamationmark.triangle.fill",
                    tint: .orange,
                    jobs: store.attentionJobs
                )
                triageColumn(
                    title: "Review Complete",
                    subtitle: "No findings reported",
                    symbol: "checkmark.seal.fill",
                    tint: .green,
                    jobs: store.readyCleanJobs
                )
                triageColumn(
                    title: "In Flight",
                    subtitle: "Active review worktrees",
                    symbol: "bolt.circle.fill",
                    tint: .cyan,
                    jobs: store.inFlightJobs
                )
            }
        }
    }

    private func triageColumn(title: String, subtitle: String, symbol: String, tint: Color, jobs: [ReviewJob]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(jobs.count)")
                    .font(.caption.weight(.bold).monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(tint.opacity(0.14), in: Capsule())
                    .foregroundStyle(tint)
            }

            if jobs.isEmpty {
                Text("No items in \(title.lowercased()) right now.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .background(Color.secondary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(jobs.prefix(5)) { job in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(job.pr.repoName)#\(String(job.pr.prNumber))")
                                .font(.caption.weight(.semibold).monospaced())
                                .lineLimit(1)
                            Spacer()
                            if store.isDemoMode || job.gateStatus == "SIMULATED" {
                                Text("Demo data").font(.caption2).foregroundStyle(.secondary)
                            } else if let score = job.coverageScore {
                                ReviewerCompletionBadge(score: score)
                            } else {
                                Text("Pending").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Text(job.pr.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            if job.status.isActive {
                                Text("\(job.agentRuns.filter { $0.status == .running }.count) active")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.cyan)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.cyan.opacity(0.12), in: Capsule())
                            } else if job.findingsCount > 0 {
                                Text("\(job.findingsCount) finding(s)")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.orange)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.12), in: Capsule())
                            } else {
                                Text("clean")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.12), in: Capsule())
                            }
                            Spacer()
                            Button("Open") {
                                Task { await store.openReviewInDetail(job.id) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    .padding(10)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }

    // MARK: - Repository Blast-Radius & Guardrail Coverage

    private var repoCoverageStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Repository Blast-Radius & Guardrail Coverage")
                    .font(.headline)
                Spacer()
                Button("Manage Repo Context & Skills →") {
                    store.selectedSection = .repositories
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                ForEach(store.repositories) { repo in
                    let intel = store.repoIntelligenceByID[repo.id]
                    let repoJobs = store.jobs.filter { $0.repoID == repo.id }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(repo.name)
                                .font(.caption.weight(.bold).monospaced())
                                .lineLimit(1)
                            Spacer()
                            if intel?.hasCodeowners == true {
                                Label("CODEOWNERS", systemImage: "person.2")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        HStack {
                            Text("\(repoJobs.count) PR(s) · \(repo.activeWorktrees) worktrees")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(ByteCountFormatter.string(fromByteCount: repo.diskUsageBytes, countStyle: .file))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Label(intel?.hasCodeowners == true ? "Context Ready" : "Needs Profile", systemImage: intel?.hasCodeowners == true ? "checkmark.seal.fill" : "plus.circle")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(intel?.hasCodeowners == true ? .green : .secondary)
                    }
                    .padding(12)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                }
            }
        }
    }

    // MARK: - 12-Specialist Agent Telemetry & Signal Quality Grid

    private var specialistTelemetryGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Specialist Fleet (\(store.reviewers.count) Active · 16 Starters + Custom Agents)")
                        .font(.headline)
                    Text("Starter roles including Kubernetes, Intent, Blast Radius & Logic/Contract Verifier — build unlimited custom agents in Agent Studio.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("+ Build Custom Agent") {
                    store.selectedSection = .agentStudio
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("Open Agent Studio →") {
                    store.selectedSection = .agentStudio
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                ForEach(store.reviewers) { rev in
                    let isRunning = activeRoles.contains(rev.role)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: rev.role.sfSymbol)
                                .foregroundStyle(isRunning ? .cyan : Color.accentColor)
                                .frame(width: 24, height: 24)
                                .background((isRunning ? Color.cyan : Color.accentColor).opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rev.name)
                                    .font(.caption.weight(.bold))
                                    .lineLimit(1)
                                Text("\(rev.isDefaultSwarm ? "DEFAULT REVIEWER" : "OPT-IN") · \(rev.agentKind.shortName.uppercased())")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(isRunning ? .cyan : .secondary)
                            }
                            Spacer()
                            if isRunning {
                                LivePulseDot(color: .cyan, size: 6, pulsing: true)
                            }
                        }

                        Text(rev.description)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)

                        Divider()

                        HStack {
                            miniMetric("RUNS", "\(rev.runsCount)")
                            Spacer()
                            miniMetric("CAUGHT", "\(rev.caughtCount)")
                            Spacer()
                            miniMetric("AVG LAT", "\(rev.avgLatencySec)s")
                            Spacer()
                            miniMetric("SPEND", String(format: "$%.2f", rev.totalSpendUSD))
                        }
                    }
                    .padding(11)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(isRunning ? Color.cyan.opacity(0.45) : Color.primary.opacity(0.06), lineWidth: 1)
                    )
                }
            }
        }
    }

    private func miniMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .bold).monospacedDigit())
        }
    }
}
