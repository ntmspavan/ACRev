import AppKit
import Foundation
import ACRevCore
import ACRevIPC
import ServiceManagement
import SwiftUI

public enum SidebarSection: String, CaseIterable, Identifiable, Sendable {
    case commandCenter = "Merge Radar"
    case reviews = "Reviews"
    case repositories = "Repositories"
    case agentStudio = "Agent Studio"
    case integrations = "Integrations"
    case statsAndAudit = "Stats & Audit"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .commandCenter: "dot.radiowaves.left.and.right"
        case .reviews: "text.badge.checkmark"
        case .repositories: "folder.badge.gearshape"
        case .agentStudio: "cpu.fill"
        case .integrations: "link.badge.plus"
        case .statsAndAudit: "chart.bar.xaxis"
        }
    }
}

public enum ReviewQueueFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case active = "Active"
    case awaitingApproval = "Attention"
    case history = "Done"
    case failed = "Failed"

    public var id: String { rawValue }
}

public enum ReviewSortOrder: String, CaseIterable, Identifiable {
    case newestFirst = "Newest"
    case oldestFirst = "Oldest"
    case mostFindings = "Most Findings"
    case highestRisk = "Highest Risk"

    public var id: String { rawValue }
}

public enum ReviewTimeWindow: String, CaseIterable, Identifiable {
    case all = "Any Time"
    case last10Min = "10m ago"
    case lastHour = "1h ago"
    case last24Hours = "24h ago"
    case last7Days = "7d ago"

    public var id: String { rawValue }

    public var seconds: TimeInterval? {
        switch self {
        case .all: nil
        case .last10Min: 600
        case .lastHour: 3600
        case .last24Hours: 86_400
        case .last7Days: 604_800
        }
    }
}

public enum InspectorTab: String, CaseIterable, Identifiable {
    case findings = "Findings"
    case evidence = "Evidence"
    case requirements = "Tickets"

    public var id: String { rawValue }
}

/// Background coalescing event client keeps `@MainActor` responsive during parallel batch reviews.
public actor EventCoalescer {
    private var lastSeq: Int64 = 0

    public func poll(using client: UnixDomainSocketClient) async -> [ReviewEvent] {
        guard let events: [ReviewEvent] = try? await client.call(
            method: RPCProtocol.Method.jobsEvents,
            params: EventsSinceParam(sinceSeq: lastSeq)
        ) else {
            return []
        }
        if let maxSeq = events.map(\.eventSeq).max() {
            lastSeq = max(lastSeq, maxSeq)
        }
        return events
    }
}

@MainActor
@Observable
public final class AppStore {
    public var selectedSection: SidebarSection = .commandCenter
    public var columnVisibility: NavigationSplitViewVisibility = .all
    public var queueFilter: ReviewQueueFilter = .all
    public var reviewSortOrder: ReviewSortOrder = .newestFirst
    public var reviewTimeWindow: ReviewTimeWindow = .all
    public var selectedRepoFilter: String = ""
    public var selectedAuthorFilter: String = ""
    public var groupQueueByRepo: Bool = false
    public var searchQuery: String = ""
    public var inspectorVisible: Bool = true
    public var inspectorTab: InspectorTab = .findings

    public var showOnboarding: Bool = false
    public var forceOnboardingOnStart: Bool = false
    public var showBatchSheet: Bool = false
    public var tourActive: Bool = false
    public var tourStepIndex: Int = 0
    public var bannerMessage: String?

    public var isDemoMode: Bool = false
    public var isConnected: Bool = false
    public var serviceStatus: ServiceStatus = ServiceStatus(running: false, paused: false)
    public var jobs: [ReviewJob] = []
    public var selectedJobID: String?
    public var selectedDiffFilePath: String?
    public var selectedFindingID: String?
    public var diffSideBySide: Bool = true

    public var currentFindings: [Finding] = []
    public var currentDiffFiles: [DiffFile] = []
    public var reviewDetailError: String?
    public var reviewDetailLoading = false
    public var repositories: [RepositoryRecord] = []
    public var repoIntelligenceByID: [String: RepositoryIntelligence] = [:]
    public var reviewers: [ReviewerProfile] = DemoFixtures.defaultReviewers()
    public var skills: [SkillPack] = []
    public var skillIssues: [String] = []
    public var availableRoles: [SpecialistRole] { skills.filter(\.enabled).map { SpecialistRole(rawValue: $0.id) } }
    public var integrations: [IntegrationConfig] = []
    public var discoveryResults: [DiscoveryCandidate] = []
    public var runtimeTestsInProgress: Set<String> = []
    public var settings: AppSettingsSnapshot = AppSettingsSnapshot()
    public var doctorReport: DoctorReport?
    public var recentEvents: [ReviewEvent] = []
    public var lastPublishPreview: PublishResult?
    public var cliInstallStatus: String?

    // Live Personal GitHub connection state
    public var connectedGitHubUser: GitHubUserProfile?
    public var githubRepos: [GitHubRepoSummary] = []
    public var githubPRsByRepo: [String: [GitHubPullRequestSummary]] = [:]
    public var githubBusy: Bool = false
    public var githubStatusMessage: String?
    public var githubDeviceSession: GitHubDeviceFlowStart?
    public var githubDevicePolling: Bool = false
    private var githubDeviceTask: Task<Void, Never>?

    public var resolvedGitHubClientID: String {
        if let saved = settings.githubOAuthClientID?.trimmingCharacters(in: .whitespacesAndNewlines), !saved.isEmpty {
            return saved
        }
        if let plistVal = Bundle.main.object(forInfoDictionaryKey: "ACRevGitHubClientID") as? String,
           !plistVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return plistVal.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let envVal = (ProcessInfo.processInfo.environment["ACREV_GITHUB_CLIENT_ID"] ?? ProcessInfo.processInfo.environment["REVIEWOPS_GITHUB_CLIENT_ID"]),
           !envVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return envVal.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return ""
    }

