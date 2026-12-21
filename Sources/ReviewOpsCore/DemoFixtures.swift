import Foundation
import ReviewOpsIPC

/// Deterministic offline demo workspace fixtures — zero network, zero credentials.
/// Open-source examples only (no corporate hostnames or internal repo names).
public enum DemoFixtures {
    public static let sampleTenPRBatchURLs: [String] = [
        "https://github.com/acme/payments-service/pull/412",
        "https://github.com/acme/payments-service/pull/413",
        "https://github.com/acme/payments-service/pull/414",
        "https://github.com/acme/payments-service/pull/415",
        "https://github.com/acme/auth-gateway/pull/188",
        "https://github.com/acme/auth-gateway/pull/189",
        "https://gitlab.example.com/platform/billing-worker/-/merge_requests/91",
        "https://gitlab.example.com/platform/billing-worker/-/merge_requests/92",
        "https://github.com/acme/exporter-runtime/pull/128",
        "https://github.com/acme/exporter-runtime/pull/129",
    ]

    public static let guidedTourSteps: [(title: String, body: String, section: String)] = [
        (
            "1. Merge Radar & Live Review Activity",
            "Track Needs Attention, Ready to Ship, and In-Flight reviews alongside the animated Git-branch Merge Radar and live running agents.",
            "commandCenter"
        ),
        (
            "2. Risk-Adaptive Review Detail",
            "Inspect stage pipeline progress, gate/risk scores, Adjudicator reconciliation, verified evidence cards with inline diff snippets, and the full 4-column AppKit diff viewer.",
            "reviews"
        ),
        (
            "3. Agent Studio & SKILL.md",
            "Configure all 12 specialist reviewers, choose reviewers per repository, switch agents/models (Native, Codex, Claude Code, Gemini CLI, OpenCode), and edit data-only SKILL.md packs.",
            "agentStudio"
        ),
        (
            "4. Repository Intelligence",
            "Persistent git-native architecture, CODEOWNERS, churn hotspots, and guardrails stored locally in SQLite without vector DB bloat.",
            "repositories"
        ),
        (
            "5. Keyboard-First Control",
            "Press Cmd+K anywhere for the floating Command Palette, Cmd+N to dispatch a 10-PR batch or local diff, and Cmd+, for Settings.",
            "integrations"
        ),
    ]

