import Foundation
import ACRevIPC

/// P1 Risk-Adaptive Intelligent Reviewer & Model-Tier Auto-Router.
/// Automatically chooses relevant specialists and model tiers based on changed file paths, diff content, workspace mode, and enabled auto-detectors.
public enum RiskAdaptiveSelector {
    public struct AutoRoutePlan: Sendable {
        public var roles: [SpecialistRole]
        public var reasons: [String]
        public var deepRoles: Set<SpecialistRole>
        public var highRiskSurface: Bool

        public init(roles: [SpecialistRole], reasons: [String], deepRoles: Set<SpecialistRole>, highRiskSurface: Bool) {
            self.roles = roles
            self.reasons = reasons
            self.deepRoles = deepRoles
            self.highRiskSurface = highRiskSurface
        }
    }

    public static let intensiveRoles: Set<SpecialistRole> = [
        .security, .correctness, .concurrency, .database,
        .kubernetes, .blastRadius, .contractVerifier, .intent,
    ]

    public static func plan(
        forPaths paths: [String],
        purpose: WorkspacePurpose = .developer,
        isFork: Bool = false,
        rawDiff: String = "",
        detectors: AutoDetectorConfig = AutoDetectorConfig(),
        customSkills: [SkillPack] = []
    ) -> AutoRoutePlan {
        if paths.isEmpty {
            let defaults: [SpecialistRole] = [.correctness, .security, .testing]
            return AutoRoutePlan(
                roles: defaults,
                reasons: ["Default specialist reviewers"],
                deepRoles: detectors.autoRouteModelsByChange ? Set(defaults.filter { intensiveRoles.contains($0) }) : [],
                highRiskSurface: false
            )
        }
        var selected = Set<SpecialistRole>()
        var reasons: [String] = []
        var highRisk = false
        let lowered = paths.map { $0.lowercased() }

        let allDocs = lowered.allSatisfy { $0.hasSuffix(".md") || $0.hasSuffix(".txt") || $0.contains("/docs/") }
        if allDocs {
            var docRoles: [SpecialistRole] = [.documentation, .requirements]
            if detectors.detectIntentDrift { docRoles.append(.intent) }
            return AutoRoutePlan(
                roles: docRoles,
                reasons: ["Documentation-only change detected (routed to fast/standard model tier)"],
                deepRoles: [],
                highRiskSurface: false
            )
        }

        if detectors.detectSecurityAuth && lowered.contains(where: { $0.contains("auth") || $0.contains("oauth") || $0.contains("token") || $0.contains("rbac") || $0.contains("iam") || $0.contains("session") || $0.contains("okta") || $0.contains("oidc") || $0.contains("jwt") }) {
            selected.formUnion([.security, .correctness, .testing])
            reasons.append("Authentication / access-control surface modified")
            highRisk = true
        }
        if detectors.detectDatabase && lowered.contains(where: { $0.hasSuffix(".sql") || $0.contains("migration") || $0.contains("schema") || $0.contains("ledger") }) {
            selected.formUnion([.database, .reliability, .performance])
            reasons.append("Database query or migration surface modified")
            highRisk = true
        }
        if detectors.detectKubernetes && lowered.contains(where: { $0.contains("k8s") || $0.contains("kubernetes") || $0.contains("helm") || $0.contains("terraform") || $0.hasSuffix(".tf") || $0.hasSuffix("dockerfile") }) {
            selected.formUnion([.reliability, .security, .architecture])
            reasons.append("Infrastructure / deployment manifest modified")
            highRisk = true
        }
        if detectors.detectAPIContracts && lowered.contains(where: { $0.contains("/api/") || $0.contains("openapi") || $0.contains("grpc") || $0.contains(".proto") || $0.contains("handler") || $0.contains("router") }) {
            selected.formUnion([.apiCompatibility, .correctness, .documentation])
            reasons.append("API contract or route handler modified")
            highRisk = true
        }
        if detectors.detectConcurrency && lowered.contains(where: { $0.contains("actor") || $0.contains("queue") || $0.contains("worker") || $0.contains("async") || $0.contains("mutex") || $0.contains("lock") || $0.contains("concurrency") }) {
            selected.formUnion([.concurrency, .performance, .reliability])
            reasons.append("Concurrent / asynchronous execution surface modified")
            highRisk = true
        }
        if detectors.detectSecurityAuth && lowered.contains(where: { $0.contains("payment") || $0.contains("billing") || $0.contains("refund") || $0.contains("invoice") || $0.contains("settlement") }) {
            selected.formUnion([.correctness, .security, .database])
            reasons.append("Financial / payment processing surface modified")
            highRisk = true
        }

        if selected.isEmpty {
            selected.formUnion([.correctness, .codeQuality, .testing])
            reasons.append("Standard change surface — core reviewers selected")
        }
        if detectors.detectKubernetes && (lowered.contains(where: { $0.contains("k8s") || $0.contains("kubernetes") || $0.contains("helm") || $0.contains("chart.yaml") || $0.contains("kustomization") }) || (rawDiff.contains("apiVersion:") && rawDiff.contains("kind:"))) {
            selected.formUnion([.kubernetes, .blastRadius])
            reasons.append("Kubernetes manifest or workload detected")
            highRisk = true
        }
        if selected.contains(.correctness) || selected.contains(.database) || selected.contains(.apiCompatibility) || selected.contains(.concurrency) {
            selected.insert(.contractVerifier)
            reasons.append("Changed behavior or state contract requires verification")
        }
        if selected.contains(.database) || selected.contains(.architecture) || selected.contains(.apiCompatibility) || selected.contains(.concurrency) || selected.contains(.security) {
            selected.insert(.blastRadius)
            reasons.append("Downstream or operational impact surface detected")
        }
        if purpose == .enterprise {
            if detectors.detectIntentDrift { selected.insert(.intent) }
            selected.formUnion([.requirements, .security, .blastRadius])
            reasons.append("Enterprise profile: intent, requirements and downstream impact")
            highRisk = true
        } else if purpose == .openSource || (detectors.detectOpenSourceContributions && isFork) {
            if detectors.detectIntentDrift { selected.insert(.intent) }
            if detectors.detectOpenSourceContributions {
                selected.formUnion([.testing, .apiCompatibility])
            }
            reasons.append("Open-source contribution: intent, compatibility and regression coverage")
        } else if detectors.detectIntentDrift {
            selected.insert(.intent)
            reasons.append("Developer profile: intended behavior")
        }

        var ordered = SpecialistRole.starterRoles.filter { selected.contains($0) }
        if detectors.detectCustomSkillGlobs {
            let customMatches = customSkills.filter {
                $0.enabled && !SpecialistRole.starterRoles.contains(SpecialistRole(rawValue: $0.id)) &&
                    SkillPackLoader.matches($0, paths: paths)
            }
            for skill in customMatches {
                let role = SpecialistRole(rawValue: skill.id)
                if !ordered.contains(role) {
                    ordered.append(role)
                    reasons.append("Matched custom skill: \(skill.name)")
                }
            }
        }

        let deepRoles: Set<SpecialistRole> = detectors.autoRouteModelsByChange
            ? Set(ordered.filter { intensiveRoles.contains($0) || (highRisk && $0 != .documentation && $0 != .codeQuality) })
            : []
        if detectors.autoRouteModelsByChange && !deepRoles.isEmpty {
            reasons.append("Model auto-routing: \(deepRoles.count) deep-tier specialist(s), \(ordered.count - deepRoles.count) standard-tier")
        }
        return AutoRoutePlan(roles: ordered, reasons: reasons, deepRoles: deepRoles, highRiskSurface: highRisk)
    }