    // Per-repo local customization state for Agent Studio
    public var repoBoundRoles: [String: Set<SpecialistRole>] = [
        "repo-payments": [.security, .correctness, .database, .testing, .requirements],
        "repo-exporter": [.security, .concurrency, .reliability, .correctness, .testing],
        "repo-billing": [.security, .correctness, .database, .reliability],
    ]
    public var repoGuardrailsMarkdown: [String: String] = [:]
    public var repoContextMarkdown: [String: String] = [:]
    public var repoSkillMarkdown: [String: String] = [:]
    public var generatedContextByRepo: [String: GeneratedRepoContext] = [:]
    public var localOllamaModels: [String] = []
    public var sharedContextPacks: [SharedContextPack] = [
        SharedContextPack(
            id: "pack-security-baseline",
            name: "Principal Security Baseline",
            description: "Org-wide authN/authZ, secret hygiene, SSRF, and injection rules shared across repositories.",
            markdown: """
            # Shared Context Pack: Principal Security Baseline
            - Never log bearer tokens, cookies, API keys, or raw authorization headers.
            - Validate all external URLs against private/link-local SSRF targets (169.254.169.254).
            - Enforce constant-time signature comparisons for webhooks and HMAC tokens.
            """,
            repoIDs: []
        ),
        SharedContextPack(
            id: "pack-concurrency-reliability",
            name: "Concurrency & Resilience Standards",
            description: "Shared review invariants for async workers, retries, timeouts, and graceful shutdown.",
            markdown: """
            # Shared Context Pack: Concurrency & Resilience
            - Every outbound network/CLI call must specify an explicit timeout and cancellation path.
            - Retries must use bounded exponential backoff + jitter and be idempotent.
            - Clean up child process groups and file descriptors on error paths.
            """,
            repoIDs: []
        ),
    ]

    private var embeddedEngine: EngineServer?
    private var paths: AppPaths
    private var client: UnixDomainSocketClient?
    private let coalescer = EventCoalescer()
    private var pollTask: Task<Void, Never>?

    public init() {
        let args = CommandLine.arguments
        let mode: AppPaths.Mode
        if args.contains("--onboarding") {
            mode = .demo
            self.isDemoMode = true
            self.forceOnboardingOnStart = true
            self.showOnboarding = true
        } else if args.contains("--demo") {
            mode = .demo
            self.isDemoMode = true
        } else if args.contains("--dev") {
            mode = .dev
        } else {
            mode = .standard
        }
        self.paths = AppPaths(mode: mode)
    }

    public var selectedJob: ReviewJob? {
        jobs.first(where: { $0.id == selectedJobID }) ?? jobs.first
    }

    public var selectedFinding: Finding? {
        currentFindings.first(where: { $0.id == selectedFindingID }) ?? currentFindings.first
    }

    public var selectedDiffFile: DiffFile? {
        currentDiffFiles.first(where: { $0.path == selectedDiffFilePath }) ?? currentDiffFiles.first
    }

    public var attentionJobs: [ReviewJob] {
        jobs.filter { $0.status == .awaitingApproval || $0.status == .failed || $0.status == .partialFailure }
    }

    public var readyCleanJobs: [ReviewJob] {
        jobs.filter { ($0.status == .completed || $0.status == .published) && $0.findingsCount == 0 && (isDemoMode || $0.hasValidatedReview) }
    }

    public var inFlightJobs: [ReviewJob] {
        jobs.filter { $0.status.isActive }
    }

    public var liveRunningAgentEntries: [(job: ReviewJob, run: AgentRun)] {
        var entries: [(ReviewJob, AgentRun)] = []
        for job in jobs {
            for run in job.agentRuns where run.status == .running {
                entries.append((job, run))
            }
        }
        return entries
    }

    public var averageCoverageScore: Int? {
        guard !isDemoMode else { return nil }
        let scores = jobs.filter { !$0.status.isActive && $0.gateStatus != "SIMULATED" }.compactMap(\.coverageScore)
        guard !scores.isEmpty else { return nil }
        return scores.reduce(0, +) / scores.count
    }

    public var totalFleetSpendUSD: Double {
        let reviewerSpend = reviewers.reduce(0) { $0 + $1.totalSpendUSD }
        return reviewerSpend > 0 ? reviewerSpend : jobs.reduce(0) { $0 + $1.estimatedCostUSD }
    }

    public var availableReviewRepos: [String] {
        Array(Set(jobs.map(\.pr.repoName))).sorted()
    }

    public var availableReviewAuthors: [String] {
        Array(Set(jobs.map(\.pr.author).filter { !$0.isEmpty })).sorted()
    }

    public func relativeTimeString(from date: Date) -> String {
        let elapsed = max(0, Date().timeIntervalSince(date))
        if elapsed < 60 { return "just now" }
        if elapsed < 3600 { return "\(Int(elapsed / 60))m ago" }
        if elapsed < 86_400 { return "\(Int(elapsed / 3600))h ago" }
        return "\(Int(elapsed / 86_400))d ago"
    }

    public var filteredJobs: [ReviewJob] {
        let now = Date()
        let filtered = jobs.filter { job in
            let matchesFilter: Bool
            switch queueFilter {
            case .all: matchesFilter = true
            case .active: matchesFilter = job.status.isActive
            case .awaitingApproval: matchesFilter = job.status == .awaitingApproval
            case .history: matchesFilter = job.status == .completed || job.status == .published
            case .failed: matchesFilter = job.status == .failed || job.status == .partialFailure
            }
            guard matchesFilter else { return false }

            if let windowSec = reviewTimeWindow.seconds {
                guard now.timeIntervalSince(job.updatedAt) <= windowSec else { return false }
            }
            if !selectedRepoFilter.isEmpty && job.pr.repoName != selectedRepoFilter {
                return false
            }
            if !selectedAuthorFilter.isEmpty && job.pr.author != selectedAuthorFilter {
                return false
            }

            let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !q.isEmpty else { return true }
            return job.pr.title.lowercased().contains(q)
                || job.pr.repoName.lowercased().contains(q)
                || job.pr.author.lowercased().contains(q)
                || String(job.pr.prNumber).contains(q)
        }

        switch reviewSortOrder {
        case .newestFirst:
            return filtered.sorted { $0.updatedAt > $1.updatedAt }
        case .oldestFirst:
            return filtered.sorted { $0.updatedAt < $1.updatedAt }
        case .mostFindings:
            return filtered.sorted { ($0.findingsCount, $0.updatedAt) > ($1.findingsCount, $1.updatedAt) }
        case .highestRisk:
            return filtered.sorted { ($0.riskScore ?? 0, $0.updatedAt) > ($1.riskScore ?? 0, $1.updatedAt) }
        }
    }