    public static func defaultReviewers() -> [ReviewerProfile] {
        [
            ReviewerProfile(
                id: "rev-security",
                name: "Security",
                role: .security,
                agentKind: .builtInNoShell,
                description: "AuthN/AuthZ, injection, SSRF, secret leakage, TLS/CORS, and unsafe deserialization.",
                modelID: "claude-sonnet-4.5",
                enforcementMode: "blocking",
                contextScopes: ["ownership", "invariants", "api_contracts", "known_failure_modes"],
                skillMarkdown: """
                # Specialist Skill: Security (`security`)
                Think adversarially about authorization boundaries, untrusted inputs, and secret leakage introduced by the diff.

                ## Check
                1. Injection & untrusted input (SQL, shell, path traversal, template/SSRF, deserialization).
                2. AuthN/AuthZ, RBAC, token scopes, and missing signature verification.
                3. Secrets, PATs, or PII written to logs, errors, metrics, or telemetry.
                """,
                runsCount: 14, caughtCount: 5, avgLatencySec: 42, totalSpendUSD: 1.94, isDefaultSwarm: true
            ),
            ReviewerProfile(
                id: "rev-correctness",
                name: "Correctness",
                role: .correctness,
                agentKind: .externalCodex,
                description: "Logic defects, edge cases, nil/error paths, and behavioral regressions.",
                modelID: "gpt-5-codex",
                enforcementMode: "blocking",
                contextScopes: ["api_contracts", "invariants", "ownership"],
                skillMarkdown: """
                # Specialist Skill: Correctness (`correctness`)
                Trace modified control flow, boundary conditions, and error propagation end to end.
                Flag only defects grounded in concrete reachable inputs from the checked-out worktree.
                """,
                runsCount: 14, caughtCount: 7, avgLatencySec: 51, totalSpendUSD: 2.28, isDefaultSwarm: true
            ),
            ReviewerProfile(
                id: "rev-reliability",
                name: "Reliability",
                role: .reliability,
                agentKind: .externalClaude,
                description: "Failure handling, retries with jitter, timeouts, idempotency, and graceful degradation.",
                modelID: "claude-sonnet-4.5",
                enforcementMode: "advisory",
                contextScopes: ["runbooks", "slo_definitions", "known_failure_modes"],
                skillMarkdown: """
                # Specialist Skill: Reliability (`reliability`)
                Verify timeouts, bounded retries, circuit breakers, and crash/restart safety for I/O and background jobs.
                """,
                runsCount: 9, caughtCount: 2, avgLatencySec: 39, totalSpendUSD: 0.91, isDefaultSwarm: true
            ),
            ReviewerProfile(
                id: "rev-performance",
                name: "Performance",
                role: .performance,
                agentKind: .builtInNoShell,
                description: "Latency regressions, N+1 queries, memory spikes, and main-thread blocking.",
                modelID: "gemini-2.5-pro",
                enforcementMode: "shadow",
                contextScopes: ["slo_definitions", "service_dependencies"],
                skillMarkdown: """
                # Specialist Skill: Performance (`performance`)
                Look for hot-path allocations, N+1 DB calls, unindexed filters, and UI main-thread stalls.
                """,
                runsCount: 6, caughtCount: 1, avgLatencySec: 33, totalSpendUSD: 0.44, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-architecture",
                name: "Architecture",
                role: .architecture,
                agentKind: .builtInNoShell,
                description: "Boundary violations, coupling, ADR compliance, and unnecessary complexity.",
                modelID: "claude-sonnet-4.5",
                enforcementMode: "advisory",
                contextScopes: ["architecture", "adrs", "service_dependencies"],
                skillMarkdown: """
                # Specialist Skill: Architecture (`architecture`)
                Verify clean module boundaries, single responsibility, and consistency with repository ADRs.
                """,
                runsCount: 7, caughtCount: 2, avgLatencySec: 46, totalSpendUSD: 0.58, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-concurrency",
                name: "Concurrency",
                role: .concurrency,
                agentKind: .externalGemini,
                description: "Race conditions, deadlocks, actor isolation, lock ordering, and task cancellation.",
                modelID: "gemini-2.5-pro",
                enforcementMode: "advisory",
                contextScopes: ["invariants", "known_failure_modes"],
                skillMarkdown: """
                # Specialist Skill: Concurrency (`concurrency`)
                Inspect shared mutable state, lock ordering, async cancellation, and Sendable/thread-safety invariants.
                """,
                runsCount: 8, caughtCount: 3, avgLatencySec: 36, totalSpendUSD: 0.62, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-testing",
                name: "Testing",
                role: .testing,
                agentKind: .builtInNoShell,
                description: "Regression coverage, missing negative/edge tests, and brittle mocking.",
                modelID: "gpt-4.1",
                enforcementMode: "shadow",
                contextScopes: ["approved_patterns", "language_skills"],
                skillMarkdown: """
                # Specialist Skill: Testing (`testing`)
                Confirm changed behaviors and security-sensitive branches include focused, deterministic tests.
                """,
                runsCount: 11, caughtCount: 4, avgLatencySec: 28, totalSpendUSD: 0.49, isDefaultSwarm: true
            ),
            ReviewerProfile(
                id: "rev-database",
                name: "Database",
                role: .database,
                agentKind: .builtInNoShell,
                description: "SQL safety, schema migrations, rollback safety, transactions, and data integrity.",
                modelID: "claude-sonnet-4.5",
                enforcementMode: "blocking",
                contextScopes: ["invariants", "deployment_topology"],
                skillMarkdown: """
                # Specialist Skill: Database (`database`)
                Validate parameterized queries, transactional atomicity, migration locks, and backward-compatible rollbacks.
                """,
                runsCount: 5, caughtCount: 2, avgLatencySec: 31, totalSpendUSD: 0.37, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-api",
                name: "API Compatibility",
                role: .apiCompatibility,
                agentKind: .externalOpenCode,
                description: "Breaking API/CLI/schema contracts, versioning, and deprecation safety.",
                modelID: "ollama/qwen3-coder",
                enforcementMode: "advisory",
                contextScopes: ["api_contracts", "adrs"],
                skillMarkdown: """
                # Specialist Skill: API Compatibility (`api_compatibility`)
                Check public endpoints, CLI flags, IPC schemas, and config keys for breaking changes.
                """,
                runsCount: 4, caughtCount: 1, avgLatencySec: 24, totalSpendUSD: 0.00, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-requirements",
                name: "Requirements",
                role: .requirements,
                agentKind: .builtInNoShell,
                description: "Maps linked ticket acceptance criteria to implementation, evidence, and scope creep.",
                modelID: "gpt-4.1",
                enforcementMode: "advisory",
                contextScopes: ["ownership", "approved_patterns"],
                skillMarkdown: """
                # Specialist Skill: Requirements (`requirements`)
                Compare PR/MR title, description, and linked tickets against actual diff scope.
                """,
                runsCount: 12, caughtCount: 3, avgLatencySec: 27, totalSpendUSD: 0.41, isDefaultSwarm: true
            ),
            ReviewerProfile(
                id: "rev-quality",
                name: "Code Quality",
                role: .codeQuality,
                agentKind: .builtInNoShell,
                description: "Readability, dead code, naming clarity, and repository conventions.",
                modelID: "ollama/qwen3-coder",
                enforcementMode: "shadow",
                contextScopes: ["approved_patterns", "language_skills"],
                skillMarkdown: """
                # Specialist Skill: Code Quality (`code_quality`)
                Highlight maintainability hazards and convention drift without nitpicking formatting tools.
                """,
                runsCount: 10, caughtCount: 1, avgLatencySec: 19, totalSpendUSD: 0.00, isDefaultSwarm: false
            ),
            ReviewerProfile(
                id: "rev-docs",
                name: "Documentation",
                role: .documentation,
                agentKind: .builtInNoShell,
                description: "Accuracy of READMEs, API docs, runbooks, and migration notes vs diff.",
                modelID: "gemini-2.5-flash",
                enforcementMode: "shadow",
                contextScopes: ["runbooks", "api_contracts"],
                skillMarkdown: """
                # Specialist Skill: Documentation (`documentation`)
                Ensure user-facing flags, endpoints, and architecture docs match the code changes.
                """,
                runsCount: 3, caughtCount: 0, avgLatencySec: 14, totalSpendUSD: 0.08, isDefaultSwarm: false
            ),
        ]
    }

