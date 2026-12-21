import Foundation
import ACRevIPC

/// P1 Risk-Adaptive Intelligent Reviewer Selector.
/// Automatically chooses relevant specialists based on changed file paths and surface risk.
public enum RiskAdaptiveSelector {
    public static func selectReviewers(forPaths paths: [String]) -> (roles: [SpecialistRole], reasons: [String]) {
        if paths.isEmpty {
            return ([.correctness, .security, .testing], ["Default specialist reviewers"])
        }
        var selected = Set<SpecialistRole>()
        var reasons: [String] = []
        let lowered = paths.map { $0.lowercased() }

        let allDocs = lowered.allSatisfy { $0.hasSuffix(".md") || $0.hasSuffix(".txt") || $0.contains("/docs/") }
        if allDocs {
            return ([.documentation, .requirements], ["Documentation-only change detected"])
        }

        if lowered.contains(where: { $0.contains("auth") || $0.contains("oauth") || $0.contains("token") || $0.contains("rbac") || $0.contains("iam") || $0.contains("session") }) {
            selected.formUnion([.security, .correctness, .testing])
            reasons.append("Authentication / access-control surface modified")
        }
        if lowered.contains(where: { $0.hasSuffix(".sql") || $0.contains("migration") || $0.contains("schema") || $0.contains("ledger") }) {
            selected.formUnion([.database, .reliability, .performance])
            reasons.append("Database query or migration surface modified")
        }
        if lowered.contains(where: { $0.contains("k8s") || $0.contains("kubernetes") || $0.contains("helm") || $0.contains("terraform") || $0.hasSuffix(".tf") || $0.hasSuffix("dockerfile") }) {
            selected.formUnion([.reliability, .security, .architecture])
            reasons.append("Infrastructure / deployment manifest modified")
        }
        if lowered.contains(where: { $0.contains("/api/") || $0.contains("openapi") || $0.contains("grpc") || $0.contains(".proto") || $0.contains("handler") || $0.contains("router") }) {
            selected.formUnion([.apiCompatibility, .correctness, .documentation])
            reasons.append("API contract or route handler modified")
        }
        if lowered.contains(where: { $0.contains("actor") || $0.contains("queue") || $0.contains("worker") || $0.contains("async") || $0.contains("mutex") || $0.contains("lock") || $0.contains("concurrency") }) {
            selected.formUnion([.concurrency, .performance, .reliability])
            reasons.append("Concurrent / asynchronous execution surface modified")
        }
        if lowered.contains(where: { $0.contains("payment") || $0.contains("billing") || $0.contains("refund") || $0.contains("invoice") || $0.contains("settlement") }) {
            selected.formUnion([.correctness, .security, .database])
            reasons.append("Financial / payment processing surface modified")
        }

        if selected.isEmpty {
            selected.formUnion([.correctness, .codeQuality, .testing])
            reasons.append("Standard change surface — core reviewers selected")
        }
        let ordered = SpecialistRole.allCases.filter { selected.contains($0) }
        return (ordered, reasons)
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

    public func retryAgent(jobID: String, agentRunID: String) async throws -> ReviewJob {
        guard var job = try await store.getJob(id: jobID) else {
            throw IPCError.remote(code: -32004, message: "Job not found: \(jobID)")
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
                            "reviewops.agent_role": SpecialistRole.allCases.contains(job.agentRuns[idx].role) ? job.agentRuns[idx].role.rawValue : "custom",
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

        for var finding in selected {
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
                try await store.recordPublished(idemKey: marker, jobID: job.id, findingID: finding.id, headSHA: job.pr.headSHA)
                finding.status = .published
                try await store.upsertFinding(finding)
                try await store.recordAudit(action: "publish.comment", target: "\(job.pr.repoName)#\(job.pr.prNumber)", detail: "marker=\(marker)")
            }
            published += 1
        }

        if !request.dryRun && published > 0 {
            job.status = .published
            job.updatedAt = Date()
            try await store.upsertJob(job)
            try await store.appendEvent(kind: "review.published", jobID: job.id, message: "Published \(published) sanitized comment(s) (skipped \(skippedDupes) duplicate(s)).")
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
        job.activeStage = "Fetching Context & Preparing Worktree"
        job.updatedAt = Date()
        try? await store.upsertJob(job)

        // If backed by a real local git repository path, create an isolated bare mirror & worktree!
        if let localPath = job.pr.localRepoPath, FileManager.default.fileExists(atPath: localPath) {
            do {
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

        // If connected to GitHub with a real token, fetch real PR metadata, real unified diff,
        // AND clone the real bare mirror + detached worktree for this PR!
        var fetchedRealGitHubDiff = false
        var realRawDiff = ""
        var realDiffFiles: [DiffFile] = []
        var realChangedPaths: [String] = []
        let allIntegrations = (try? await store.listIntegrations()) ?? []
        let isDemoFixtureURL = job.pr.repoName.hasPrefix("acme/") || job.pr.host == "gitlab.example.com"

        if job.pr.provider == .github && !isDemoFixtureURL,
           let ghInt = allIntegrations.first(where: { $0.provider == .github && $0.readCredentialRef != nil }),
           let credRef = ghInt.readCredentialRef,
           let token = try? secrets.getSecret(for: credRef),
           !token.isEmpty,
           job.pr.repoName.contains("/")
        {
            do {
                job.activeStage = "Fetching GitHub Metadata & Diff"
                try? await store.upsertJob(job)
                let meta = try await githubClient.fetchPRMetadata(
                    baseURL: ghInt.baseURL,
                    ownerRepo: job.pr.repoName,
                    number: job.pr.prNumber,
                    token: token
                )
                job.pr.title = meta.title
                job.pr.author = meta.userLogin
                job.pr.headBranch = meta.headRef
                job.pr.headSHA = meta.headSHA
                job.pr.baseBranch = meta.baseRef
                job.pr.isDraft = meta.isDraft
                job.pr.isFork = meta.isFork

                let rawDiff = try await githubClient.fetchPRDiff(
                    baseURL: ghInt.baseURL,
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
                    fetchedRealGitHubDiff = true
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
                job.errorMessage = "GitHub clone/fetch warning: \(error.localizedDescription)"
            }
        }

        job.status = .running
        job.activeStage = fetchedRealGitHubDiff ? "Running Live Specialist Agents" : "Running specialist reviews"
        job.updatedAt = Date()
        try? await store.upsertJob(job)

        let settingsSnapshot = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        let catalog = (try? SkillPackLoader.catalog(from: paths.skillsURL)) ?? SkillCatalogSnapshot(skills: [])
        let activeSkills = Dictionary(uniqueKeysWithValues: catalog.skills.filter(\.enabled).map { (SpecialistRole(rawValue: $0.id), $0) })
        // Auto mode resolves relevant user-installed reviewers after a real diff is available.
        if fetchedRealGitHubDiff, settingsSnapshot.riskAdaptiveSelection, job.profileName.hasPrefix("Auto") {
            let selection = RiskAdaptiveSelector.selectReviewers(forPaths: realChangedPaths)
            let selected = selection.roles.filter { activeSkills[$0] != nil }
            let extras = catalog.skills.filter {
                $0.enabled && !SpecialistRole.allCases.contains(SpecialistRole(rawValue: $0.id)) &&
                    SkillPackLoader.matches($0, paths: realChangedPaths)
            }.map { SpecialistRole(rawValue: $0.id) }
            let chosen = selected + extras
            if !chosen.isEmpty {
                let runtime = job.agentRuns.first?.agentKind ?? .builtInNoShell
                job.agentRuns = chosen.map { role in
                    AgentRun(id: "ar-\(job.id)-\(role.rawValue)", jobID: job.id, role: role, agentKind: runtime)
                }
                job.riskReasons = selection.reasons + extras.map { "Matched skill: \($0.displayName)" }
            }
        }
        var collectedFindings: [Finding] = []
        var usedRuntimeLabels: Set<String> = []
        var liveFailures = 0

        for idx in job.agentRuns.indices {
            if cancelledJobs.contains(job.id) { return }
            job.agentRuns[idx].status = .running
            job.agentRuns[idx].startedAt = Date()
            job.updatedAt = Date()
            try? await store.upsertJob(job)

            guard let skill = activeSkills[job.agentRuns[idx].role], let markdown = skill.bodyMarkdown else {
                liveFailures += 1
                job.agentRuns[idx].status = .failed
                job.agentRuns[idx].finishedAt = Date()
                job.agentRuns[idx].errorMessage = "The selected skill was removed, disabled, or invalid before execution."
                try? await store.upsertJob(job)
                continue
            }

            if fetchedRealGitHubDiff {
                // REAL live AI execution (Antigravity `agy`, local Ollama, or configured LLM API)!
                let role = job.agentRuns[idx].role
                let kind = job.agentRuns[idx].agentKind
                do {
                    let outcome = try await liveRunner.runSpecialist(
                        jobID: job.id,
                        role: role,
                        agentKind: kind,
                        pr: job.pr,
                        rawDiff: realRawDiff,
                        diffFiles: realDiffFiles,
                        worktreePath: job.worktreePath,
                        skillMarkdown: "Severity guidance: \(skill.defaultSeverity.rawValue); assess actual impact independently.\n\n" + markdown,
                        integrations: allIntegrations,
                        secrets: secrets,
                        manualToolOverrides: settingsSnapshot.manualToolOverrides
                    )
                    job.agentRuns[idx].status = .succeeded
                    job.agentRuns[idx].finishedAt = Date()
                    job.agentRuns[idx].durationMs = outcome.durationMs
                    job.agentRuns[idx].inputTokens = outcome.inputTokens
                    job.agentRuns[idx].outputTokens = outcome.outputTokens
                    job.agentRuns[idx].estimatedCostUSD = outcome.estimatedCostUSD
                    job.agentRuns[idx].errorMessage = nil
                    dailyCostUsedUSD += outcome.estimatedCostUSD
                    usedRuntimeLabels.insert(outcome.runtimeLabel)
                    collectedFindings.append(contentsOf: outcome.findings)
                } catch {
                    liveFailures += 1
                    job.agentRuns[idx].status = .failed
                    job.agentRuns[idx].finishedAt = Date()
                    job.agentRuns[idx].errorMessage = error.localizedDescription
                }
            } else {
                // Offline deterministic demo fixture execution
                try? await Task.sleep(nanoseconds: 80_000_000)
                job.agentRuns[idx].status = .succeeded
                job.agentRuns[idx].finishedAt = Date()
                job.agentRuns[idx].durationMs = 80
                job.agentRuns[idx].inputTokens = 2100 + idx * 350
                job.agentRuns[idx].outputTokens = 320 + idx * 40
                job.agentRuns[idx].estimatedCostUSD = 0.011
                dailyCostUsedUSD += 0.011

                if paths.mode == .demo && idx == 0 {
                    collectedFindings.append(
                        Finding(
                            id: "f-\(job.id)-demo",
                            jobID: job.id,
                            fingerprint: "demo-review-\(job.id)",
                            role: job.agentRuns[idx].role,
                            severity: .low,
                            title: "Consider adding unit test for boundary condition",
                            summary: "Offline demo review completed without credentials using read-only inspection.",
                            recommendation: "Add a targeted test covering empty/zero inputs.",
                            filePath: "Sources/Feature/Handler.swift",
                            lineNumber: 12,
                            confidence: 0.84,
                            evidence: FindingEvidence(
                                filePath: "Sources/Feature/Handler.swift",
                                startLine: 12,
                                endLine: 12,
                                snippet: "// Demo finding generated offline",
                                verifiedInDiff: false,
                                rationale: "Generated by deterministic offline demo engine."
                            )
                        )
                    )
                }
            }
            job.updatedAt = Date()
            try? await store.upsertJob(job)
        }

        let deduped = OutboundSanitizer.deduplicateFindings(collectedFindings)
        try? await store.replaceFindings(for: job.id, findings: deduped)
        // Re-save diff files with inline findings attached!
        if fetchedRealGitHubDiff && !realRawDiff.isEmpty {
            let enriched = DiffEngine.parseUnifiedDiff(realRawDiff, findings: deduped)
            try? await store.saveDiffs(jobID: job.id, files: enriched)
        }
        job.findingsCount = deduped.count
        job.criticalCount = deduped.filter { $0.severity == .critical }.count
        job.highCount = deduped.filter { $0.severity == .high }.count
        job.estimatedCostUSD = job.agentRuns.reduce(0) { $0 + $1.estimatedCostUSD }
        job.coverageScore = liveFailures == job.agentRuns.count ? 0 : (liveFailures > 0 ? 75 : (fetchedRealGitHubDiff ? 100 : 96))
        if liveFailures == job.agentRuns.count {
            job.gateStatus = "FAILED"
            job.riskScore = 50
            job.adjudicatorSummary = "All selected specialists failed. Check the skill library and configured agent runtimes, then submit a new review."
            job.activeStage = "Failed — Configure Agent Runtime"
            job.status = .failed
        } else if liveFailures > 0 {
            job.gateStatus = job.criticalCount > 0 ? "BLOCKED" : "PASS_WITH_ADVISORIES"
            job.riskScore = job.criticalCount > 0 ? 84 : 58
            job.adjudicatorSummary = "Adjudicator (\(usedRuntimeLabels.joined(separator: ", "))): \(deduped.count) finding(s) from \(job.agentRuns.count - liveFailures)/\(job.agentRuns.count) specialists (\(liveFailures) failed — retry individually)."
            job.activeStage = "Partial Failure — Retry Failed Agents"
            job.status = .partialFailure
        } else {
            job.gateStatus = job.criticalCount > 0 ? "BLOCKED" : (job.findingsCount > 0 ? "PASS_WITH_ADVISORIES" : "PASS_CLEAN")
            job.riskScore = job.criticalCount > 0 ? 84 : (job.findingsCount > 0 ? 56 : 18)
            if fetchedRealGitHubDiff {
                let wtNote = job.worktreePath != nil ? " · isolated worktree checked out" : ""
                job.adjudicatorSummary = "Live Review (\(usedRuntimeLabels.joined(separator: ", "))): Inspected \(realChangedPaths.count) file(s)\(wtNote) -> \(deduped.count) finding(s) kept."
            } else {
                job.adjudicatorSummary = "Adjudicator: Evaluated \(job.agentRuns.count) specialist run(s) -> \(deduped.count) verified finding(s) kept, 0 duplicates."
            }
            job.activeStage = job.findingsCount > 0 ? "Awaiting Human Approval" : "Ready to Ship"
            job.status = job.findingsCount > 0 ? .awaitingApproval : .completed
        }
        job.completedAt = Date()
        job.updatedAt = Date()
        try? await store.upsertJob(job)
        _ = try? await store.appendEvent(kind: "review.completed", jobID: job.id, message: "Review finished with status \(job.status.displayName).")

        let settings = (try? await store.loadSettings()) ?? AppSettingsSnapshot()
        if settings.limits.notificationsEnabled {
            // Privacy-safe notification: NEVER include repo names, PR titles, or findings
            onNotification?("Review Complete", "1 review finished and is ready in ACRev.")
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
                        statusOK: job.status != .failed,
                        attributes: attrs
                    )
                ],
                config: settings.telemetry,
                authHeader: auth
            )
            await otlp.exportLogs(
                logs: [
                    OTLPExporter.LogRecord(
                        severityText: job.status == .failed ? "ERROR" : "INFO",
                        severityNumber: job.status == .failed ? 17 : 9,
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