    public static func selectReviewers(
        forPaths paths: [String],
        purpose: WorkspacePurpose = .developer,
        isFork: Bool = false,
        rawDiff: String = "",
        detectors: AutoDetectorConfig = AutoDetectorConfig()
    ) -> (roles: [SpecialistRole], reasons: [String]) {
        let routed = plan(forPaths: paths, purpose: purpose, isFork: isFork, rawDiff: rawDiff, detectors: detectors)
        return (routed.roles, routed.reasons)
    }
}

public actor ReviewOrchestrator {
    public let paths: AppPaths
    public let store: SQLiteStore
    public let secrets: SecretStore
    public let gitManager: GitWorktreeManager
    public let otlp: OTLPExporter
    public let powerMonitor: PowerAndNetworkMonitor
    public var onNotification: (@Sendable (String, String) -> Void)?

    private var paused = false
    private var runningTaskCount = 0
    private var activeAgents = 0
    private var agentWaiters: [CheckedContinuation<Void, Never>] = []
    private var dailyCostUsedUSD: Double = 0
    private var cancelledJobs: Set<String> = []
    private let startTime = Date()
    private let githubClient = GitHubAPIClient()
    public let liveRunner = LiveAgentRunner()
    public let integrityStatus: String

    public init(
        paths: AppPaths,
        store: SQLiteStore,
        secrets: SecretStore,
        gitManager: GitWorktreeManager,
        otlp: OTLPExporter = OTLPExporter(),
        powerMonitor: PowerAndNetworkMonitor = PowerAndNetworkMonitor(),
        integrityStatus: String = "dev-adhoc"
    ) {
        self.paths = paths
        self.store = store
        self.secrets = secrets
        self.gitManager = gitManager
        self.otlp = otlp
        self.powerMonitor = powerMonitor
        self.integrityStatus = integrityStatus
    }

    public func bootstrapAndRecover() async throws {
        do {
            let recovered = try await store.recoverInterruptedJobs()
            if !recovered.isEmpty {
                try await store.appendEvent(
                    kind: "service.recovery",
                    message: "Recovered \(recovered.count) interrupted review job(s) after restart."
                )
            }
            let repos = try await store.listRepositories()
            for repo in repos {
                await gitManager.pruneStaleWorktrees(repoID: repo.id)
            }
            if paths.mode == .demo {
                let existingJobs = try await store.listJobs()
                if existingJobs.isEmpty {
                    try await DemoFixtures.seedDemoStore(store)
                }
            }
        } catch is DecodingError {
            if paths.mode == .demo {
                // Auto-heal stale demo databases created by older builds.
                try await store.resetAllTablesForDemoRecovery()
                try await DemoFixtures.seedDemoStore(store)
                try await store.appendEvent(
                    kind: "demo.reset",
                    message: "Reset outdated demo database schema and reseeded fresh ACRev demo fixtures."
                )
            } else {
                throw SQLiteError.execFailed("Persisted data format could not be decoded. Please inspect or back up your database before restarting.")
            }
        }
    }

    public func serviceStatus() async -> ServiceStatus {
        let jobs = (try? await store.listJobs()) ?? []
        let active = jobs.filter { $0.status == .running || $0.status == .preparing }.count
        let queued = jobs.filter { $0.status == .queued }.count
        let awaiting = jobs.filter { $0.status == .awaitingApproval }.count
        let failed = jobs.filter { $0.status == .failed || $0.status == .partialFailure }.count
        let diskBytes = AppPaths.directorySizeBytes(at: paths.reposURL) + AppPaths.directorySizeBytes(at: paths.worktreesURL)
        return ServiceStatus(
            running: true,
            paused: paused,
            version: "1.1.0",
            protocolVersion: RPCProtocol.version,
            mode: paths.mode.rawValue,
            pid: getpid(),
            uptimeSeconds: Int(Date().timeIntervalSince(startTime)),
            activeReviews: active,
            queuedReviews: queued,
            awaitingApproval: awaiting,
            failedReviews: failed,
            memoryFootprintMB: ProcessRunner.currentPhysicalFootprintMB(),
            diskUsageMB: Double(diskBytes) / (1024.0 * 1024.0),
            socketPath: paths.socketPath,
            dailyCostUsedUSD: dailyCostUsedUSD,
            integrityStatus: integrityStatus,
            lastEventSeq: await store.lastEventSeq()
        )
    }

    public func pause() async {
        paused = true
        _ = try? await store.appendEvent(kind: "queue.paused", message: "Review queue paused.")
    }

    public func resume() async {
        paused = false
        _ = try? await store.appendEvent(kind: "queue.resumed", message: "Review queue resumed.")
        await pumpQueue()
    }

    public func resetCostAndCounters() {
        dailyCostUsedUSD = 0
        cancelledJobs.removeAll()
    }

    public func submitBatch(_ request: BatchSubmissionRequest) async throws -> [ReviewJob] {
        var created: [ReviewJob] = []
        let cleanedURLs = request.urls
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let catalog = try SkillPackLoader.catalog(from: paths.skillsURL)
        let enabledRoles = Set(catalog.skills.filter(\.enabled).map { SpecialistRole(rawValue: $0.id) })
        var seen = Set<SpecialistRole>()
        let roles = request.roles.filter { enabledRoles.contains($0) && seen.insert($0).inserted }
        let unavailable = request.roles.filter { !enabledRoles.contains($0) }
        guard !roles.isEmpty, unavailable.isEmpty else {
            throw IPCError.remote(code: -32602, message: "Choose enabled skills. Missing or disabled: \(unavailable.map(\.rawValue).joined(separator: ", ")).")
        }

        for rawURL in cleanedURLs {
            let pr = PRURLParser.parse(rawURL, localRepoPath: request.localRepoPath)
            let repoID = "repo-" + pr.repoName
                .lowercased()
                .replacingOccurrences(of: "/", with: "-")
                .replacingOccurrences(of: " ", with: "-")
            let jobID = "job-\(UUID().uuidString.prefix(8).lowercased())"

            if try await store.getRepository(id: repoID) == nil {
                let repo = RepositoryRecord(
                    id: repoID,
                    name: pr.repoName,
                    provider: pr.provider,
                    remoteURL: request.localRepoPath ?? rawURL,
                    numericRepoID: pr.numericRepoID,
                    defaultBranch: "main"
                )
                try await store.upsertRepository(repo)
            }

            let runs = roles.map { role in
                AgentRun(
                    id: "ar-\(jobID)-\(role.rawValue)",
                    jobID: jobID,
                    role: role,
                    agentKind: request.agentKind,
                    status: .queued
                )
            }
            let job = ReviewJob(
                id: jobID,
                repoID: repoID,
                pr: pr,
                status: .queued,
                profileName: request.profileName,
                agentRuns: runs,
                continuousReReview: request.continuousReReview,
                triggerSource: request.triggerSource ?? "desktop"
            )
            try await store.upsertJob(job)
            try await store.appendEvent(kind: "job.queued", jobID: jobID, message: "Queued \(pr.repoName)#\(pr.prNumber)")
            created.append(job)
        }

        await pumpQueue()
        return created
    }

    public func cancelJob(id: String) async throws -> ReviewJob {
        guard var job = try await store.getJob(id: id) else {
            throw IPCError.remote(code: -32004, message: "Job not found: \(id)")
        }
        cancelledJobs.insert(id)
        job.status = .cancelled
        job.updatedAt = Date()
        for idx in job.agentRuns.indices where job.agentRuns[idx].status == .queued || job.agentRuns[idx].status == .running {
            job.agentRuns[idx].status = .cancelled
        }
        try await store.upsertJob(job)
        try await store.appendEvent(kind: "job.cancelled", jobID: id, message: "Cancelled job \(id)")
        return job
    }

    /// Clears stale findings/diffs/worktrees, snapshots previously flagged/commented issues,
    /// and re-queues the job for a fresh Git pull and verification pass.
    public func rerunJob(id: String) async throws -> ReviewJob {
        guard var job = try await store.getJob(id: id) else {
            throw IPCError.remote(code: -32004, message: "Job not found: \(id)")
        }
        cancelledJobs.remove(id)
        let priorFindings = try await store.listFindings(jobID: id)
            .filter { $0.status != .dismissed }
        if !priorFindings.isEmpty {
            let lines = priorFindings.prefix(12).map { f in
                let state = f.status == .published ? "POSTED" : (f.status == .approved ? "APPROVED" : "OPEN")
                return "- [\(state) · \(f.severity.displayName) · \(f.role.rawValue)] \(f.filePath):\(f.lineNumber) — \(f.title): \(f.summary.prefix(180))"
            }
            job.previousFindingsSummary = lines.joined(separator: "\n")
        }

        // Remove stale job & specialist worktrees so the next run performs a clean fetch/checkout.
        let fm = FileManager.default
        if let wt = job.worktreePath, fm.fileExists(atPath: wt) {
            try? fm.removeItem(atPath: wt)
        }
        for run in job.agentRuns {
            if let wt = run.worktreePath, fm.fileExists(atPath: wt) {
                try? fm.removeItem(atPath: wt)
            }
        }
        await gitManager.pruneStaleWorktrees(repoID: job.repoID)
        try await store.replaceFindings(for: id, findings: [])
        try await store.saveDiffs(jobID: id, files: [])

        job.status = .queued
        job.activeStage = "Re-run queued (fresh pull + verify prior comments)"
        job.errorMessage = nil
        job.adjudicatorSummary = nil
        job.gateStatus = nil
        job.riskScore = nil
        job.coverageScore = nil
        job.findingsCount = 0
        job.criticalCount = 0
        job.highCount = 0
        job.worktreePath = nil
        job.worktreeBytes = 0
        job.completedAt = nil
        job.updatedAt = Date()
        for idx in job.agentRuns.indices {
            job.agentRuns[idx].status = .queued
            job.agentRuns[idx].attempt += 1
            job.agentRuns[idx].errorMessage = nil
            job.agentRuns[idx].reviewChecks = nil
            job.agentRuns[idx].worktreePath = nil
            job.agentRuns[idx].startedAt = nil
            job.agentRuns[idx].finishedAt = nil
            job.agentRuns[idx].durationMs = 0
        }
        try await store.upsertJob(job)
        try await store.appendEvent(
            kind: "job.rerun",
            jobID: id,
            message: priorFindings.isEmpty
                ? "Re-queued \(job.pr.repoName)#\(job.pr.prNumber) for a fresh pull."
                : "Re-queued \(job.pr.repoName)#\(job.pr.prNumber) to verify \(priorFindings.count) prior comment(s)."
        )
        await pumpQueue()
        return job
    }

    public func retryAgent(jobID: String, agentRunID: String) async throws -> ReviewJob {
        guard var job = try await store.getJob(id: jobID) else {
            throw IPCError.remote(code: -32004, message: "Job not found: \(jobID)")
        }
        guard paths.mode == .demo else {
            throw IPCError.remote(code: -32004, message: "Submit a new review to rerun live specialists.")
        }
        guard let idx = job.agentRuns.firstIndex(where: { $0.id == agentRunID }) else {
            throw IPCError.remote(code: -32004, message: "Agent run not found: \(agentRunID)")
        }
        job.agentRuns[idx].status = .running
        job.agentRuns[idx].attempt += 1
        job.agentRuns[idx].errorMessage = nil
        job.agentRuns[idx].startedAt = Date()
        job.updatedAt = Date()
        try await store.upsertJob(job)

        let spanClock = OTLPExporter.SpanClock()
        try? await Task.sleep(nanoseconds: 120_000_000)

        job.agentRuns[idx].status = .succeeded
        job.agentRuns[idx].finishedAt = Date()
        job.agentRuns[idx].durationMs = 120
        job.agentRuns[idx].inputTokens += 1850
        job.agentRuns[idx].outputTokens += 340
        job.agentRuns[idx].estimatedCostUSD += 0.008
        job.estimatedCostUSD = job.agentRuns.reduce(0) { $0 + $1.estimatedCostUSD }

        if job.agentRuns.allSatisfy({ $0.status == .succeeded }) {
            job.status = job.findingsCount > 0 ? .awaitingApproval : .completed
        }
        job.updatedAt = Date()
        try await store.upsertJob(job)
        try await store.appendEvent(
            kind: "agent.retried",
            jobID: jobID,
            message: "Agent \(job.agentRuns[idx].role.displayName) succeeded on attempt \(job.agentRuns[idx].attempt)."
        )

        let settings = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        if settings.telemetry.enabled {
            let auth = try? secrets.getSecret(for: "telemetry.auth")
            await otlp.export(
                spans: [
                    OTLPExporter.SpanRecord(
                        name: "reviewops.agent.retry",
                        startNanos: spanClock.startNanos,
                        endNanos: spanClock.startNanos + spanClock.elapsedNanos,
                        statusOK: true,
                        attributes: [
                            "reviewops.agent_role": SpecialistRole.starterRoles.contains(job.agentRuns[idx].role) ? job.agentRuns[idx].role.rawValue : "custom",
                            "reviewops.agent_kind": job.agentRuns[idx].agentKind.rawValue,
                            "reviewops.attempt": String(job.agentRuns[idx].attempt),
                            "reviewops.duration_ms": "120",
                        ]
                    )
                ],
                config: settings.telemetry,
                authHeader: auth
            )
        }
        return job
    }

    public func publishFindings(_ request: PublishRequest) async throws -> PublishResult {
        guard var job = try await store.getJob(id: request.jobID) else {
            throw IPCError.remote(code: -32004, message: "Job not found: \(request.jobID)")
        }
        let settings = try await store.loadSettings()
        let repo = try await store.getRepository(id: job.repoID)
        var blocked: [String] = []
        var previews: [String] = []
        var published = 0
        var skippedDupes = 0

        if !request.humanApproved {
            guard settings.limits.unattendedPublishEnabled, repo?.unattendedPublishAllowed == true else {
                blocked.append("Unattended publish requires both global opt-in and numeric repo_id allowlist.")
                return PublishResult(jobID: request.jobID, publishedCount: 0, skippedDuplicates: 0, blockedReasons: blocked, sanitizedPreviews: [], dryRun: request.dryRun)
            }
            if job.pr.isFork {
                blocked.append("Blocked unattended publish on external fork PR.")
                return PublishResult(jobID: request.jobID, publishedCount: 0, skippedDuplicates: 0, blockedReasons: blocked, sanitizedPreviews: [], dryRun: request.dryRun)
            }
            if job.pr.isDraft {
                blocked.append("Blocked unattended publish on draft PR.")
                return PublishResult(jobID: request.jobID, publishedCount: 0, skippedDuplicates: 0, blockedReasons: blocked, sanitizedPreviews: [], dryRun: request.dryRun)
            }
        }

        let allFindings = try await store.listFindings(jobID: request.jobID)
        let selected = allFindings.filter { request.findingIDs.isEmpty || request.findingIDs.contains($0.id) }
        var githubComments: [GitHubAPIClient.ReviewCommentInput] = []
        var postedFindings: [Finding] = []
        var postedMarkers: [String] = []

        for var finding in selected {
            if paths.mode != .demo && !finding.evidence.verifiedInDiff {
                blocked.append("Finding \(finding.id) could not be matched to the diff. Validate the location before saving.")
                continue
            }
            if published >= settings.limits.maxAutoCommentsPerPR && !request.humanApproved {
                blocked.append("Circuit breaker hit: maxAutoCommentsPerPR (\(settings.limits.maxAutoCommentsPerPR)).")
                break
            }
            let marker = OutboundSanitizer.idempotencyMarker(
                repoID: job.repoID,
                prNumber: job.pr.prNumber,
                headSHA: job.pr.headSHA,
                findingID: finding.id
            )
            if try await store.hasPublished(idemKey: marker) {
                skippedDupes += 1
                continue
            }
            let raw = "**[\(finding.severity.displayName.uppercased())] \(finding.title)**\n\n\(finding.summary)\n\nRecommendation: \(finding.recommendation)"
            let (sanitized, hadSecret) = OutboundSanitizer.sanitizeOutboundComment(raw, idempotencyMarker: marker)
            if hadSecret {
                blocked.append("Secret detected & redacted before publish for finding \(finding.id).")
            }
            previews.append(sanitized)
            if !request.dryRun {
                if request.postToProvider && paths.mode != .demo && (job.pr.provider == .github || job.pr.provider == .gitlab) {
                    githubComments.append(.init(path: finding.filePath, line: finding.lineNumber, body: sanitized))
                    postedFindings.append(finding)
                    postedMarkers.append(marker)
                } else {
                    try await store.recordPublished(idemKey: marker, jobID: job.id, findingID: finding.id, headSHA: job.pr.headSHA)
                    finding.status = .published
                    try await store.upsertFinding(finding)
                    try await store.recordAudit(action: "publish.comment", target: "\(job.pr.repoName)#\(job.pr.prNumber)", detail: "marker=\(marker)")
                }
            }
            published += 1
        }

        if !request.dryRun && request.postToProvider && !githubComments.isEmpty {
            let allIntegrations = (try? await store.listIntegrations()) ?? []
            if job.pr.provider == .gitlab {
                let glInt = allIntegrations.first { config in
                    guard config.provider == .gitlab, config.enabled else { return false }
                    return true
                }
                let glBase = glInt?.baseURL ?? "https://gitlab.com/api/v4"
                let token = glInt?.readCredentialRef.flatMap { try? secrets.getSecret(for: $0) } ?? ""
                guard !token.isEmpty else {
                    blocked.append("No connected GitLab token found. Connect GitLab in Integrations to post comments directly to MR !\(job.pr.prNumber).")
                    return PublishResult(jobID: request.jobID, publishedCount: 0, skippedDuplicates: skippedDupes, blockedReasons: blocked, sanitizedPreviews: previews, dryRun: request.dryRun)
                }
                for (idx, var finding) in postedFindings.enumerated() {
                    let marker = postedMarkers[idx]
                    let noteBody = "`\(finding.filePath):\(finding.lineNumber)`\n\n\(githubComments[idx].body)"
                    let url = try await githubClient.postGitLabMRNote(baseURL: glBase, projectPath: job.pr.repoName, mrIID: job.pr.prNumber, body: noteBody, token: token)
                    try await store.recordPublished(idemKey: marker, jobID: job.id, findingID: finding.id, headSHA: job.pr.headSHA)
                    finding.status = .published
                    try await store.upsertFinding(finding)
                    try await store.recordAudit(action: "publish.gitlab_mr_comment", target: "\(job.pr.repoName)!\(job.pr.prNumber)", detail: "marker=\(marker) url=\(url ?? "ok")")
                }
            } else {
                let ghInt = allIntegrations.first { config in
                    guard config.provider == .github, config.enabled, let host = URL(string: config.baseURL)?.host?.lowercased() else { return false }
                    return job.pr.host == "github.com" ? host == "api.github.com" : host == job.pr.host
                }
                let githubBase = ghInt?.baseURL ?? "https://api.github.com"
                let token = ghInt?.readCredentialRef.flatMap { try? secrets.getSecret(for: $0) } ?? ""
                guard !token.isEmpty else {
                    blocked.append("No connected GitHub token found. Connect GitHub in Integrations (repo scope) to post comments directly to PR #\(job.pr.prNumber).")
                    return PublishResult(jobID: request.jobID, publishedCount: 0, skippedDuplicates: skippedDupes, blockedReasons: blocked, sanitizedPreviews: previews, dryRun: request.dryRun)
                }
                let reviewURL = try await githubClient.postPRReviewComments(
                    baseURL: githubBase,
                    ownerRepo: job.pr.repoName,
                    number: job.pr.prNumber,
                    commitSHA: job.pr.headSHA,
                    comments: githubComments,
                    token: token
                )
                for (idx, var finding) in postedFindings.enumerated() {
                    let marker = postedMarkers[idx]
                    try await store.recordPublished(idemKey: marker, jobID: job.id, findingID: finding.id, headSHA: job.pr.headSHA)
                    finding.status = .published
                    try await store.upsertFinding(finding)
                    try await store.recordAudit(action: "publish.github_pr_comment", target: "\(job.pr.repoName)#\(job.pr.prNumber)", detail: "marker=\(marker) url=\(reviewURL ?? "ok")")
                }
            }
        }

        if !request.dryRun && published > 0 {
            if job.status == .awaitingApproval || job.status == .completed {
                job.status = .published
            }
            job.updatedAt = Date()
            try await store.upsertJob(job)
            let dest = request.postToProvider ? "Posted \(published) comment(s) to GitHub PR #\(job.pr.prNumber)." : "Saved \(published) comments locally."
            try await store.appendEvent(kind: "review.published", jobID: job.id, message: "\(dest) Skipped \(skippedDupes) duplicates.")
        }

        return PublishResult(
            jobID: request.jobID,
            publishedCount: published,
            skippedDuplicates: skippedDupes,
            blockedReasons: blocked,
            sanitizedPreviews: previews,
            dryRun: request.dryRun
        )
    }

    public func pumpQueue() async {
        guard !paused else { return }
        let settings = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        let maxConcurrent = max(1, settings.limits.maxConcurrentReviews)
        guard runningTaskCount < maxConcurrent else { return }

        let jobs = (try? await store.listJobs()) ?? []
        let queued = jobs.filter { $0.status == .queued }
        let slots = maxConcurrent - runningTaskCount
        for job in queued.prefix(slots) {
            runningTaskCount += 1
            powerMonitor.updateSleepAssertion(enabledByUser: settings.limits.preventSleepWhileActive, hasActiveJobs: true)
            Task {
                await self.executeJob(job)
            }
        }
    }

    private struct LiveRoleResult: Sendable {
        let index: Int
        let outcome: LiveAgentRunner.RunOutcome?
        let error: String?
        let durationMs: Int
    }

    private func runLiveRole(
        index: Int, job: ReviewJob, role: SpecialistRole, kind: AgentKind,
        rawDiff: String, diffFiles: [DiffFile], worktree: String, instructions: String,
        integrations: [IntegrationConfig], settings: AppSettingsSnapshot
    ) async -> LiveRoleResult {
        let limit = max(1, min(16, settings.limits.maxConcurrentAgents))
        while activeAgents >= limit {
            await withCheckedContinuation { agentWaiters.append($0) }
        }
        activeAgents += 1
        defer {
            activeAgents -= 1
            if !agentWaiters.isEmpty { agentWaiters.removeFirst().resume() }
        }
        guard !Task.isCancelled, !cancelledJobs.contains(job.id) else {
            return LiveRoleResult(index: index, outcome: nil, error: "Review cancelled.", durationMs: 0)
        }
        let started = DispatchTime.now().uptimeNanoseconds
        do {
            let worktreeURL = URL(fileURLWithPath: worktree)
            try await gitManager.validateReviewWorktree(at: worktreeURL, expectedHead: job.pr.headSHA)
            // Independent runtime actor per worker. The global permit above bounds CLI processes
            // and model requests across all concurrently running review jobs.
            let runner = LiveAgentRunner()
            let repoIntel = try? await store.getRepoIntelligence(repoID: job.repoID)
            let repoContext = ReviewContext.repositorySummary(intel: repoIntel, root: worktreeURL)
            let outcome = try await runner.runSpecialist(
                jobID: job.id, role: role, agentKind: kind, pr: job.pr,
                rawDiff: rawDiff, diffFiles: diffFiles, worktreePath: worktree,
                skillMarkdown: instructions, integrations: integrations, secrets: secrets,
                manualToolOverrides: settings.manualToolOverrides,
                selectedGatewayID: settings.selectedGatewayID,
                cliModel: settings.runtimeModelOverrides?[kind.rawValue],
                autoRouteModels: settings.effectiveAutoDetectors.autoRouteModelsByChange,
                highRiskSurface: (job.riskReasons ?? []).contains(where: {
                    $0.contains("Authentication") || $0.contains("Kubernetes") || $0.contains("Database") || $0.contains("Financial") || $0.contains("Concurrent")
                }),
                repoContext: repoContext,
                previousFindingsContext: job.previousFindingsSummary
            )
            try await gitManager.validateReviewWorktree(at: worktreeURL, expectedHead: job.pr.headSHA)
            return LiveRoleResult(index: index, outcome: outcome, error: nil, durationMs: outcome.durationMs)
        } catch {
            return LiveRoleResult(index: index, outcome: nil, error: error.localizedDescription, durationMs: Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000))
        }
    }

    private func executeJob(_ initialJob: ReviewJob) async {
        defer {
            runningTaskCount = max(0, runningTaskCount - 1)
            Task {
                let s = (try? await self.store.loadSettings()) ?? AppSettingsSnapshot()
                self.powerMonitor.updateSleepAssertion(enabledByUser: s.limits.preventSleepWhileActive, hasActiveJobs: self.runningTaskCount > 0)
                await self.pumpQueue()
            }
        }

        if cancelledJobs.contains(initialJob.id) { return }
        var job = initialJob
        let spanClock = OTLPExporter.SpanClock()

        job.status = .preparing
        job.errorMessage = nil
        job.activeStage = "Fetching Context & Preparing Worktree"
        job.updatedAt = Date()
        try? await store.upsertJob(job)

        // If backed by a real local git repository path, create an isolated bare mirror & worktree!
        if let localPath = job.pr.localRepoPath {
            do {
                guard FileManager.default.fileExists(atPath: localPath) else {
                    throw GitWorktreeError.commandFailed("The selected local repository does not exist.")
                }
                _ = try await gitManager.ensureBareMirror(repoID: job.repoID, remoteURL: localPath)
                let wtURL = try await gitManager.createDetachedWorktree(repoID: job.repoID, jobID: job.id, commitish: "HEAD")
                job.worktreePath = wtURL.path
                job.worktreeBytes = AppPaths.directorySizeBytes(at: wtURL)
                let intel = try await gitManager.extractRepositoryIntelligence(repoID: job.repoID)
                try await store.upsertRepoIntelligence(intel)
            } catch {
                job.errorMessage = error.localizedDescription
            }
        }

        var fetchedRealGitHubDiff = false
        var realRawDiff = ""
        var realDiffFiles: [DiffFile] = []
        var realChangedPaths: [String] = []
        let allIntegrations = (try? await store.listIntegrations()) ?? []
        let isDemoFixtureURL = paths.mode == .demo || (paths.mode == .dev && job.pr.localRepoPath != nil && job.pr.repoName == "acme/sample-repo")

        // Public GitHub PRs can be reviewed without credentials. Only reuse a configured
        // GitHub credential for the host it belongs to.
        let ghInt = allIntegrations.first { config in
            guard config.provider == .github, config.enabled, let host = URL(string: config.baseURL)?.host?.lowercased() else { return false }
            return job.pr.host == "github.com" ? host == "api.github.com" : host == job.pr.host
        }
        let githubBase = ghInt?.baseURL ?? (job.pr.host == "github.com" ? "https://api.github.com" : nil)
        let token = ghInt?.readCredentialRef.flatMap { try? secrets.getSecret(for: $0) } ?? ""
        if job.pr.provider == .github && !isDemoFixtureURL,
           let githubBase, job.pr.repoName.contains("/")
        {
            do {
                job.activeStage = "Fetching GitHub Metadata & Diff"
                try? await store.upsertJob(job)
                let meta = try await githubClient.fetchPRMetadata(
                    baseURL: githubBase,
                    ownerRepo: job.pr.repoName,
                    number: job.pr.prNumber,
                    token: token
                )
                job.pr.title = meta.title
                job.pr.description = meta.description
                job.pr.author = meta.userLogin
                job.pr.headBranch = meta.headRef
                job.pr.headSHA = meta.headSHA
                job.pr.baseBranch = meta.baseRef
                job.pr.isDraft = meta.isDraft
                job.pr.isFork = meta.isFork

                let rawDiff = try await githubClient.fetchPRDiff(
                    baseURL: githubBase,
                    ownerRepo: job.pr.repoName,
                    number: job.pr.prNumber,
                    token: token
                )
                realRawDiff = rawDiff
                let parsedFiles = DiffEngine.parseUnifiedDiff(rawDiff)
                if !parsedFiles.isEmpty {
                    realDiffFiles = parsedFiles
                    try await store.saveDiffs(jobID: job.id, files: parsedFiles)
                    realChangedPaths = parsedFiles.map(\.path)
                    let adaptive = RiskAdaptiveSelector.selectReviewers(forPaths: realChangedPaths)
                    job.riskReasons = adaptive.reasons

                }

                // Real bare mirror clone + isolated detached PR worktree checkout!
                job.activeStage = "Cloning Mirror & Isolated Worktree"
                try? await store.upsertJob(job)
                let wtURL = try await gitManager.cloneAndCheckoutGitHubPR(
                    repoID: job.repoID,
                    ownerRepo: job.pr.repoName,
                    prNumber: job.pr.prNumber,
                    jobID: job.id,
                    host: job.pr.host,
                    bearerToken: token
                )
                let checkedOutSHA = try await gitManager.checkedOutHead(at: wtURL)
                guard checkedOutSHA == job.pr.headSHA, !realDiffFiles.isEmpty else {
                    throw ProviderError.toctouMismatch("The checked out revision or diff does not match the review target.")
                }
                fetchedRealGitHubDiff = true
                job.worktreePath = wtURL.path
                job.worktreeBytes = AppPaths.directorySizeBytes(at: wtURL)
                if let intel = try? await gitManager.extractRepositoryIntelligence(repoID: job.repoID, commitish: "refs/reviewops/pr-\(job.pr.prNumber)") {
                    try? await store.upsertRepoIntelligence(intel)
                }
                if var repoRec = try? await store.getRepository(id: job.repoID) {
                    repoRec.activeWorktrees += 1
                    repoRec.diskUsageBytes = AppPaths.directorySizeBytes(at: paths.reposURL.appendingPathComponent("\(job.repoID).git")) + job.worktreeBytes
                    repoRec.lastSyncedAt = Date()
                    try? await store.upsertRepository(repoRec)
                }
            } catch {
                job.errorMessage = "Could not fetch or verify the GitHub diff and worktree: \(error.localizedDescription)"
            }
        }

        if !fetchedRealGitHubDiff && (!isDemoFixtureURL || job.errorMessage != nil) {
            job.status = .failed
            job.gateStatus = "INCOMPLETE"
            job.activeStage = "No reviewable diff"
            job.errorMessage = job.errorMessage ?? "A live review requires a supported GitHub PR diff and a matching checkout."
            job.adjudicatorSummary = "No live agent ran. This change has not been reviewed."
            job.completedAt = Date()
            job.updatedAt = Date()
            job.coverageScore = 0
            for idx in job.agentRuns.indices { job.agentRuns[idx].status = .failed; job.agentRuns[idx].errorMessage = job.errorMessage }
            try? await store.upsertJob(job)
            _ = try? await store.appendEvent(kind: "review.incomplete", jobID: job.id, message: "Review could not prepare a live diff.")
            return
        }

        job.status = .running
        job.activeStage = fetchedRealGitHubDiff ? "Running Live Specialist Agents" : "Running specialist reviews"
        job.updatedAt = Date()
        try? await store.upsertJob(job)

        let settingsSnapshot = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        let catalog = (try? SkillPackLoader.catalog(from: paths.skillsURL)) ?? SkillCatalogSnapshot(skills: [])
        let activeSkills = Dictionary(uniqueKeysWithValues: catalog.skills.filter(\.enabled).map { (SpecialistRole(rawValue: $0.id), $0) })
        // Auto mode resolves relevant user-installed reviewers after a real diff is available.
        if fetchedRealGitHubDiff, job.profileName.hasPrefix("Auto") {
            let routed = RiskAdaptiveSelector.plan(
                forPaths: realChangedPaths,
                purpose: settingsSnapshot.reviewPurpose,
                isFork: job.pr.isFork,
                rawDiff: realRawDiff,
                detectors: settingsSnapshot.effectiveAutoDetectors,
                customSkills: catalog.skills
            )
            let chosen = routed.roles.filter { activeSkills[$0] != nil }
            if !chosen.isEmpty {
                let runtime = job.agentRuns.first?.agentKind ?? .builtInNoShell
                job.agentRuns = chosen.map { role in
                    AgentRun(id: "ar-\(job.id)-\(role.rawValue)", jobID: job.id, role: role, agentKind: runtime)
                }
                job.riskReasons = routed.reasons
            }
        }
        var collectedFindings: [Finding] = []
        var usedRuntimeLabels: Set<String> = []
        var liveFailures = 0

        if fetchedRealGitHubDiff {
            let limit = max(1, min(16, settingsSnapshot.limits.maxConcurrentAgents))
            let snapshot = job
            var startIndex = 0
            while startIndex < job.agentRuns.count {
                if cancelledJobs.contains(job.id) { return }
                let endIndex = min(job.agentRuns.count, startIndex + limit)
                var prepared: [(Int, SpecialistRole, AgentKind, String, String)] = []
                for idx in startIndex..<endIndex {
                    let role = job.agentRuns[idx].role
                    guard let skill = activeSkills[role], let markdown = skill.bodyMarkdown else {
                        liveFailures += 1
                        job.agentRuns[idx].status = .failed
                        job.agentRuns[idx].finishedAt = Date()
                        job.agentRuns[idx].errorMessage = "The selected skill was removed, disabled, or invalid before execution."
                        continue
                    }
                    do {
                        let isolated = try await gitManager.createDetachedWorktree(
                            repoID: job.repoID, jobID: job.agentRuns[idx].id, commitish: job.pr.headSHA
                        )
                        job.agentRuns[idx].worktreePath = isolated.path
                        job.agentRuns[idx].status = .running
                        job.agentRuns[idx].startedAt = Date()
                        let instructions = "Severity guidance: \(skill.defaultSeverity.rawValue). Assess actual impact independently.\n\n" + markdown
                        prepared.append((idx, role, job.agentRuns[idx].agentKind, isolated.path, instructions))
                    } catch {
                        liveFailures += 1
                        job.agentRuns[idx].status = .failed
                        job.agentRuns[idx].finishedAt = Date()
                        job.agentRuns[idx].errorMessage = error.localizedDescription
                    }
                }
                job.updatedAt = Date()
                try? await store.upsertJob(job)
                _ = try? await store.appendEvent(kind: "agent.batch.started", jobID: job.id, message: "Started \(prepared.count) specialist review(s) with independent worktrees.")
                let diff = realRawDiff
                let files = realDiffFiles
                await withTaskGroup(of: LiveRoleResult.self) { group in
                    for (idx, role, kind, worktree, instructions) in prepared {
                        group.addTask {
                            await self.runLiveRole(
                                index: idx, job: snapshot, role: role, kind: kind,
                                rawDiff: diff, diffFiles: files, worktree: worktree, instructions: instructions,
                                integrations: allIntegrations, settings: settingsSnapshot
                            )
                        }
                    }
                    for await result in group {
                        if cancelledJobs.contains(job.id) { group.cancelAll(); continue }
                        let idx = result.index
                        job.agentRuns[idx].finishedAt = Date()
                        if let outcome = result.outcome {
                            let validationError = outcome.review.validationIssue
                            job.agentRuns[idx].status = validationError == nil ? .succeeded : .failed
                            if validationError != nil { liveFailures += 1 }
                            job.agentRuns[idx].durationMs = outcome.durationMs
                            job.agentRuns[idx].runtimeLabel = outcome.runtimeLabel
                            job.agentRuns[idx].inputTokens = outcome.inputTokens
                            job.agentRuns[idx].outputTokens = outcome.outputTokens
                            job.agentRuns[idx].estimatedCostUSD = outcome.estimatedCostUSD
                            job.agentRuns[idx].reviewChecks = outcome.review.checks
                            job.agentRuns[idx].errorMessage = validationError
                            dailyCostUsedUSD += outcome.estimatedCostUSD
                            usedRuntimeLabels.insert(outcome.runtimeLabel)
                            collectedFindings.append(contentsOf: outcome.findings)
                        } else {
                            liveFailures += 1
                            job.agentRuns[idx].status = .failed
                            job.agentRuns[idx].errorMessage = result.error
                            job.agentRuns[idx].durationMs = result.durationMs
                        }
                        job.updatedAt = Date()
                        try? await store.upsertJob(job)
                        _ = try? await store.appendEvent(kind: "agent.finished", jobID: job.id, message: "Specialist \(job.agentRuns[idx].role.displayName) \(job.agentRuns[idx].status.rawValue).")
                    }
                }
                if cancelledJobs.contains(job.id) { return }
                startIndex = endIndex
            }
        } else {
            // Explicit offline fixture execution. Never used for a real unresolved PR.
            for idx in job.agentRuns.indices {
                if cancelledJobs.contains(job.id) { return }
                job.agentRuns[idx].status = .running
                job.agentRuns[idx].startedAt = Date()
                job.updatedAt = Date()
                try? await store.upsertJob(job)
                try? await Task.sleep(nanoseconds: 80_000_000)
                if cancelledJobs.contains(job.id) { return }
                job.agentRuns[idx].status = .succeeded
                job.agentRuns[idx].finishedAt = Date()
                job.agentRuns[idx].durationMs = 80
                job.agentRuns[idx].inputTokens = 0
                job.agentRuns[idx].outputTokens = 0
                job.agentRuns[idx].estimatedCostUSD = 0
                job.updatedAt = Date()
                try? await store.upsertJob(job)
            }
        }

        let deduped = OutboundSanitizer.deduplicateFindings(collectedFindings)
        do {
            try await store.replaceFindings(for: job.id, findings: deduped)
            if fetchedRealGitHubDiff && !realRawDiff.isEmpty {
                let enriched = DiffEngine.parseUnifiedDiff(realRawDiff, findings: deduped)
                try await store.saveDiffs(jobID: job.id, files: enriched)
            }
        } catch {
            job.status = .failed
            job.gateStatus = "INCOMPLETE"
            job.activeStage = "Failed to save review results"
            job.errorMessage = "Review results could not be saved. Check available disk space and database access, then rerun."
            job.adjudicatorSummary = job.errorMessage
            job.completedAt = Date()
            job.updatedAt = Date()
            try? await store.upsertJob(job)
            _ = try? await store.appendEvent(kind: "review.failed", jobID: job.id, message: job.errorMessage ?? "Storage failure")
            return
        }
        job.findingsCount = deduped.count
        job.criticalCount = deduped.filter { $0.severity == .critical }.count
        job.highCount = deduped.filter { $0.severity == .high }.count
        job.estimatedCostUSD = job.agentRuns.reduce(0) { $0 + $1.estimatedCostUSD }
        job.coverageScore = fetchedRealGitHubDiff && !job.agentRuns.isEmpty ? Int(Double(job.agentRuns.count - liveFailures) / Double(job.agentRuns.count) * 100) : 0
        if liveFailures == job.agentRuns.count {
            job.gateStatus = "FAILED"
            job.riskScore = nil
            job.errorMessage = job.agentRuns.compactMap(\.errorMessage).first ?? "No specialist completed validation."
            job.adjudicatorSummary = "All selected specialists failed validation or execution. Inspect Reviewer Results for the exact errors, then submit a new review."
            job.activeStage = "Review failed"
            job.status = .failed
        } else if liveFailures > 0 {
            job.gateStatus = job.criticalCount > 0 ? "BLOCKED" : "INCOMPLETE"
            job.riskScore = nil
            job.errorMessage = "\(liveFailures) of \(job.agentRuns.count) specialists failed execution or validation. Inspect Reviewer Results and rerun."
            job.adjudicatorSummary = "Incomplete review: \(deduped.count) finding(s) retained. \(job.agentRuns.count - liveFailures)/\(job.agentRuns.count) specialists completed validation."
            job.activeStage = "Partial review — resubmit to retry"
            job.status = .partialFailure
        } else {
            job.gateStatus = job.criticalCount > 0 ? "BLOCKED" : (job.findingsCount > 0 ? "NEEDS_REVIEW" : "NO_FINDINGS")
            job.riskScore = job.criticalCount > 0 ? 84 : (job.findingsCount > 0 ? 56 : 18)
            if fetchedRealGitHubDiff {
                let wtNote = job.worktreePath != nil ? " · isolated worktree checked out" : ""
                let chunkPlan = DiffEngine.planReviewChunks(rawDiff: realRawDiff)
                let chunkNote = chunkPlan.summaryNote.map { " · \($0)" } ?? ""
                let anchored = deduped.filter { $0.evidence.verifiedInDiff }.count
                let checks = job.agentRuns.flatMap { $0.reviewChecks ?? [] }
                let mismatches = checks.filter { $0.verdict == .mismatch }.count
                job.adjudicatorSummary = "Live Review (\(usedRuntimeLabels.joined(separator: ", "))): \(realChangedPaths.count) changed file(s)\(wtNote)\(chunkNote). \(checks.count) static behavior checks, \(mismatches) reported mismatches, \(anchored)/\(deduped.count) findings matched to added lines. Repository tests were not executed. Human validation required."
            } else {
                job.gateStatus = "SIMULATED"
                job.adjudicatorSummary = "Offline fixture execution. No live model was called."
            }
            job.activeStage = !fetchedRealGitHubDiff ? "Demo complete" : (job.findingsCount > 0 ? "Awaiting Human Approval" : "Review complete · no findings")
            job.status = job.findingsCount > 0 ? .awaitingApproval : .completed
        }
        job.completedAt = Date()
        job.updatedAt = Date()
        do {
            try await store.upsertJob(job)
        } catch {
            _ = try? await store.appendEvent(kind: "review.failed", jobID: job.id, message: "Could not persist final review status.")
            return
        }
        let incomplete = job.status == .failed || job.status == .partialFailure
        _ = try? await store.appendEvent(kind: incomplete ? "review.failed" : "review.completed", jobID: job.id, message: "Review finished with status \(job.status.displayName).")

        let settings = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        if settings.limits.notificationsEnabled {
            // Privacy-safe notification: NEVER include repo names, PR titles, or findings
            onNotification?(incomplete ? "Review Incomplete" : "Review Complete", incomplete ? "A review needs attention in ACRev." : "1 review finished and is ready in ACRev.")
        }

        if settings.telemetry.enabled {
            let auth = try? secrets.getSecret(for: "telemetry.auth")
            let totalIn = job.agentRuns.reduce(0) { $0 + $1.inputTokens }
            let totalOut = job.agentRuns.reduce(0) { $0 + $1.outputTokens }
            let elapsed = spanClock.elapsedNanos
            let durationMs = max(1, Int(elapsed / 1_000_000))
            let source = OTLPExporter.sourceCategory(job.triggerSource)
            let attrs: [String: String] = [
                "reviewops.job_status": job.status.rawValue,
                "reviewops.gate_status": job.gateStatus ?? "UNKNOWN",
                "reviewops.findings_count": String(job.findingsCount),
                "reviewops.duration_ms": String(durationMs),
                "reviewops.trigger_source": source,
                "reviewops.execution_mode": fetchedRealGitHubDiff ? "github_live" : "simulated",
                "reviewops.input_tokens": String(totalIn),
                "reviewops.output_tokens": String(totalOut),
                "reviewops.worktree_isolated": job.worktreePath != nil ? "true" : "false",
            ]
            await otlp.export(
                spans: [
                    OTLPExporter.SpanRecord(
                        name: "reviewops.job.execute",
                        startNanos: spanClock.startNanos,
                        endNanos: spanClock.startNanos + elapsed,
                        statusOK: !incomplete,
                        attributes: attrs
                    )
                ],
                config: settings.telemetry,
                authHeader: auth
            )
            await otlp.exportLogs(
                logs: [
                    OTLPExporter.LogRecord(
                        severityText: incomplete ? "ERROR" : "INFO",
                        severityNumber: incomplete ? 17 : 9,
                        body: "ACRev completed job with status=\(job.status.rawValue) findings=\(job.findingsCount) source=\(source)",
                        attributes: attrs
                    )
                ],
                config: settings.telemetry,
                authHeader: auth
            )
        }
    }

    public func buildDoctorReport() async -> DoctorReport {
        let settings = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        let tools = EnvironmentDiscovery.discover(
            tools: ["git", "gh", "glab", "agy", "codex", "claude", "gemini", "opencode", "ollama"],
            manualOverrides: settings.manualToolOverrides
        )
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x86_64"
        #endif

        let schemaV = (try? await store.schemaVersion()) ?? 0
        let checks: [DoctorCheck] = [
            DoctorCheck(
                name: "Architecture",
                passed: arch == "arm64",
                summary: "Running on \(arch) (\(osVersion)).",
                remediation: arch == "arm64" ? nil : "This build requires an arm64 Mac."
            ),
            DoctorCheck(
                name: "SQLite Storage",
                passed: schemaV == SQLiteStore.currentSchemaVersion,
                summary: "WAL + fullfsync + secure_delete enabled (schema v\(schemaV))."
            ),
            DoctorCheck(
                name: "IPC Socket Path",
                passed: paths.socketPath.utf8.count <= 103,
                summary: "\(paths.socketPath) (\(paths.socketPath.utf8.count)/103 bytes)."
            ),
            DoctorCheck(
                name: "Git CLI",
                passed: tools.first(where: { $0.toolName == "git" })?.compatible == true,
                summary: tools.first(where: { $0.toolName == "git" })?.version ?? "git not found",
                remediation: "Install Xcode Command Line Tools or configure a manual git path override."
            ),
            DoctorCheck(
                name: "OTLP Telemetry",
                passed: true,
                summary: settings.telemetry.enabled ? "Enabled → \(settings.telemetry.endpointURL)" : "Disabled (operating cleanly offline)."
            ),
        ]

        return DoctorReport(
            healthy: checks.allSatisfy(\.passed),
            macOSVersion: osVersion,
            architecture: arch,
            checks: checks,
            discoveredTools: tools
        )
    }
}