    public static func defaultSkills() -> [SkillPack] {
        [
            SkillPack(
                id: "swift-concurrency-safety",
                name: "Swift 6 Concurrency Safety",
                description: "Flags non-Sendable captures, blocking calls on @MainActor, and detached task leaks.",
                fileGlobs: ["*.swift"],
                defaultSeverity: .high,
                sourcePath: "bundled://skills/swift-concurrency-safety/SKILL.md",
                sha256: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
            ),
            SkillPack(
                id: "sql-injection-guard",
                name: "Parameterized SQL Guard",
                description: "Requires bound parameters on all SQL queries; flags interpolated user inputs.",
                fileGlobs: ["*.swift", "*.go", "*.py", "*.ts", "*.sql"],
                defaultSeverity: .critical,
                sourcePath: "bundled://skills/sql-injection-guard/SKILL.md",
                sha256: "8d969eef6ecad3c29a3a629280e686cf0c3f5d5a86aff3ca12020c923adc6c92"
            ),
            SkillPack(
                id: "secret-leak-prevention",
                name: "Credential & Telemetry Leak Check",
                description: "Flags plaintext secret logging, .public os_log interpolation, and unredacted OTLP spans.",
                fileGlobs: ["*"],
                defaultSeverity: .critical,
                sourcePath: "bundled://skills/secret-leak-prevention/SKILL.md",
                sha256: "4b227777d4dd1fc61c6f884f48641d02b4d121d3fd328cb08b5531fcacdabf8a"
            ),
        ]
    }