    public func start() async {
        await connectOrStartLocalEngine()
        await refreshAll()
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--review-job"),
           let jobID = arguments.dropFirst(index + 1).first,
           jobs.contains(where: { $0.id == jobID }) {
            await openReviewInDetail(jobID)
        } else if forceOnboardingOnStart || (!settings.onboardingCompleted && !isDemoMode && integrations.isEmpty) {
            showOnboarding = true
        }
        startPolling()
    }

    public func launchDemoWorkspace(withTour: Bool = false) async {
        pollTask?.cancel()
        isDemoMode = true
        paths = AppPaths(mode: .demo)
        embeddedEngine = nil
        await connectOrStartLocalEngine()
        await refreshAll()
        if let first = jobs.first {
            await selectJob(first.id)
        }
        showOnboarding = false
        selectedSection = .commandCenter
        if withTour {
            tourStepIndex = 0
            tourActive = true
        }
        startPolling()
    }

    public func completeOnboarding(startTour: Bool = false) async {
        settings.onboardingCompleted = true
        await saveSettings()
        showOnboarding = false
        selectedSection = .commandCenter
        if startTour {
            tourStepIndex = 0
            tourActive = true
        }
    }

    public func installCLISymlink() {
        let fm = FileManager.default
        let binDir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".local/bin", isDirectory: true)
        let target = binDir.appendingPathComponent("acrev")
        let bundledCLI = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/acrev")
        guard fm.fileExists(atPath: bundledCLI.path) else {
            cliInstallStatus = "Packaged CLI binary not found (run from ACRev.app bundle)."
            return
        }
        do {
            try fm.createDirectory(at: binDir, withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) {
                try fm.removeItem(at: target)
            }
            try fm.createSymbolicLink(at: target, withDestinationURL: bundledCLI)
            cliInstallStatus = "Installed symlink: ~/.local/bin/acrev"
        } catch {
            cliInstallStatus = "Install failed: \(error.localizedDescription)"
        }
    }

    public func pasteClipboardAndRun() async {
        guard let raw = NSPasteboard.general.string(forType: .string) else {
            bannerMessage = "Clipboard does not contain PR/MR URLs."
            return
        }
        let urls = raw.split(whereSeparator: { $0.isNewline || $0.isWhitespace })
            .map(String.init)
            .filter { $0.contains("http://") || $0.contains("https://") }
        if urls.isEmpty {
            showBatchSheet = true
            bannerMessage = "No URLs found in clipboard — paste PR/MR URLs manually."
            return
        }
        await submitBatch(urls: urls, profile: settings.defaultDispatchProfile, agentKind: settings.reviewAgentKind)
    }

    public func openSkillsDirectory() {
        NSWorkspace.shared.open(paths.skillsURL)
    }

    public func refreshSkills() async {
        guard let client else { return }
        do {
            let catalog: SkillCatalogSnapshot = try await client.call(method: RPCProtocol.Method.skillsCatalog, params: EmptyParams())
            skills = catalog.skills
            skillIssues = catalog.issues
            let profiles: [ReviewerProfile] = try await client.call(method: RPCProtocol.Method.reviewersList, params: EmptyParams())
            reviewers = profiles
        } catch {
            skillIssues = [error.localizedDescription]
        }
    }

    private func connectOrStartLocalEngine() async {
        let token = try? String(contentsOf: paths.devTokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let candidateClient = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: token)

        if let status: ServiceStatus = try? await candidateClient.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams()) {
            self.client = candidateClient
            self.serviceStatus = status
            self.isConnected = true
            return
        }

        do {
            let engine = try EngineServer(paths: paths)
            try await engine.start()
            self.embeddedEngine = engine
            let newToken = try? String(contentsOf: paths.devTokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
            self.client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: newToken)
            self.isConnected = true
        } catch {
            self.bannerMessage = "Engine startup failed: \(error.localizedDescription)"
            self.isConnected = false
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                guard let self, let client = self.client else { continue }
                let newEvents = await self.coalescer.poll(using: client)
                if !newEvents.isEmpty {
                    await self.refreshAll()
                    self.recentEvents = Array((self.recentEvents + newEvents).suffix(40))
                } else if let status: ServiceStatus = try? await client.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams()) {
                    self.serviceStatus = status
                }
            }
        }
    }

    public func refreshAll() async {
        guard let client else { return }
        if let s: ServiceStatus = try? await client.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams()) {
            serviceStatus = s
            isConnected = true
        }
        if let j: [ReviewJob] = try? await client.call(method: RPCProtocol.Method.jobsList, params: EmptyParams()) {
            jobs = j
            if let selectedJobID, j.contains(where: { $0.id == selectedJobID }) {
                await selectJob(selectedJobID)
            } else if let first = j.first {
                await selectJob(first.id)
            }
        }
        if let r: [RepositoryRecord] = try? await client.call(method: RPCProtocol.Method.reposList, params: EmptyParams()) {
            repositories = r
            for repo in r {
                if let intel: RepositoryIntelligence = try? await client.call(
                    method: RPCProtocol.Method.reposIntelligence,
                    params: IDParam(id: repo.id)
                ) {
                    repoIntelligenceByID[repo.id] = intel
                }
            }
        }
        if let ints: [IntegrationConfig] = try? await client.call(method: RPCProtocol.Method.integrationsList, params: EmptyParams()) {
            integrations = ints
            if connectedGitHubUser == nil,
               let gh = ints.first(where: { $0.provider == .github && $0.readCredentialRef != nil })
            {
                let login: String
                if let atRange = gh.instanceName.range(of: "@") {
                    let tail = gh.instanceName[atRange.upperBound...]
                    login = String(tail.prefix(while: { $0 != ")" && $0 != " " }))
                } else {
                    login = "github"
                }
                connectedGitHubUser = GitHubUserProfile(login: login, htmlURL: "https://github.com/\(login)")
            }
        }
        await refreshSkills()
        if let ollamaList: [String] = try? await client.call(method: RPCProtocol.Method.ollamaModels, params: EmptyParams()) {
            localOllamaModels = ollamaList
        }
        if let st: AppSettingsSnapshot = try? await client.call(method: RPCProtocol.Method.settingsGet, params: EmptyParams()) {
            if !forceOnboardingOnStart {
                settings = st
            }
        }
    }

    public func selectJob(_ jobID: String) async {
        if selectedJobID != jobID {
            currentFindings = []
            currentDiffFiles = []
            selectedFindingID = nil
            selectedDiffFilePath = nil
            reviewDetailLoading = true
            reviewDetailError = nil
        }
        selectedJobID = jobID
        guard let client else {
            reviewDetailLoading = false
            reviewDetailError = "Review engine is disconnected. Reconnect and try again."
            return
        }
        do {
            let detail: ReviewDetailPayload = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: jobID))
            guard selectedJobID == jobID else { return }
            currentFindings = detail.findings
            currentDiffFiles = detail.diffFiles
            if !detail.diffFiles.contains(where: { $0.path == selectedDiffFilePath }) { selectedDiffFilePath = detail.diffFiles.first?.path }
            if !detail.findings.contains(where: { $0.id == selectedFindingID }) { selectedFindingID = detail.findings.first?.id }
            reviewDetailError = nil
        } catch {
            guard selectedJobID == jobID else { return }
            reviewDetailError = "Could not load review details: \(error.localizedDescription)"
        }
        reviewDetailLoading = false
    }

    public func openReviewInDetail(_ jobID: String) async {
        await selectJob(jobID)
        selectedSection = .reviews
    }

    public func submitBatch(
        urls: [String],
        profile: String,
        agentKind: AgentKind,
        roles: [SpecialistRole] = [.security, .correctness, .reliability, .testing],
        localRepoPath: String? = nil,
        triggerSource: String = "desktop"
    ) async {
        guard let client else { return }
        let req = BatchSubmissionRequest(
            urls: urls,
            profileName: profile,
            roles: roles,
            agentKind: agentKind,
            localRepoPath: localRepoPath,
            triggerSource: triggerSource
        )
        do {
            let created: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: req)
            bannerMessage = "Dispatched \(created.count) PR/MR review job(s) [source: \(triggerSource)]."
            showBatchSheet = false
            await refreshAll()
            if let first = created.first {
                await selectJob(first.id)
                selectedSection = .reviews
            }
        } catch {
            bannerMessage = "Batch submission failed: \(error.localizedDescription)"
        }
    }

    /// Handles `acrev://` macOS deep links from Orca, T3, Rex, Raycast, IDEs, or browser bookmarklets.
    /// Security boundary: Deep links ONLY trigger read-only reviews or navigation — never publication or credential edits.
    public func handleDeepLink(_ url: URL) async {
        guard ["acrev", "reviewops"].contains(url.scheme?.lowercased() ?? ""),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return
        }
        let host = (url.host ?? "").lowercased()
        let query = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).compactMap { item -> (String, String)? in
            guard let val = item.value else { return nil }
            return (item.name.lowercased(), val)
        })
        let source = query["source"] ?? "deeplink"

        switch host {
        case "review", "trigger":
            if let prURL = query["url"], (prURL.hasPrefix("https://") || prURL.hasPrefix("http://")) {
                await submitBatch(urls: [prURL], profile: settings.defaultDispatchProfile, agentKind: settings.reviewAgentKind, triggerSource: source)
            } else if let repoPath = query["repo"], !repoPath.isEmpty {
                let mode = query["mode"] ?? "uncommitted"
                await submitBatch(
                    urls: ["local://\(mode)/HEAD"],
                    profile: settings.defaultDispatchProfile,
                    agentKind: settings.reviewAgentKind,
                    localRepoPath: repoPath,
                    triggerSource: source
                )
            } else {
                showBatchSheet = true
            }
        case "open":
            if let jobID = query["job"], !jobID.isEmpty {
                await openReviewInDetail(jobID)
            } else {
                selectedSection = .reviews
            }
        default:
            selectedSection = .commandCenter
        }
    }

    public func retryAgent(jobID: String, agentRunID: String) async {
        guard let client else { return }
        do {
            let _: ReviewJob = try await client.call(
                method: RPCProtocol.Method.jobsRetryAgent,
                params: RetryAgentParam(jobID: jobID, agentRunID: agentRunID)
            )
            bannerMessage = "Retried specialist agent independently."
            await refreshAll()
            await selectJob(jobID)
        } catch {
            bannerMessage = "Retry failed: \(error.localizedDescription)"
        }
    }

    public func cancelJob(_ jobID: String) async {
        guard let client else { return }
        _ = try? await client.call(method: RPCProtocol.Method.jobsCancel, params: IDParam(id: jobID)) as ReviewJob
        await refreshAll()
    }

    public func rerunReview(jobID: String) async {
        guard let client else { return }
        do {
            let _: ReviewJob = try await client.call(method: RPCProtocol.Method.jobsRerun, params: IDParam(id: jobID))
            bannerMessage = "Re-run queued: clearing stale worktree, fetching latest PR diff, and verifying prior comments."
            await refreshAll()
            await selectJob(jobID)
        } catch {
            bannerMessage = "Re-run failed: \(error.localizedDescription)"
        }
    }

    public func deleteReview(jobID: String) async {
        guard let client else { return }
        do {
            let res: BoolResult = try await client.call(method: RPCProtocol.Method.jobsDelete, params: IDParam(id: jobID))
            if selectedJobID == jobID {
                selectedJobID = nil
                currentFindings = []
                currentDiffFiles = []
            }
            bannerMessage = res.message
            await refreshAll()
        } catch {
            bannerMessage = "Delete failed: \(error.localizedDescription)"
        }
    }

    public func copyCommentsForAgent(job: ReviewJob, findings: [Finding]) {
        guard !findings.isEmpty else {
            bannerMessage = "No selected comments to copy."
            return
        }
        var lines: [String] = [
            "# Review Comments for \(job.pr.repoName)#\(job.pr.prNumber) — \(job.pr.title)",
            "Branch: \(job.pr.headBranch) -> \(job.pr.baseBranch) | SHA: \(job.pr.headSHA.prefix(8)) | URL: \(job.pr.url)",
            "Please fix each verified issue below and add regression tests where noted:",
            "",
        ]
        for (idx, f) in findings.enumerated() {
            lines.append("## \(idx + 1). [\(f.severity.displayName.uppercased())] \(f.title)")
            lines.append("- File: `\(f.filePath):\(f.lineNumber)` | Role: `\(f.role.displayName)` | Confidence: \(Int(f.confidence * 100))%")
            lines.append("- Summary: \(f.summary)")
            lines.append("- Evidence: \(f.evidence.rationale)")
            lines.append("- Recommended Fix: \(f.recommendation)")
            if !f.evidence.snippet.isEmpty {
                lines.append("```diff")
                lines.append(f.evidence.snippet)
                lines.append("```")
            }
            lines.append("")
        }
        let text = lines.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        bannerMessage = "Copied \(findings.count) comment(s) with file paths, lines, and fixes for your coding agent."
    }

    public func postSelectedComments(jobID: String, findingIDs: [String], dryRun: Bool) async -> PublishResult? {
        guard let client else { return nil }
        guard !findingIDs.isEmpty else {
            bannerMessage = "Select at least one comment to preview or post."
            return nil
        }
        let req = PublishRequest(
            jobID: jobID,
            findingIDs: findingIDs,
            humanApproved: true,
            dryRun: dryRun,
            postToProvider: !dryRun
        )
        do {
            let res: PublishResult = try await client.call(method: RPCProtocol.Method.reviewsPublish, params: req)
            lastPublishPreview = res
            if !res.blockedReasons.isEmpty && res.publishedCount == 0 {
                bannerMessage = res.blockedReasons.joined(separator: " ")
            } else if dryRun {
                bannerMessage = "Preview ready: \(res.publishedCount) sanitized comment(s) for PR/MR."
            } else {
                bannerMessage = "Posted \(res.publishedCount) comment(s) directly to PR/MR!"
            }
            await refreshAll()
            await selectJob(jobID)
            return res
        } catch {
            bannerMessage = "Could not post comments: \(error.localizedDescription)"
            return nil
        }
    }

    public func updateFindingStatus(_ findingID: String, status: FindingStatus) async {
        guard let client else { return }
        if let updated: Finding = try? await client.call(
            method: RPCProtocol.Method.reviewsUpdateFindingStatus,
            params: UpdateFindingStatusParam(findingID: findingID, status: status)
        ) {
            if let idx = currentFindings.firstIndex(where: { $0.id == updated.id }) {
                currentFindings[idx] = updated
            }
        }
    }

    public func publishApprovedFindings(jobID: String, dryRun: Bool) async {
        guard let client else { return }
        let approvedIDs = currentFindings.filter {
            $0.jobID == jobID && ($0.status == .approved || (dryRun && $0.status == .open))
        }.map(\.id)
        guard !approvedIDs.isEmpty else {
            bannerMessage = dryRun ? "No comments to preview." : "Approve a finding first. Dismissed and open findings are excluded."
            lastPublishPreview = nil
            return
        }
        let req = PublishRequest(jobID: jobID, findingIDs: approvedIDs, humanApproved: true, dryRun: dryRun)
        do {
            let res: PublishResult = try await client.call(method: RPCProtocol.Method.reviewsPublish, params: req)
            lastPublishPreview = res
            bannerMessage = dryRun
                ? "Dry-run sanitized \(res.publishedCount) comment(s) (no external write)."
                : "Saved \(res.publishedCount) approved comment(s) on this Mac. Nothing was posted to GitHub."
            if !res.blockedReasons.isEmpty { bannerMessage = res.blockedReasons.joined(separator: " ") }
            await refreshAll()
            await selectJob(jobID)
        } catch {
            bannerMessage = "Could not prepare comments. \(error.localizedDescription)"
        }
    }

    public func toggleQueuePause() async {
        guard let client else { return }
        let method = serviceStatus.paused ? RPCProtocol.Method.serviceResume : RPCProtocol.Method.servicePause
        let _: BoolResult? = try? await client.call(method: method, params: EmptyParams())
        await refreshAll()
    }

    public func stopBackgroundService() async {
        guard let client else { return }
        let _: BoolResult? = try? await client.call(method: RPCProtocol.Method.serviceStop, params: EmptyParams())
        if let engine = embeddedEngine {
            await engine.stop(persistStoppedState: true)
            embeddedEngine = nil
        }
        serviceStatus.running = false
        isConnected = false
        bannerMessage = "Background review service stopped cleanly."
    }

    public func restartEngine() async {
        await connectOrStartLocalEngine()
        await refreshAll()
    }

    public func addLocalRepository(url: URL) async {
        guard let client else { return }
        let param = AddRepoParam(pathOrURL: url.path, name: url.lastPathComponent, provider: .localGit)
        if let repo: RepositoryRecord = try? await client.call(method: RPCProtocol.Method.reposAdd, params: param) {
            bannerMessage = "Added repository \(repo.name)."
            await refreshAll()
        }
    }

    public func syncRepositories(repoID: String = "") async {
        guard let client else { return }
        if let res: BoolResult = try? await client.call(method: RPCProtocol.Method.reposSync, params: IDParam(id: repoID)) {
            bannerMessage = res.message
            await refreshAll()
        }
    }

    public func pruneWorktrees() async {
        guard let client else { return }
        if let res: BoolResult = try? await client.call(method: RPCProtocol.Method.reposPruneWorktrees, params: EmptyParams()) {
            bannerMessage = res.message
            await refreshAll()
        }
    }

    public func discoverSelectedTools(_ tools: [String]) async {
        guard let client else { return }
        let param = DiscoverToolsParam(tools: tools, manualOverrides: settings.manualToolOverrides)
        if let results: [DiscoveryCandidate] = try? await client.call(method: RPCProtocol.Method.integrationsDiscover, params: param) {
            discoveryResults = results
        }
    }

    @discardableResult
    public func saveExecutionSettings() async -> Bool {
        guard let client else { bannerMessage = "Review engine disconnected."; return false }
        do {
            let saved: AppSettingsSnapshot = try await client.call(method: RPCProtocol.Method.settingsUpdate, params: settings)
            settings = saved
            return true
        } catch {
            bannerMessage = "Could not save execution settings: \(error.localizedDescription)"
            return false
        }
    }

    public func testRuntime(_ request: RuntimeTestParam) async {
        guard let client, !runtimeTestsInProgress.contains(request.key) else { return }
        guard await saveExecutionSettings() else { return }
        runtimeTestsInProgress.insert(request.key)
        defer { runtimeTestsInProgress.remove(request.key) }
        do {
            let result: RuntimeCheckResult = try await client.call(method: RPCProtocol.Method.runtimeTest, params: request)
            var checks = settings.runtimeChecks ?? [:]
            checks[request.key] = result
            settings.runtimeChecks = checks
        } catch {
            var checks = settings.runtimeChecks ?? [:]
            checks[request.key] = RuntimeCheckResult(ok: false, message: "Test could not complete: \(error.localizedDescription)")
            settings.runtimeChecks = checks
        }
    }

    public func testProviderEndpoint(key: String) async {
        guard let client, !runtimeTestsInProgress.contains(key), await saveExecutionSettings() else { return }
        runtimeTestsInProgress.insert(key)
        defer { runtimeTestsInProgress.remove(key) }
        do {
            let method = key == "public-github" ? RPCProtocol.Method.publicGitHubTest : RPCProtocol.Method.enterpriseSSOTest
            let result: RuntimeCheckResult = try await client.call(method: method, params: EmptyParams())
            var checks = settings.runtimeChecks ?? [:]
            checks[key] = result
            settings.runtimeChecks = checks
        } catch { bannerMessage = "Provider test failed: \(error.localizedDescription)" }
    }

    @discardableResult
    public func saveIntegration(_ config: IntegrationConfig, readSecret: String?, publishSecret: String?) async -> Bool {
        guard let client else { bannerMessage = "Review engine disconnected."; return false }
        let param = UpsertIntegrationParam(integration: config, readSecret: readSecret, publishSecret: publishSecret)
        do {
            let saved: IntegrationConfig = try await client.call(method: RPCProtocol.Method.integrationsUpsert, params: param)
            bannerMessage = "Saved integration \(saved.instanceName)."
            await refreshAll()
            return true
        } catch { bannerMessage = "Could not save integration: \(error.localizedDescription)"; return false }
    }

    public func testIntegration(id: String) async {
        guard let client else { return }
        do {
            let res: BoolResult = try await client.call(method: RPCProtocol.Method.integrationsTest, params: IDParam(id: id))
            bannerMessage = res.message
            await refreshAll()
        } catch { bannerMessage = "Integration test failed: \(error.localizedDescription)" }
    }

    public func removeIntegration(id: String) async {
        guard let client else { return }
        if let res: BoolResult = try? await client.call(method: RPCProtocol.Method.integrationsRemove, params: IDParam(id: id)) {
            bannerMessage = res.message
            await refreshAll()
        }
    }

    public func saveSettings() async {
        guard let client else { return }
        if let saved: AppSettingsSnapshot = try? await client.call(method: RPCProtocol.Method.settingsUpdate, params: settings) {
            settings = saved
            bannerMessage = "Settings saved."
        }
        if Bundle.main.bundlePath.hasSuffix(".app") {
            let service = SMAppService.agent(plistName: "com.reviewops.engine.plist")
            if settings.limits.launchAtLogin {
                try? service.register()
            } else {
                try? await service.unregister()
            }
        }
    }

    public func runDoctor() async {
        guard let client else { return }
        if let report: DoctorReport = try? await client.call(method: RPCProtocol.Method.doctorRun, params: EmptyParams()) {
            doctorReport = report
        }
    }

    public func testTelemetry() async {
        guard let client else { return }
        if let res: BoolResult = try? await client.call(method: RPCProtocol.Method.telemetryTest, params: EmptyParams()) {
            bannerMessage = res.message
        }
    }

    public func resetStatsAndReviews() async {
        guard let client else { return }
        do {
            let res: BoolResult = try await client.call(method: RPCProtocol.Method.engineResetStats, params: EmptyParams())
            jobs = []
            selectedJobID = nil
            currentFindings = []
            currentDiffFiles = []
            selectedDiffFilePath = nil
            selectedFindingID = nil
            recentEvents = []
            lastPublishPreview = nil
            for idx in reviewers.indices {
                reviewers[idx].runsCount = 0
                reviewers[idx].caughtCount = 0
                reviewers[idx].avgLatencySec = 0
                reviewers[idx].totalSpendUSD = 0
            }
            bannerMessage = res.message
            await refreshAll()
        } catch {
            bannerMessage = "Reset stats failed: \(error.localizedDescription)"
        }
    }

    public func factoryResetApp() async {
        cancelGitHubBrowserOAuth()
        guard let client else { return }
        do {
            let res: BoolResult = try await client.call(method: RPCProtocol.Method.engineFactoryReset, params: EmptyParams())
            jobs = []
            selectedJobID = nil
            currentFindings = []
            currentDiffFiles = []
            selectedDiffFilePath = nil
            selectedFindingID = nil
            repositories = []
            repoIntelligenceByID = [:]
            integrations = []
            discoveryResults = []
            recentEvents = []
            lastPublishPreview = nil
            connectedGitHubUser = nil
            githubRepos = []
            githubPRsByRepo = [:]
            githubStatusMessage = nil
            generatedContextByRepo = [:]
            repoBoundRoles = [:]
            repoGuardrailsMarkdown = [:]
            repoContextMarkdown = [:]
            repoSkillMarkdown = [:]
            await refreshSkills()
            reviewers = DemoFixtures.defaultReviewers().map { rev in
                var clean = rev
                clean.runsCount = 0
                clean.caughtCount = 0
                clean.avgLatencySec = 0
                clean.totalSpendUSD = 0
                return clean
            }
            settings = AppSettingsSnapshot()
            isDemoMode = false
            forceOnboardingOnStart = false
            tourActive = false
            selectedSection = .commandCenter
            showOnboarding = true
            bannerMessage = res.message
        } catch {
            bannerMessage = "Factory reset failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Live Personal GitHub Connection

    public func connectPersonalGitHub(token: String, baseURL: String = "https://api.github.com") async {
        guard let client else {
            githubStatusMessage = "Engine is not connected yet."
            return
        }
        githubBusy = true
        githubStatusMessage = nil
        defer { githubBusy = false }
        do {
            let param = GitHubConnectParam(token: token, baseURL: baseURL, instanceName: "Personal GitHub")
            let res: GitHubConnectResult = try await client.call(method: RPCProtocol.Method.githubConnect, params: param)
            connectedGitHubUser = res.user
            githubRepos = res.repos
            githubStatusMessage = res.message
            bannerMessage = res.message
            await refreshAll()
        } catch {
            githubStatusMessage = "GitHub connection failed: \(error.localizedDescription)"
            bannerMessage = githubStatusMessage
        }
    }

    public func connectGitHubFromGHCLI() async {
        guard let client else { return }
        githubBusy = true
        githubStatusMessage = nil
        defer { githubBusy = false }
        do {
            let res: GitHubConnectResult = try await client.call(method: RPCProtocol.Method.githubConnectGHCLI, params: EmptyParams())
            connectedGitHubUser = res.user
            githubRepos = res.repos
            githubStatusMessage = res.message
            bannerMessage = res.message
            await refreshAll()
        } catch {
            githubStatusMessage = error.localizedDescription
            bannerMessage = error.localizedDescription
        }
    }

    public func refreshGitHubRepos() async {
        guard let client else { return }
        githubBusy = true
        defer { githubBusy = false }
        do {
            let repos: [GitHubRepoSummary] = try await client.call(method: RPCProtocol.Method.githubRepos, params: EmptyParams())
            githubRepos = repos
            githubStatusMessage = "Synced \(repos.count) GitHub repo(s)."
            await refreshAll()
        } catch {
            githubStatusMessage = "Repo sync failed: \(error.localizedDescription)"
        }
    }

    public func loadGitHubPRs(ownerRepo: String) async {
        guard let client else { return }
        do {
            let prs: [GitHubPullRequestSummary] = try await client.call(
                method: RPCProtocol.Method.githubPulls,
                params: GitHubPRListParam(ownerRepo: ownerRepo)
            )
            githubPRsByRepo[ownerRepo] = prs
        } catch {
            bannerMessage = "Failed to load PRs for \(ownerRepo): \(error.localizedDescription)"
        }
    }

    public func reviewGitHubPR(pr: GitHubPullRequestSummary) async {
        await submitBatch(urls: [pr.htmlURL], profile: settings.defaultDispatchProfile, agentKind: settings.reviewAgentKind)
    }

    public func openCreateGitHubOAuthAppInBrowser(hostBaseURL: String = "https://github.com") {
        let base = hostBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalized = base.isEmpty ? "https://github.com" : base
        if let url = URL(string: "\(normalized)/settings/applications/new") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openCreateGitHubTokenInBrowser(hostBaseURL: String = "https://github.com") {
        let base = hostBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let normalized = base.isEmpty ? "https://github.com" : base
        if let url = URL(string: "\(normalized)/settings/tokens/new?description=ACRev+macOS&scopes=repo,read:user") {
            NSWorkspace.shared.open(url)
        }
    }

    public func cancelGitHubBrowserOAuth() {
        githubDeviceTask?.cancel()
        githubDeviceTask = nil
        githubDevicePolling = false
        githubDeviceSession = nil
        githubStatusMessage = "GitHub browser sign-in cancelled."
    }

    // MARK: - Custom Skills CRUD & Dynamic Repo Context Generation

    @discardableResult
    public func saveSkillPack(_ skill: SkillPack) async -> Bool {
        guard let client else { return false }
        do {
            let saved: SkillPack = try await client.call(method: RPCProtocol.Method.skillsUpsert, params: skill)
            await refreshSkills()
            bannerMessage = "Saved skill '\(saved.name)' to its SKILL.md folder."
            return true
        } catch {
            bannerMessage = "Failed to save skill: \(error.localizedDescription)"
            return false
        }
    }

    public func deleteSkillPack(id: String) async {
        guard let client else { return }
        do {
            let _: BoolResult = try await client.call(method: RPCProtocol.Method.skillsDelete, params: IDParam(id: id))
            await refreshSkills()
            bannerMessage = "Removed custom SKILL.md."
        } catch {
            bannerMessage = "Delete skill failed: \(error.localizedDescription)"
        }
    }

    public func generateRepoContext(repo: RepositoryRecord) async {
        guard let client else { return }
        do {
            let generated: GeneratedRepoContext = try await client.call(
                method: RPCProtocol.Method.reposGenerateContext,
                params: GenerateRepoContextParam(repoID: repo.id, repoName: repo.name)
            )
            generatedContextByRepo[repo.id] = generated
            repoContextMarkdown[repo.id] = generated.agentsMarkdown
            repoSkillMarkdown[repo.id] = generated.skillMarkdown
            repoGuardrailsMarkdown[repo.id] = generated.guardrailsMarkdown
            bannerMessage = "Generated dynamic AGENTS.md, SKILL.md & guardrails.md for \(repo.name) from \(generated.sourceSummary)."
        } catch {
            bannerMessage = "Context generation failed: \(error.localizedDescription)"
        }
    }

    public func writeContextFileToLocalRepo(
        directoryPath: String,
        relativeFilePath: String,
        content: String,
        overwriteIfExists: Bool = false
    ) async {
        guard let client else { return }
        do {
            let param = WriteRepoContextFileParam(
                directoryPath: directoryPath,
                relativeFilePath: relativeFilePath,
                content: content,
                overwriteIfExists: overwriteIfExists
            )
            let res: BoolResult = try await client.call(method: RPCProtocol.Method.reposWriteContextFile, params: param)
            bannerMessage = res.message
        } catch {
            bannerMessage = "Save file failed: \(error.localizedDescription)"
        }
    }

    public func pickDirectoryAndSaveContextFile(relativeFilePath: String, content: String, overwrite: Bool = false) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Save \(relativeFilePath) Here"
        panel.message = "Choose your local repository folder to save \(relativeFilePath)."
        if panel.runModal() == .OK, let folderURL = panel.url {
            Task {
                await writeContextFileToLocalRepo(
                    directoryPath: folderURL.path,
                    relativeFilePath: relativeFilePath,
                    content: content,
                    overwriteIfExists: overwrite
                )
            }
        }
    }

    public func saveSharedContextPack(_ pack: SharedContextPack) {
        if let idx = sharedContextPacks.firstIndex(where: { $0.id == pack.id }) {
            sharedContextPacks[idx] = pack
            bannerMessage = "Updated shared context pack '\(pack.name)'."
        } else {
            sharedContextPacks.insert(pack, at: 0)
            bannerMessage = "Created shared context pack '\(pack.name)'."
        }
    }

    public func startGitHubBrowserOAuth(
        clientID: String,
        hostBaseURL: String = "https://github.com",
        apiBaseURL: String = "https://api.github.com"
    ) async {
        guard let client else {
            githubStatusMessage = "Engine is not connected yet."
            return
        }
        let cleanID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty else {
            githubStatusMessage = "Enter your GitHub OAuth App Client ID first (or click 'Create OAuth App in Browser')."
            return
        }

        // Persist the public Client ID locally so future sign-ins are 1 click
        if settings.githubOAuthClientID != cleanID {
            settings.githubOAuthClientID = cleanID
            await saveSettings()
        }

        githubDeviceTask?.cancel()
        githubBusy = true
        githubStatusMessage = "Requesting GitHub device verification code…"

        do {
            let startParam = GitHubDeviceStartParam(clientID: cleanID, hostBaseURL: hostBaseURL, scope: "repo read:user")
            let session: GitHubDeviceFlowStart = try await client.call(
                method: RPCProtocol.Method.githubDeviceStart,
                params: startParam
            )
            githubBusy = false
            githubDeviceSession = session
            githubDevicePolling = true

            // Auto-copy verification code and open GitHub in default browser
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(session.userCode, forType: .string)
            if let verifyURL = URL(string: session.verificationURI) {
                NSWorkspace.shared.open(verifyURL)
            }
            githubStatusMessage = "Code \(session.userCode) copied to clipboard! Paste it in the GitHub browser tab to authorize ACRev."
            bannerMessage = "GitHub browser sign-in opened — paste code \(session.userCode) (already copied)."

            // Poll until authorized, denied, expired, or cancelled
            githubDeviceTask = Task { [weak self] in
                guard let self else { return }
                var intervalSeconds = max(5, session.interval)
                let deadline = Date().addingTimeInterval(TimeInterval(session.expiresIn))

                while !Task.isCancelled && Date() < deadline {
                    try? await Task.sleep(nanoseconds: UInt64(intervalSeconds) * 1_000_000_000)
                    if Task.isCancelled { break }
                    guard let activeClient = self.client else { break }
                    do {
                        let pollParam = GitHubDevicePollParam(
                            clientID: cleanID,
                            deviceCode: session.deviceCode,
                            hostBaseURL: hostBaseURL,
                            apiBaseURL: apiBaseURL
                        )
                        let pollRes: GitHubDevicePollResult = try await activeClient.call(
                            method: RPCProtocol.Method.githubDevicePoll,
                            params: pollParam
                        )
                        switch pollRes.status {
                        case "pending":
                            continue
                        case "slow_down":
                            intervalSeconds = max(intervalSeconds + 5, pollRes.interval ?? (intervalSeconds + 5))
                        case "authorized":
                            if let connect = pollRes.connectResult {
                                self.connectedGitHubUser = connect.user
                                self.githubRepos = connect.repos
                                self.githubStatusMessage = connect.message
                                self.bannerMessage = connect.message
                            } else {
                                self.githubStatusMessage = "Connected to GitHub via OAuth!"
                            }
                            self.githubDeviceSession = nil
                            self.githubDevicePolling = false
                            await self.refreshAll()
                            return
                        default:
                            self.githubStatusMessage = pollRes.message
                            self.githubDeviceSession = nil
                            self.githubDevicePolling = false
                            return
                        }
                    } catch {
                        self.githubStatusMessage = "OAuth polling error: \(error.localizedDescription)"
                        self.githubDeviceSession = nil
                        self.githubDevicePolling = false
                        return
                    }
                }
                if !Task.isCancelled {
                    self.githubStatusMessage = "GitHub verification code expired. Click 'Sign in with GitHub' to try again."
                    self.githubDeviceSession = nil
                    self.githubDevicePolling = false
                }
            }
        } catch {
            githubBusy = false
            githubDevicePolling = false
            githubDeviceSession = nil
            githubStatusMessage = error.localizedDescription
            bannerMessage = error.localizedDescription
        }
    }
}
