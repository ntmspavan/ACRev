import AppKit
import ACRevIPC
import SwiftUI

enum ReviewDetailTab: String, CaseIterable, Identifiable {
    case findings = "Findings & Evidence"
    case fullDiff = "Full Diff (4-Col)"
    case reviewerResults = "Reviewer Results"
    case requirements = "Requirements"
    case publication = "Comments"

    public var id: String { rawValue }
}

struct ReviewsWorkspaceView: View {
    @Bindable var store: AppStore
    @State private var detailTab: ReviewDetailTab = .findings

    var body: some View {
        HSplitView {
            queuePane
                .frame(minWidth: 270, idealWidth: 310, maxWidth: 380, maxHeight: .infinity, alignment: .top)
            detailPane
                .frame(minWidth: 520, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Reviews")
        .toolbar {
            ToolbarItemGroup {
                if detailTab == .fullDiff {
                    Picker("View", selection: $store.diffSideBySide) {
                        Text("Side-by-Side").tag(true)
                        Text("Unified").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                }
                Button {
                    store.inspectorVisible.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
            }
        }
        .inspector(isPresented: $store.inspectorVisible) {
            inspectorContent
                .inspectorColumnWidth(min: 260, ideal: 310, max: 400)
        }
    }

    // MARK: - Left Queue List

    private var queuePane: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text("Status").font(.caption2).foregroundStyle(.secondary)
                    Picker("Status", selection: $store.queueFilter) {
                        ForEach(ReviewQueueFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                // Dynamic Time Window + Sort Controls
                HStack(spacing: 6) {
                    Picker("Time", selection: $store.reviewTimeWindow) {
                        ForEach(ReviewTimeWindow.allCases) { w in
                            Text(w.rawValue).tag(w)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()

                    Picker("Sort", selection: $store.reviewSortOrder) {
                        ForEach(ReviewSortOrder.allCases) { s in
                            Text(s.rawValue).tag(s)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                }

                // Dynamic Repo + User/Author Filters
                HStack(spacing: 6) {
                    Picker("Repo", selection: $store.selectedRepoFilter) {
                        Text("All Repos").tag("")
                        ForEach(store.availableReviewRepos, id: \.self) { repo in
                            Text(repo).tag(repo)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()

                    Picker("Author", selection: $store.selectedAuthorFilter) {
                        Text("All Users").tag("")
                        ForEach(store.availableReviewAuthors, id: \.self) { author in
                            Text("@\(author)").tag(author)
                        }
                    }
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    .labelsHidden()
                }

                HStack {
                    Toggle("Group by Repo", isOn: $store.groupQueueByRepo)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.caption2)
                    Spacer()
                    if !store.selectedRepoFilter.isEmpty || !store.selectedAuthorFilter.isEmpty || store.reviewTimeWindow != .all || store.queueFilter != .all {
                        Button("Reset") {
                            store.queueFilter = .all
                            store.reviewTimeWindow = .all
                            store.selectedRepoFilter = ""
                            store.selectedAuthorFilter = ""
                        }
                        .buttonStyle(.borderless)
                        .font(.caption2)
                        .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(10)

            Divider()

            if store.filteredJobs.isEmpty {
                ContentUnavailableView(
                    "No Matching Reviews",
                    systemImage: "magnifyingglass",
                    description: Text("Try clearing filters, dispatching a PR/MR, or connecting GitHub.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if store.groupQueueByRepo {
                let grouped = Dictionary(grouping: store.filteredJobs, by: { $0.pr.repoName })
                let keys = grouped.keys.sorted()
                List(selection: Binding(
                    get: { store.selectedJobID },
                    set: { id in if let id { Task { await store.selectJob(id) } } }
                )) {
                    ForEach(keys, id: \.self) { repoName in
                        Section(repoName) {
                            ForEach(grouped[repoName] ?? []) { job in
                                queueJobRow(job)
                            }
                        }
                    }
                }
                .listStyle(.inset)
            } else {
                List(store.filteredJobs, selection: Binding(
                    get: { store.selectedJobID },
                    set: { id in
                        if let id { Task { await store.selectJob(id) } }
                    }
                )) { job in
                    queueJobRow(job)
                }
                .listStyle(.inset)
            }
        }
    }

    private func displayedGate(for job: ReviewJob) -> String {
        if store.isDemoMode { return "SIMULATED" }
        if job.status == .failed { return "FAILED" }
        if job.status == .partialFailure { return "INCOMPLETE" }
        if job.status == .cancelled || job.status == .stale { return job.status.rawValue.uppercased() }
        if !job.status.isActive && job.findingsCount == 0 && !job.hasValidatedReview { return "UNVALIDATED" }
        return job.gateStatus ?? (job.status.isActive ? "ANALYZING" : "UNKNOWN")
    }

    @ViewBuilder
    private func reviewCoverage(for job: ReviewJob) -> some View {
        if store.isDemoMode || job.gateStatus == "SIMULATED" {
            Text("Demo data").font(.caption2).foregroundStyle(.secondary)
        } else if !job.status.isActive && !job.agentRuns.contains(where: { $0.reviewChecks != nil }) && job.status != .failed && job.status != .partialFailure {
            Text("Validation details unavailable").font(.caption2).foregroundStyle(.secondary)
        } else if let coverage = job.coverageScore {
            ReviewerCompletionBadge(score: coverage)
                .help("Percentage of selected specialists that completed. This does not measure defect detection.")
        } else {
            Text("Coverage pending").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func queueJobRow(_ job: ReviewJob) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("\(job.pr.repoName)#\(String(job.pr.prNumber))")
                    .font(.caption.weight(.semibold).monospaced())
                    .lineLimit(1)
                Spacer()
                reviewCoverage(for: job)
            }
            Text(job.pr.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(2)
            HStack(spacing: 6) {
                let gate = displayedGate(for: job)
                let gateColor: Color = gate == "BLOCKED" || gate == "FAILED" ? .red : (gate == "ANALYZING" || gate == "NO_FINDINGS" ? .cyan : (gate == "PASS_CLEAN" ? .green : .orange))
                Text(gate.replacingOccurrences(of: "_", with: " "))
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(gateColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(gateColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                Text("\(job.findingsCount) findings")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if !job.pr.author.isEmpty {
                    Text("@\(job.pr.author)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(store.relativeTimeString(from: job.updatedAt))
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(.tertiary)
                if job.status.isActive {
                    LivePulseDot(color: .cyan, size: 5, pulsing: true)
                }
            }
        }
        .padding(.vertical, 4)
        .tag(job.id)
    }

    // MARK: - Right Review Detail

    @ViewBuilder
    private var detailPane: some View {
        if let job = store.selectedJob {
            VStack(alignment: .leading, spacing: 0) {
                // Header & Action Bar
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text("\(job.pr.repoName)#\(String(job.pr.prNumber))")
                                    .font(.headline.monospaced())
                                Text(job.status.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                                Text("• @\(job.pr.author) • \(store.relativeTimeString(from: job.updatedAt))")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(job.pr.title)
                                .font(.title3.weight(.bold))
                            HStack(spacing: 8) {
                                Text("\(job.pr.headBranch) → \(job.pr.baseBranch) • SHA \(job.pr.headSHA.prefix(8)) • Profile: \(job.profileName) • Cost: $\(String(format: "%.3f", job.estimatedCostUSD))")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                if let wt = job.worktreePath {
                                    Text("• Worktree: \(URL(fileURLWithPath: wt).lastPathComponent) (\(ByteCountFormatter.string(fromByteCount: job.worktreeBytes, countStyle: .file)))")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(Color.acrevCyan)
                                }
                            }
                        }
                        Spacer()
                        HStack(spacing: 8) {
                            Button("Copy Markdown") {
                                let md = store.currentFindings.map { "- **[\($0.severity.displayName)]** \($0.title) (`\($0.filePath):\($0.lineNumber)`)" }.joined(separator: "\n")
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(md, forType: .string)
                                store.bannerMessage = "Copied \(store.currentFindings.count) finding(s) as Markdown."
                            }
                            .controlSize(.small)
                            Button("Preview Comments") {
                                Task { await store.publishApprovedFindings(jobID: job.id, dryRun: true) }
                            }
                            .controlSize(.small)
                            Button("Save Approved Locally") {
                                Task { await store.publishApprovedFindings(jobID: job.id, dryRun: false) }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }

                    // Stage Pipeline Strip
                    StagePipelineStrip(status: job.status)

                    if let error = job.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                    }

                    // Router + Adjudicator + Gate/Risk Intelligence Box (inspired by screenshot)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            let gate = displayedGate(for: job)
                            let gateColor: Color = ["BLOCKED", "FAILED", "INCOMPLETE"].contains(gate) ? .red : (gate == "ANALYZING" || gate == "NO_FINDINGS" ? .cyan : .orange)
                            Text("GATE: \(gate)")
                                .font(.caption2.weight(.bold).monospaced())
                                .foregroundStyle(gateColor)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(gateColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                            if let risk = job.riskScore {
                                Text("RISK: \(risk >= 75 ? "HIGH" : (risk >= 40 ? "MEDIUM" : "LOW")) (\(risk))")
                                    .font(.caption2.weight(.bold).monospaced())
                                    .foregroundStyle(risk >= 75 ? .red : .orange)
                            }
                            Spacer()
                            reviewCoverage(for: job)
                        }
                        if let reasons = job.riskReasons, !reasons.isEmpty {
                            Text("Router: \(reasons.joined(separator: " · "))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if let stage = job.activeStage {
                            Text(stage)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(job.status.isActive ? Color.acrevCyan : Color.secondary)
                        }
                        if let adj = job.adjudicatorSummary {
                            Text(adj)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))

                    // Per-Agent Chips with Independent Retry
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(job.agentRuns) { run in
                                HStack(spacing: 6) {
                                    if run.status == .running {
                                        LivePulseDot(color: .cyan, size: 5, pulsing: true)
                                    } else {
                                        Image(systemName: run.role.sfSymbol)
                                            .font(.caption2)
                                    .foregroundStyle(run.status == .failed ? Color.red : (run.status == .succeeded ? Color.green : Color.secondary))
                                    }
                                    Text(run.role.displayName)
                                        .font(.caption2.weight(.semibold))
                                    Text(run.agentKind.shortName)
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                    if run.status == .failed && store.isDemoMode {
                                        Button("Retry") {
                                            Task { await store.retryAgent(jobID: job.id, agentRunID: run.id) }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(run.status == .failed ? Color.red.opacity(0.12) : (run.status == .running ? Color.cyan.opacity(0.12) : Color.secondary.opacity(0.09)), in: Capsule())
                            }
                        }
                    }

                    // Review Detail Sub-Tabs
                    Picker("Section", selection: $detailTab) {
                        ForEach(ReviewDetailTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(14)
                .background(.bar)

                Divider()

                if store.reviewDetailLoading {
                    ProgressView("Loading review…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = store.reviewDetailError {
                    VStack(spacing: 8) {
                        ContentUnavailableView("Could not load review", systemImage: "exclamationmark.triangle", description: Text(error))
                        Button("Try Again") { Task { await store.selectJob(job.id) } }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    switch detailTab {
                    case .findings:
                        findingCardsView
                    case .fullDiff:
                        fullDiffTabView
                    case .reviewerResults:
                        reviewerResultsTab(job: job)
                    case .requirements:
                        requirementsTab(job: job)
                    case .publication:
                        publicationTab(job: job)
                    }
                }
            }
        } else {
            ContentUnavailableView {
                Label("Select a Review", systemImage: "text.badge.checkmark")
            } description: {
                Text("Choose a PR/MR from the queue, dispatch a batch, or connect your personal GitHub.")
            } actions: {
                HStack(spacing: 10) {
                    Button("Dispatch PR / MR (⌘N)") {
                        store.showBatchSheet = true
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Connect GitHub") {
                        store.selectedSection = .integrations
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // Finding Cards with Embedded Dark Syntax Diff Snippet (matching screenshot!)
    private var findingCardsView: some View {
        ScrollView {
            if store.currentFindings.isEmpty {
                if let job = store.selectedJob, job.status.isActive {
                    ContentUnavailableView("Review in progress", systemImage: "clock", description: Text("Findings will appear when the reviewers finish.")).padding(40)
                } else if let job = store.selectedJob, job.hasValidatedReview, job.status == .completed {
                    ContentUnavailableView("No findings reported", systemImage: "doc.text.magnifyingglass", description: Text("All selected specialists completed static checks. Repository tests were not executed.")).padding(40)
                } else if store.isDemoMode {
                    ContentUnavailableView("No demo findings", systemImage: "doc.text").padding(40)
                } else {
                    ContentUnavailableView("Review results unavailable", systemImage: "exclamationmark.triangle", description: Text("Inspect Reviewer Results for errors or missing validation, then rerun the review.")).padding(40)
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(store.currentFindings) { finding in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Text(finding.severity.displayName.uppercased())
                                    .font(.caption2.weight(.bold).monospaced())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(severityColor(finding.severity), in: RoundedRectangle(cornerRadius: 4))
                                Text("\(finding.filePath):\(finding.lineNumber)")
                                    .font(.caption.monospaced().weight(.semibold))
                                if finding.evidence.verifiedInDiff {
                                    Text("LINE MATCHED")
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.green)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                                } else {
                                    Text("UNVERIFIED LINE").font(.caption2.weight(.bold)).foregroundStyle(.orange)
                                }
                                Text("\(Int(finding.confidence * 100))% conf")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Approve") {
                                    Task { await store.updateFindingStatus(finding.id, status: .approved) }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.mini)
                                .disabled(!store.isDemoMode && !finding.evidence.verifiedInDiff)
                                Button("Dismiss") {
                                    Task { await store.updateFindingStatus(finding.id, status: .dismissed) }
                                }
                                .controlSize(.mini)
                            }

                            Text(finding.title)
                                .font(.subheadline.weight(.bold))

                            // Embedded Dark Code Snippet Panel
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(Array(finding.evidence.snippet.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                                    let bg: Color = line.hasPrefix("+") ? Color.green.opacity(0.18) : (line.hasPrefix("-") ? Color.red.opacity(0.18) : Color.clear)
                                    let fg: Color = line.hasPrefix("@@") ? .cyan : .white.opacity(0.92)
                                    Text(line.isEmpty ? " " : line)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(fg)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 1)
                                        .background(bg)
                                }
                            }
                            .padding(.vertical, 8)
                            .background(Color(red: 0.04, green: 0.06, blue: 0.11), in: RoundedRectangle(cornerRadius: 8))

                            Text(finding.summary)
                                .font(.caption)
                                .foregroundStyle(.primary)

                            VStack(alignment: .leading, spacing: 3) {
                                Text("Evidence & Recommendation")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                                Text("• \(finding.evidence.rationale)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("• Fix: \(finding.recommendation)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .padding(14)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                        .onTapGesture {
                            store.selectedFindingID = finding.id
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private var fullDiffTabView: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !store.currentDiffFiles.isEmpty {
                Picker("File", selection: Binding(
                    get: { store.selectedDiffFilePath ?? store.currentDiffFiles.first?.path ?? "" },
                    set: { store.selectedDiffFilePath = $0 }
                )) {
                    ForEach(store.currentDiffFiles) { f in
                        Text("\(f.path) (+\(f.additions) -\(f.deletions))\(f.hasBiDiChars ? " ⚠ BiDi" : "")").tag(f.path)
                    }
                }
                .padding(8)
            }
            if let file = store.selectedDiffFile {
                if file.hasBiDiChars {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.red)
                        Text("BiDi / Trojan Source invisible characters detected and visibly escaped (e.g. [RLO]).")
                            .font(.caption.weight(.medium))
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.12))
                }
                NativeDiffView(diffFile: file, sideBySide: store.diffSideBySide) { findingID in
                    store.selectedFindingID = findingID
                    store.inspectorTab = .findings
                    store.inspectorVisible = true
                }
            } else {
                ContentUnavailableView("No Diff Available", systemImage: "doc.text.magnifyingglass")
            }
        }
    }

    private func reviewerResultsTab(job: ReviewJob) -> some View {
        List(job.agentRuns) { run in
            HStack(spacing: 12) {
                Image(systemName: run.role.sfSymbol).foregroundStyle(Color.accentColor).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(run.role.displayName) — \(run.runtimeLabel ?? run.agentKind.displayName)").font(.subheadline.weight(.semibold))
                    let cost = run.agentKind == .builtInNoShell
                        ? "$\(String(format: "%.3f", run.estimatedCostUSD)) estimated"
                        : "Runtime-managed cost"
                    Text("\(run.inputTokens) in / \(run.outputTokens) out tok • \(run.durationMs) ms • \(cost)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let path = run.worktreePath {
                        Text("Worktree · \(URL(fileURLWithPath: path).lastPathComponent)")
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                    if let err = run.errorMessage {
                        Text(err).font(.caption2).foregroundStyle(.red).textSelection(.enabled)
                    }
                    if let checks = run.reviewChecks, !checks.isEmpty {
                        Text("Static behavior checks · repository tests not executed")
                            .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(Array(checks.enumerated()), id: \.offset) { _, check in
                            VStack(alignment: .leading, spacing: 3) {
                                Label(check.verdict == .matched ? "Matches expectation" : (check.verdict == .mismatch ? "Mismatch" : "Inconclusive"), systemImage: check.verdict == .matched ? "checkmark.circle" : "exclamationmark.triangle")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(check.verdict == .matched ? Color.secondary : (check.verdict == .mismatch ? Color.red : Color.orange))
                                Text("Case: \(check.input)")
                                Text("Expected: \(check.expected)")
                                Text("Observed in source: \(check.actual)")
                            }
                            .font(.caption)
                            .textSelection(.enabled)
                            .padding(.vertical, 3)
                        }
                    } else if run.status == .succeeded && !store.isDemoMode {
                        Text("Validation details were not recorded for this older result. Rerun to inspect checks.")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Text(run.status.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(run.status == .failed ? Color.red : (run.status == .running ? Color.cyan : (run.status == .succeeded ? Color.green : Color.secondary)))
                if run.status == .failed && store.isDemoMode {
                    Button("Retry") {
                        Task { await store.retryAgent(jobID: job.id, agentRunID: run.id) }
                    }
                    .controlSize(.small)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func requirementsTab(job: ReviewJob) -> some View {
        ScrollView {
            if job.ticketContexts.isEmpty {
                ContentUnavailableView("No Linked Tickets", systemImage: "checklist", description: Text("Connect Jira or Linear in Integrations to map acceptance criteria to diff evidence."))
                    .padding(40)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(job.ticketContexts) { tkt in
                        GroupBox("\(tkt.key) — \(tkt.status)") {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(tkt.title).font(.headline)
                                ForEach(tkt.acceptanceCriteria, id: \.self) { ac in
                                    Label(ac, systemImage: "checkmark.circle")
                                        .font(.caption)
                                }
                            }
                            .padding(6)
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private func publicationTab(job: ReviewJob) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                GroupBox("Review comments on this Mac") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Preview open and approved comments. Save approved comments locally and copy them to GitHub yourself. ACRev does not post them.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("Preview Comments") {
                                Task { await store.publishApprovedFindings(jobID: job.id, dryRun: true) }
                            }
                            Button("Save Approved Locally") {
                                Task { await store.publishApprovedFindings(jobID: job.id, dryRun: false) }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(6)
                }
                if let preview = store.lastPublishPreview, preview.jobID == job.id {
                    GroupBox("Sanitized Comment Preview (\(preview.publishedCount) item(s))") {
                        ForEach(Array(preview.sanitizedPreviews.enumerated()), id: \.offset) { _, body in
                            Text(body)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private var inspectorContent: some View {
        VStack(spacing: 0) {
            Picker("Inspector", selection: $store.inspectorTab) {
                ForEach(InspectorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(10)
            Divider()
            switch store.inspectorTab {
            case .findings:
                List(store.currentFindings, selection: $store.selectedFindingID) { f in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(f.severity.displayName.uppercased()).font(.caption2.weight(.bold)).foregroundStyle(severityColor(f.severity))
                        Text(f.title).font(.caption.weight(.semibold))
                        Text("\(f.filePath):\(f.lineNumber)").font(.caption2.monospaced()).foregroundStyle(.secondary)
                    }
                    .tag(f.id)
                }
            case .evidence:
                ScrollView {
                    if let f = store.selectedFinding {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(f.title).font(.headline)
                            Text(f.evidence.rationale).font(.caption)
                            Text(f.recommendation).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(12)
                    }
                }
            case .requirements:
                if let job = store.selectedJob {
                    requirementsTab(job: job)
                }
            }
        }
    }

    private func severityColor(_ s: FindingSeverity) -> Color {
        switch s {
        case .critical: .red
        case .high: .orange
        case .medium: .yellow
        case .low: .blue
        case .info: .secondary
        }
    }
}