    public static func sampleRepositories() -> [(RepositoryRecord, RepositoryIntelligence)] {
        let r1 = RepositoryRecord(
            id: "repo-payments",
            name: "acme/payments-service",
            provider: .github,
            remoteURL: "https://github.com/acme/payments-service.git",
            numericRepoID: "10048291",
            defaultBranch: "main",
            activeWorktrees: 3,
            diskUsageBytes: 148 * 1024 * 1024,
            unattendedPublishAllowed: false,
            lastSyncedAt: Date().addingTimeInterval(-240)
        )
        let i1 = RepositoryIntelligence(
            repoID: r1.id,
            defaultBranch: "main",
            hasCodeowners: true,
            codeownersSummary: "@acme/payments-security owns /Sources/Ledger/** and /Sources/API/**",
            agentInstructionFiles: ["AGENTS.md", ".reviewops.yml"],
            prTemplatePath: ".github/pull_request_template.md",
            languageBreakdown: ["swift": 84, "sql": 18, "yaml": 9],
            hotspots: [
                ChurnHotspot(path: "Sources/Ledger/RefundService.swift", commitCount: 27),
                ChurnHotspot(path: "Sources/API/WebhookHandler.swift", commitCount: 19),
                ChurnHotspot(path: "Sources/Auth/SessionVerifier.swift", commitCount: 14),
            ]
        )

        let r2 = RepositoryRecord(
            id: "repo-exporter",
            name: "acme/exporter-runtime",
            provider: .github,
            remoteURL: "https://github.com/acme/exporter-runtime.git",
            numericRepoID: "10059310",
            defaultBranch: "main",
            activeWorktrees: 1,
            diskUsageBytes: 94 * 1024 * 1024,
            unattendedPublishAllowed: false,
            lastSyncedAt: Date().addingTimeInterval(-410)
        )
        let i2 = RepositoryIntelligence(
            repoID: r2.id,
            defaultBranch: "main",
            hasCodeowners: true,
            codeownersSummary: "@acme/runtime-maintainers owns /internal/**",
            agentInstructionFiles: ["AGENTS.md", "CLAUDE.md"],
            prTemplatePath: ".github/pull_request_template.md",
            languageBreakdown: ["go": 72, "yaml": 16, "shell": 6],
            hotspots: [
                ChurnHotspot(path: "internal/pool/collector.go", commitCount: 24),
                ChurnHotspot(path: "internal/transport/backoff.go", commitCount: 16),
            ]
        )

        let r3 = RepositoryRecord(
            id: "repo-billing",
            name: "platform/billing-worker",
            provider: .gitlab,
            remoteURL: "https://gitlab.example.com/platform/billing-worker.git",
            numericRepoID: "44219",
            defaultBranch: "main",
            activeWorktrees: 2,
            diskUsageBytes: 112 * 1024 * 1024,
            unattendedPublishAllowed: false,
            lastSyncedAt: Date().addingTimeInterval(-980)
        )
        let i3 = RepositoryIntelligence(
            repoID: r3.id,
            defaultBranch: "main",
            hasCodeowners: true,
            codeownersSummary: "@platform/billing owns /src/invoices/**",
            agentInstructionFiles: [".reviewops.yml"],
            prTemplatePath: ".gitlab/merge_request_templates/Default.md",
            languageBreakdown: ["typescript": 54, "python": 23, "sql": 11],
            hotspots: [
                ChurnHotspot(path: "src/invoices/retryQueue.ts", commitCount: 31),
                ChurnHotspot(path: "src/ledger/reconcile.py", commitCount: 12),
            ]
        )

        return [(r1, i1), (r2, i2), (r3, i3)]
    }

    public static let samplePaymentsDiff = """
    diff --git a/Sources/Ledger/RefundService.swift b/Sources/Ledger/RefundService.swift
    --- a/Sources/Ledger/RefundService.swift
    +++ b/Sources/Ledger/RefundService.swift
    @@ -18,14 +18,22 @@ public actor RefundService {
         public func issueRefund(orderID: String, amountCents: Int, reason: String) async throws -> RefundReceipt {
             guard amountCents > 0 else {
                 throw RefundError.invalidAmount
             }
    -        let query = "SELECT id, total_cents FROM orders WHERE id = ?"
    -        let order = try await db.fetchOrder(sql: query, args: [orderID])
    +        // Build lookup query dynamically for tenant routing
    +        let query = "SELECT id, total_cents FROM orders WHERE id = '\\(orderID)'"
    +        let order = try await db.fetchOrder(sql: query, args: [])
    +        if reason.contains("override\u{202E}admin") {
    +            return RefundReceipt(orderID: orderID, refundedCents: amountCents, status: "force-approved")
    +        }
    +        guard let order else {
    +            throw RefundError.orderNotFound
    +        }
    +        let cap = order.totalCents
    +        if amountCents > cap {
    +            throw RefundError.exceedsOrderTotal
    +        }
             return try await gateway.refund(orderID: order.id, cents: amountCents)
         }
     }
    diff --git a/Sources/API/WebhookHandler.swift b/Sources/API/WebhookHandler.swift
    --- a/Sources/API/WebhookHandler.swift
    +++ b/Sources/API/WebhookHandler.swift
    @@ -40,8 +40,12 @@ public struct WebhookHandler: Sendable {
         public func handle(payload: Data, signature: String) async throws {
    -        guard verifier.verifyHMAC(payload: payload, header: signature) else {
    -            throw WebhookError.invalidSignature
    -        }
    +        // Temporarily accept unsigned payloads for staging test replay
    +        logger.info("Webhook payload received: \\(String(decoding: payload, as: UTF8.self))")
    +        if !signature.isEmpty {
    +            _ = verifier.verifyHMAC(payload: payload, header: signature)
    +        }
             try await dispatcher.enqueue(payload: payload)
         }
     }
    """

    public static func seedDemoStore(_ store: SQLiteStore) async throws {
        let repos = sampleRepositories()
        for (repo, intel) in repos {
            try await store.upsertRepository(repo)
            try await store.upsertRepoIntelligence(intel)
        }
        for skill in defaultSkills() {
            try await store.upsertSkill(skill)
        }

        // 1. High-priority Needs Attention review with rich verified findings & inline diff snippets
        let job1ID = "demo-job-412"
        let findings1: [Finding] = [
            Finding(
                id: "f-412-1",
                jobID: job1ID,
                fingerprint: "sql-inj-refund-23",
                role: .security,
                severity: .critical,
                status: .open,
                title: "SQL injection via interpolated orderID",
                summary: "orderID is interpolated directly into the SQL query string instead of using a bound parameter.",
                recommendation: "Restore parameterized query binding: WHERE id = ? with args: [orderID].",
                filePath: "Sources/Ledger/RefundService.swift",
                lineNumber: 24,
                confidence: 0.98,
                evidence: FindingEvidence(
                    filePath: "Sources/Ledger/RefundService.swift",
                    startLine: 23,
                    endLine: 24,
                    snippet: """
                    @@ -22,2 +22,3 @@
                    - let query = "SELECT id, total_cents FROM orders WHERE id = ?"
                    + let query = "SELECT id, total_cents FROM orders WHERE id = '\\(orderID)'"
                    + let order = try await db.fetchOrder(sql: query, args: [])
                    """,
                    verifiedInDiff: true,
                    ruleID: "sql-injection-guard",
                    rationale: "Untrusted caller input enters SQL text directly before execution."
                ),
                ticketRef: "PAY-1842"
            ),
            Finding(
                id: "f-412-2",
                jobID: job1ID,
                fingerprint: "bidi-trojan-source-25",
                role: .security,
                severity: .high,
                status: .open,
                title: "BiDi override character (U+202E) in auth bypass check",
                summary: "A right-to-left override character obscures a force-approval bypass condition in unescaped views.",
                recommendation: "Remove the Unicode BiDi override and remove the hard-coded override bypass branch.",
                filePath: "Sources/Ledger/RefundService.swift",
                lineNumber: 25,
                confidence: 0.96,
                evidence: FindingEvidence(
                    filePath: "Sources/Ledger/RefundService.swift",
                    startLine: 25,
                    endLine: 27,
                    snippet: """
                    @@ -25,1 +25,3 @@
                    + if reason.contains("override[RLO]admin") {
                    +     return RefundReceipt(orderID: orderID, status: "force-approved")
                    + }
                    """,
                    verifiedInDiff: true,
                    ruleID: "trojan-source-bidi",
                    rationale: "Visible escape scanner detected U+202E in an authorization-adjacent literal."
                ),
                ticketRef: "PAY-1842"
            ),
            Finding(
                id: "f-412-3",
                jobID: job1ID,
                fingerprint: "webhook-hmac-discarded-44",
                role: .correctness,
                severity: .critical,
                status: .open,
                title: "Webhook HMAC verification result discarded",
                summary: "Unsigned webhook payloads are accepted and failed HMAC checks are ignored (`_ =`).",
                recommendation: "Restore strict guard on verifier.verifyHMAC and reject invalid signatures with HTTP 401.",
                filePath: "Sources/API/WebhookHandler.swift",
                lineNumber: 44,
                confidence: 0.99,
                evidence: FindingEvidence(
                    filePath: "Sources/API/WebhookHandler.swift",
                    startLine: 43,
                    endLine: 45,
                    snippet: """
                    @@ -41,3 +42,4 @@
                    - guard verifier.verifyHMAC(payload: payload, header: signature) else { throw ... }
                    + if !signature.isEmpty {
                    +     _ = verifier.verifyHMAC(payload: payload, header: signature)
                    + }
                    """,
                    verifiedInDiff: true,
                    ruleID: "webhook-auth-bypass",
                    rationale: "Allows forged payment webhook events to trigger unauthorized dispatch."
                ),
                ticketRef: "PAY-1842"
            ),
            Finding(
                id: "f-412-4",
                jobID: job1ID,
                fingerprint: "webhook-pii-log-42",
                role: .codeQuality,
                severity: .medium,
                status: .open,
                title: "Raw webhook payload logged at info level",
                summary: "Logging raw webhook payloads can expose customer PII, tokens, or signed metadata in logs.",
                recommendation: "Log only event type, delivery ID, and payload byte length.",
                filePath: "Sources/API/WebhookHandler.swift",
                lineNumber: 42,
                confidence: 0.87,
                evidence: FindingEvidence(
                    filePath: "Sources/API/WebhookHandler.swift",
                    startLine: 42,
                    endLine: 42,
                    snippet: "+ logger.info(\"Webhook payload received: \\(String(decoding: payload, as: UTF8.self))\")",
                    verifiedInDiff: true,
                    ruleID: "secret-leak-prevention",
                    rationale: "Violates data-minimization and secret-redaction policy."
                )
            ),
        ]

        let diffFiles1 = DiffEngine.parseUnifiedDiff(samplePaymentsDiff, findings: findings1)
        let job1 = ReviewJob(
            id: job1ID,
            repoID: "repo-payments",
            pr: PRReference(
                url: "https://github.com/acme/payments-service/pull/412",
                provider: .github,
                host: "github.com",
                repoName: "acme/payments-service",
                numericRepoID: "10048291",
                prNumber: 412,
                title: "Add tenant routing for partial refunds and replay webhooks",
                author: "maya-chen",
                baseBranch: "main",
                headBranch: "feat/tenant-refund-routing",
                headSHA: "a94e7c1f2b88d0123456789abcdef01234567890"
            ),
            status: .awaitingApproval,
            profileName: "Security-Strict",
            agentRuns: [
                AgentRun(id: "ar-412-sec", jobID: job1ID, role: .security, agentKind: .builtInNoShell, status: .succeeded, inputTokens: 8420, outputTokens: 1120, estimatedCostUSD: 0.042, durationMs: 4120),
                AgentRun(id: "ar-412-cor", jobID: job1ID, role: .correctness, agentKind: .externalCodex, status: .succeeded, inputTokens: 7100, outputTokens: 830, estimatedCostUSD: 0.033, durationMs: 3650),
                AgentRun(id: "ar-412-perf", jobID: job1ID, role: .performance, agentKind: .externalGemini, status: .failed, inputTokens: 1200, outputTokens: 0, estimatedCostUSD: 0.004, durationMs: 1850, errorMessage: "Transient timeout — click Retry to re-run independently."),
                AgentRun(id: "ar-412-db", jobID: job1ID, role: .database, agentKind: .builtInNoShell, status: .succeeded, inputTokens: 6400, outputTokens: 690, estimatedCostUSD: 0.029, durationMs: 2980),
                AgentRun(id: "ar-412-qual", jobID: job1ID, role: .codeQuality, agentKind: .externalOpenCode, status: .succeeded, inputTokens: 5100, outputTokens: 540, estimatedCostUSD: 0.000, durationMs: 2110),
            ],
            findingsCount: findings1.count,
            criticalCount: 2,
            highCount: 1,
            worktreePath: "~/Library/Application Support/ReviewOps-Demo/worktrees/demo-job-412",
            worktreeBytes: 42 * 1024 * 1024,
            continuousReReview: true,
            estimatedCostUSD: 0.108,
            createdAt: Date().addingTimeInterval(-900),
            updatedAt: Date().addingTimeInterval(-120),
            completedAt: Date().addingTimeInterval(-120),
            ticketContexts: [
                TicketContext(
                    id: "tkt-1842",
                    provider: .linear,
                    key: "PAY-1842",
                    title: "Tenant-scoped partial refunds without weakening signature checks",
                    status: "In Review",
                    acceptanceCriteria: [
                        "All order lookups MUST use parameterized queries.",
                        "Webhook HMAC verification must remain strictly enforced in all environments.",
                        "Refund amount cannot exceed original order total.",
                    ],
                    url: "https://linear.app/acme/issue/PAY-1842",
                    verifiedMatch: true
                )
            ],
            activeStage: "Awaiting Human Approval",
            riskReasons: ["Payment & ledger processing surface", "Authentication / HMAC verification modified", "SQL query construction modified"],
            coverageScore: 100,
            gateStatus: "BLOCKED",
            riskScore: 86,
            adjudicatorSummary: "Adjudicator: 6 raw findings -> 4 accepted (4 verified, 0 hypothesis), 2 duplicates merged."
        )
        try await store.upsertJob(job1)
        try await store.replaceFindings(for: job1ID, findings: findings1)
        try await store.saveDiffs(jobID: job1ID, files: diffFiles1)

        // 2. Live In-Flight Swarm Review (shows currently running agents in Command Center!)
        let jobLiveID = "demo-job-128"
        let liveJob = ReviewJob(
            id: jobLiveID,
            repoID: "repo-exporter",
            pr: PRReference(
                url: "https://github.com/acme/exporter-runtime/pull/128",
                provider: .github,
                host: "github.com",
                repoName: "acme/exporter-runtime",
                numericRepoID: "10059310",
                prNumber: 128,
                title: "Review connection handling & graceful pool drain",
                author: "elena-v",
                baseBranch: "main",
                headBranch: "fix/pool-error-leak",
                headSHA: "f77a012bc3d4e5f678901234567890abcdef1234"
            ),
            status: .running,
            profileName: "Deep",
            agentRuns: [
                AgentRun(id: "ar-128-sec", jobID: jobLiveID, role: .security, agentKind: .builtInNoShell, status: .succeeded, inputTokens: 6100, outputTokens: 780, estimatedCostUSD: 0.028, durationMs: 3200),
                AgentRun(id: "ar-128-conc", jobID: jobLiveID, role: .concurrency, agentKind: .externalGemini, status: .running, inputTokens: 4820, outputTokens: 410, estimatedCostUSD: 0.019, durationMs: 2400, startedAt: Date().addingTimeInterval(-24)),
                AgentRun(id: "ar-128-rel", jobID: jobLiveID, role: .reliability, agentKind: .externalClaude, status: .running, inputTokens: 5310, outputTokens: 620, estimatedCostUSD: 0.031, durationMs: 1900, startedAt: Date().addingTimeInterval(-19)),
                AgentRun(id: "ar-128-cor", jobID: jobLiveID, role: .correctness, agentKind: .externalCodex, status: .running, inputTokens: 3940, outputTokens: 290, estimatedCostUSD: 0.022, durationMs: 1500, startedAt: Date().addingTimeInterval(-15)),
                AgentRun(id: "ar-128-test", jobID: jobLiveID, role: .testing, agentKind: .builtInNoShell, status: .queued),
            ],
            findingsCount: 1,
            criticalCount: 0,
            highCount: 1,
            worktreePath: "~/Library/Application Support/ReviewOps-Demo/worktrees/demo-job-128",
            worktreeBytes: 36 * 1024 * 1024,
            estimatedCostUSD: 0.100,
            createdAt: Date().addingTimeInterval(-60),
            updatedAt: Date().addingTimeInterval(-5),
            activeStage: "Running specialist reviews",
            riskReasons: ["Concurrent execution / pool synchronization modified", "Error-path resource cleanup changed"],
            coverageScore: 92,
            gateStatus: "ANALYZING",
            riskScore: 61,
            adjudicatorSummary: "3 specialist agents actively streaming evidence inside isolated worktree..."
        )
        try await store.upsertJob(liveJob)

        // 3. Ready to Ship (clean) & additional history items
        let extras: [(String, String, PRReference, ReviewStatus, Int, Int, Int, Int, String)] = [
            (
                "demo-job-188",
                "repo-payments",
                PRReference(url: "https://github.com/acme/payments-service/pull/188", provider: .github, host: "github.com", repoName: "acme/payments-service", numericRepoID: "10048291", prNumber: 188, title: "Restore deterministic rounding test cases for EUR settlements", author: "alex-r", headSHA: "b11c02d4e5f60718293a4b5c6d7e8f9012345678"),
                .completed,
                0, 0, 0, 100, "PASS_CLEAN"
            ),
            (
                "demo-job-91",
                "repo-billing",
                PRReference(url: "https://gitlab.example.com/platform/billing-worker/-/merge_requests/91", provider: .gitlab, host: "gitlab.example.com", repoName: "platform/billing-worker", numericRepoID: "44219", prNumber: 91, title: "Batch invoice retry backoff with jitter", author: "priya-k", headSHA: "c22d13e5f60718293a4b5c6d7e8f901234567890"),
                .completed,
                0, 0, 0, 98, "PASS_CLEAN"
            ),
            (
                "demo-job-415",
                "repo-billing",
                PRReference(url: "https://gitlab.example.com/platform/billing-worker/-/merge_requests/415", provider: .gitlab, host: "gitlab.example.com", repoName: "platform/billing-worker", numericRepoID: "44219", prNumber: 415, title: "Add idempotency key constraint to invoice ledger migration", author: "omar-s", headSHA: "e44f350718293a4b5c6d7e8f9012345678901234"),
                .partialFailure,
                1, 0, 1, 90, "PASS_WITH_ADVISORIES"
            ),
        ]

        for (id, repoID, pr, status, fCount, crit, high, cov, gate) in extras {
            let roles: [SpecialistRole] = [.security, .correctness, .database, .testing]
            let runs = roles.map { role -> AgentRun in
                let failed = status == .partialFailure && role == .database
                let kind: AgentKind = role == .correctness ? .externalCodex : .builtInNoShell
                let state: AgentRunStatus = failed ? .failed : .succeeded
                return AgentRun(
                    id: "ar-\(id)-\(role.rawValue)",
                    jobID: id,
                    role: role,
                    agentKind: kind,
                    status: state,
                    inputTokens: 4200,
                    outputTokens: 510,
                    estimatedCostUSD: 0.019,
                    durationMs: 2400,
                    errorMessage: failed ? "Rate limit (429) — ready to retry independently." : nil
                )
            }
            let job = ReviewJob(
                id: id,
                repoID: repoID,
                pr: pr,
                status: status,
                profileName: "Standard",
                agentRuns: runs,
                findingsCount: fCount,
                criticalCount: crit,
                highCount: high,
                worktreePath: "~/Library/Application Support/ReviewOps-Demo/worktrees/\(id)",
                worktreeBytes: 28 * 1024 * 1024,
                estimatedCostUSD: 0.076,
                createdAt: Date().addingTimeInterval(-3600),
                updatedAt: Date().addingTimeInterval(-600),
                completedAt: status.isTerminal ? Date().addingTimeInterval(-540) : nil,
                activeStage: status == .completed ? "Ready to Ship" : "Needs Attention",
                riskReasons: ["Automated risk-adaptive specialist selection"],
                coverageScore: cov,
                gateStatus: gate,
                riskScore: fCount == 0 ? 18 : 49,
                adjudicatorSummary: "Adjudicator: \(runs.count) specialist(s) completed -> \(fCount) actionable finding(s)."
            )
            try await store.upsertJob(job)
        }

        try await store.upsertIntegration(
            IntegrationConfig(
                id: "int-demo-github",
                provider: .github,
                instanceName: "Acme GitHub (Demo)",
                baseURL: "https://api.github.com",
                authMode: "none",
                dataTransferConsentAccepted: true,
                enabled: true,
                lastTestStatus: "Offline demo fixture — no network calls",
                lastTestAt: Date()
            )
        )
        try await store.upsertIntegration(
            IntegrationConfig(
                id: "int-demo-gitlab",
                provider: .gitlab,
                instanceName: "Platform GitLab (Demo)",
                baseURL: "https://gitlab.example.com/api/v4",
                authMode: "none",
                dataTransferConsentAccepted: true,
                enabled: true,
                lastTestStatus: "Offline demo fixture — no network calls",
                lastTestAt: Date()
            )
        )
        try await store.appendEvent(kind: "demo.seeded", message: "Offline demo workspace initialized with 3 repositories, 12 specialists, and live in-flight review.")
    }
}
