import Foundation

// MARK: - Provider & Agent Enumerations

public enum ProviderKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case github
    case gitlab
    case localGit = "local_git"
    case jira
    case linear
    case openai
    case anthropic
    case gemini
    case ollama
    case litellm
    case customGateway = "custom_gateway"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .localGit: "Local Git"
        case .jira: "Jira"
        case .linear: "Linear"
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google Gemini"
        case .ollama: "Ollama (Local)"
        case .litellm: "LiteLLM Gateway"
        case .customGateway: "Custom LLM Gateway"
        }
    }

    public var category: IntegrationCategory {
        switch self {
        case .github, .gitlab, .localGit: .gitProvider
        case .jira, .linear: .ticketProvider
        case .openai, .anthropic, .gemini, .ollama, .litellm, .customGateway: .modelGateway
        }
    }

    public var defaultBaseURL: String? {
        switch self {
        case .github: "https://api.github.com"
        case .gitlab: "https://gitlab.com/api/v4"
        case .localGit: nil
        case .jira: nil
        case .linear: "https://api.linear.app/graphql"
        case .openai: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta"
        case .ollama: "http://127.0.0.1:11434/v1"
        case .litellm: "http://127.0.0.1:4000/v1"
        case .customGateway: nil
        }
    }

    public var sfSymbol: String {
        switch self {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .gitlab: "point.3.connected.trianglepath.dotted"
        case .localGit: "folder.badge.gearshape"
        case .jira: "ticket"
        case .linear: "checklist"
        case .openai: "sparkles"
        case .anthropic: "brain.head.profile"
        case .gemini: "star.circle"
        case .ollama: "desktopcomputer"
        case .litellm: "arrow.triangle.branch"
        case .customGateway: "network"
        }
    }

    public var dataTransferDisclosure: String {
        switch self {
        case .github, .gitlab:
            "Fetches PR/MR metadata and diffs from the configured host. Human-approved comments leave this Mac only when you publish (or explicitly enable unattended publish for a non-fork repo allowlist)."
        case .localGit:
            "Operations remain local on this Mac. No repository data leaves the machine."
        case .jira, .linear:
            "Fetches linked issue/requirement text to provide review context. Issue content is treated as untrusted input."
        case .ollama:
            "Runs strictly on your local Mac loopback endpoint. No source code leaves the machine."
        case .openai, .anthropic, .gemini, .litellm, .customGateway:
            "Sends relevant PR diffs and read-only file snippets from the checked-out worktree to the configured API endpoint over HTTPS. Never sends credentials or unrelated repositories."
        }
    }
}

public enum IntegrationCategory: String, Codable, Sendable, CaseIterable {
    case gitProvider = "git_provider"
    case ticketProvider = "ticket_provider"
    case modelGateway = "model_gateway"

    public var displayName: String {
        switch self {
        case .gitProvider: "Git Providers"
        case .ticketProvider: "Ticket & Requirements"
        case .modelGateway: "Model APIs & Gateways"
        }
    }
}

public enum AgentKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case builtInNoShell = "builtin_noshell"
    case externalAntigravity = "external_antigravity"
    case externalCodex = "external_codex"
    case externalClaude = "external_claude"
    case externalGemini = "external_gemini"
    case externalOpenCode = "external_opencode"
    case externalCustom = "external_custom"

    public var cliTool: String? {
        switch self {
        case .externalCodex: "codex"
        case .externalClaude: "claude"
        case .externalGemini: "gemini"
        case .externalOpenCode: "opencode"
        case .externalAntigravity: "agy"
        case .builtInNoShell, .externalCustom: nil
        }
    }

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .builtInNoShell: "Built-In Native / Local Ollama"
        case .externalAntigravity: "Antigravity CLI (agy)"
        case .externalCodex: "Codex CLI"
        case .externalClaude: "Claude Code CLI"
        case .externalGemini: "Gemini CLI"
        case .externalOpenCode: "OpenCode CLI"
        case .externalCustom: "Custom CLI Adapter"
        }
    }

    public var shortName: String {
        switch self {
        case .builtInNoShell: "Native / Ollama"
        case .externalAntigravity: "Antigravity"
        case .externalCodex: "Codex"
        case .externalClaude: "Claude Code"
        case .externalGemini: "Gemini CLI"
        case .externalOpenCode: "OpenCode"
        case .externalCustom: "Custom CLI"
        }
    }

    public var securityTierDescription: String {
        switch self {
        case .builtInNoShell:
            "Tier 1 (Strict): Engine-mediated read-only diff & worktree inspection via local Ollama or configured HTTPS model gateway. No shell execution; token budgets strictly enforced."
        case .externalAntigravity, .externalClaude, .externalCodex, .externalGemini, .externalOpenCode, .externalCustom:
            "Tier 2 (Opt-In): Runs external CLI inside the isolated PR worktree with scrubbed env, CLOEXEC, no publish tokens, timeout, and process-tree reaping."
        }
    }
}

/// A stable string identifier. Built-in roles preserve their historical JSON representation;
/// user-installed roles use their SKILL.md directory name without requiring a rebuild.
public struct SpecialistRole: RawRepresentable, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }

    public init(from decoder: Decoder) throws {
        self.rawValue = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public static let correctness = Self(rawValue: "correctness")
    public static let security = Self(rawValue: "security")
    public static let performance = Self(rawValue: "performance")
    public static let reliability = Self(rawValue: "reliability")
    public static let architecture = Self(rawValue: "architecture")
    public static let concurrency = Self(rawValue: "concurrency")
    public static let testing = Self(rawValue: "testing")
    public static let database = Self(rawValue: "database")
    public static let apiCompatibility = Self(rawValue: "api_compatibility")
    public static let requirements = Self(rawValue: "requirements")
    public static let codeQuality = Self(rawValue: "code_quality")
    public static let documentation = Self(rawValue: "documentation")
    public static let kubernetes = Self(rawValue: "kubernetes")
    public static let intent = Self(rawValue: "intent")
    public static let blastRadius = Self(rawValue: "blast-radius")
    public static let contractVerifier = Self(rawValue: "logic-contract")

    public static let allCases: [Self] = [.correctness, .security, .performance, .reliability, .architecture, .concurrency, .testing, .database, .apiCompatibility, .requirements, .codeQuality, .documentation]
    public static let starterRoles = allCases + [kubernetes, intent, blastRadius, contractVerifier]

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .correctness: "Correctness"
        case .security: "Security"
        case .performance: "Performance"
        case .reliability: "Reliability"
        case .architecture: "Architecture"
        case .concurrency: "Concurrency"
        case .testing: "Testing"
        case .database: "Database"
        case .apiCompatibility: "API Compatibility"
        case .requirements: "Requirements"
        case .codeQuality: "Code Quality"
        case .documentation: "Documentation"
        case .kubernetes: "Kubernetes"
        case .intent: "Intent & Requirements"
        case .blastRadius: "Blast Radius"
        case .contractVerifier: "Logic & Contract Verifier"
        default: rawValue.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    public var responsibility: String {
        switch self {
        case .correctness: "Logic errors and behavioral defects"
        case .security: "Security controls and unsafe changes"
        case .performance: "Latency, resource usage and scalability"
        case .reliability: "Failure handling, retries and resilience"
        case .architecture: "Design consistency and maintainability"
        case .concurrency: "Race conditions and synchronization"
        case .testing: "Regression coverage and missing scenarios"
        case .database: "Queries, migrations and data integrity"
        case .apiCompatibility: "Breaking changes and contracts"
        case .requirements: "Acceptance criteria and implementation alignment"
        case .codeQuality: "Readability and repository conventions"
        case .documentation: "Documentation accuracy and completeness"
        case .kubernetes: "Deployment, workload and cluster policy risks"
        case .intent: "Does the change satisfy its stated intent and acceptance criteria?"
        case .blastRadius: "Downstream effects, rollout and operational impact"
        case .contractVerifier: "Invariants, state transitions and API contracts"
        default: "User-defined specialist review"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .correctness: "checkmark.seal"
        case .security: "shield.lefthalf.filled"
        case .performance: "gauge.with.dots.needle.67percent"
        case .reliability: "arrow.triangle.2.circlepath.circle"
        case .architecture: "square.stack.3d.up"
        case .concurrency: "bolt.horizontal.circle"
        case .testing: "testtube.2"
        case .database: "cylinder.split.1x2"
        case .apiCompatibility: "arrow.left.arrow.right.circle"
        case .requirements: "checklist"
        case .codeQuality: "sparkles"
        case .documentation: "doc.text"
        case .kubernetes: "cube.transparent"
        case .intent: "target"
        case .blastRadius: "point.3.filled.connected.trianglepath.dotted"
        case .contractVerifier: "checkmark.shield"
        default: "person.badge.shield.checkmark"
        }
    }
}

public enum ReviewInputMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case prURLs = "pr_urls"
    case localBranch = "local_branch"
    case stagedChanges = "staged_changes"
    case uncommittedChanges = "uncommitted_changes"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .prURLs: "PR / MR URLs"
        case .localBranch: "Local Branch"
        case .stagedChanges: "Staged Changes"
        case .uncommittedChanges: "Uncommitted Diff"
        }
    }
}

public enum ReviewProfileKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case quick
    case standard
    case deep
    case security
    case maintainer
    case enterprise

    public var id: String { rawValue }

    public var displayName: String {
        rawValue.capitalized
    }

    public var summary: String {
        switch self {
        case .quick: "Fast triage with Correctness, Security & Code Quality."
        case .standard: "Balanced risk-adaptive specialist selection."
        case .deep: "Comprehensive multi-agent sweep across all affected domains."
        case .security: "Strict Security, Concurrency, Reliability & Database focus."
        case .maintainer: "OSS maintainer lens: API compat, testing, docs & conventions."
        case .enterprise: "Risk-adaptive engineering review with requirements and impact checks."
        }
    }
}

// MARK: - Review Job Lifecycle

public enum ReviewStatus: String, Codable, Sendable, CaseIterable {
    case queued
    case preparing
    case running
    case awaitingApproval = "awaiting_approval"
    case completed
    case published
    case partialFailure = "partial_failure"
    case failed
    case cancelled
    case stale

    public var isTerminal: Bool {
        switch self {
        case .completed, .published, .failed, .cancelled: true
        default: false
        }
    }

    public var isActive: Bool {
        switch self {
        case .queued, .preparing, .running: true
        default: false
        }
    }

    public var displayName: String {
        switch self {
        case .queued: "Queued"
        case .preparing: "Preparing Worktree"
        case .running: "Reviewing"
        case .awaitingApproval: "Awaiting Approval"
        case .completed: "Completed"
        case .published: "Saved locally"
        case .partialFailure: "Partial Failure"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        case .stale: "Stale"
        }
    }
}

public enum AgentRunStatus: String, Codable, Sendable {
    case queued
    case running
    case succeeded
    case failed
    case cancelled
}

/// A reviewer-reported behavior comparison obtained through static analysis.
public struct ReviewCheck: Codable, Sendable, Hashable {
    public enum Verdict: String, Codable, Sendable {
        case matched
        case mismatch
        case inconclusive
    }

    public var input: String
    public var expected: String
    public var actual: String
    public var verdict: Verdict
    public var findingIndex: Int?
}

public enum FindingSeverity: String, Codable, Sendable, CaseIterable, Comparable {
    case info
    case low
    case medium
    case high
    case critical

    public var rank: Int {
        switch self {
        case .info: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        case .critical: 4
        }
    }

    public static func < (lhs: FindingSeverity, rhs: FindingSeverity) -> Bool {
        lhs.rank < rhs.rank
    }

    public var displayName: String {
        rawValue.capitalized
    }
}

public enum FindingStatus: String, Codable, Sendable {
    case open
    case approved
    case dismissed
    case published
}

// MARK: - Review & PR DTOs

public struct PRReference: Codable, Sendable, Hashable, Identifiable {
    public var id: String { "\(repoName)#\(prNumber)" }
    public var url: String
    public var provider: ProviderKind
    public var host: String
    public var repoName: String
    public var numericRepoID: String?
    public var prNumber: Int
    public var title: String
    public var description: String?
    public var author: String
    public var baseBranch: String
    public var headBranch: String
    public var headSHA: String
    public var isFork: Bool
    public var isDraft: Bool
    public var localRepoPath: String?

    public init(
        url: String,
        provider: ProviderKind,
        host: String,
        repoName: String,
        numericRepoID: String? = nil,
        prNumber: Int,
        title: String,
        author: String = "developer",
        baseBranch: String = "main",
        headBranch: String = "feature/change",
        headSHA: String = "0000000000000000000000000000000000000000",
        isFork: Bool = false,
        isDraft: Bool = false,
        localRepoPath: String? = nil
    ) {
        self.url = url
        self.provider = provider
        self.host = host
        self.repoName = repoName
        self.numericRepoID = numericRepoID
        self.prNumber = prNumber
        self.title = title
        self.author = author
        self.baseBranch = baseBranch
        self.headBranch = headBranch
        self.headSHA = headSHA
        self.isFork = isFork
        self.isDraft = isDraft
        self.localRepoPath = localRepoPath
    }
}

public struct AgentRun: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var jobID: String
    public var role: SpecialistRole
    public var agentKind: AgentKind
    public var status: AgentRunStatus
    public var attempt: Int
    public var inputTokens: Int
    public var outputTokens: Int
    public var estimatedCostUSD: Double
    public var durationMs: Int
    public var errorMessage: String?
    public var startedAt: Date?
    public var finishedAt: Date?
    public var worktreePath: String?
    public var runtimeLabel: String?
    public var reviewChecks: [ReviewCheck]?

    public init(
        id: String,
        jobID: String,
        role: SpecialistRole,
        agentKind: AgentKind = .builtInNoShell,
        status: AgentRunStatus = .queued,
        attempt: Int = 1,
        inputTokens: Int = 0,
        outputTokens: Int = 0,
        estimatedCostUSD: Double = 0,
        durationMs: Int = 0,
        errorMessage: String? = nil,
        startedAt: Date? = nil,
        finishedAt: Date? = nil,
        worktreePath: String? = nil,
        runtimeLabel: String? = nil,
        reviewChecks: [ReviewCheck]? = nil
    ) {
        self.id = id
        self.jobID = jobID
        self.role = role
        self.agentKind = agentKind
        self.status = status
        self.attempt = attempt
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.estimatedCostUSD = estimatedCostUSD
        self.durationMs = durationMs
        self.errorMessage = errorMessage
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.worktreePath = worktreePath
        self.runtimeLabel = runtimeLabel
        self.reviewChecks = reviewChecks
    }
}

public struct FindingEvidence: Codable, Sendable, Hashable {
    public var filePath: String
    public var startLine: Int
    public var endLine: Int
    public var snippet: String
    public var verifiedInDiff: Bool
    public var ruleID: String?
    public var rationale: String

    public init(
        filePath: String,
        startLine: Int,
        endLine: Int,
        snippet: String,
        verifiedInDiff: Bool,
        ruleID: String? = nil,
        rationale: String
    ) {
        self.filePath = filePath
        self.startLine = startLine
        self.endLine = endLine
        self.snippet = snippet
        self.verifiedInDiff = verifiedInDiff
        self.ruleID = ruleID
        self.rationale = rationale
    }
}

public struct Finding: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var jobID: String
    public var fingerprint: String
    public var role: SpecialistRole
    public var severity: FindingSeverity
    public var status: FindingStatus
    public var title: String
    public var summary: String
    public var recommendation: String
    public var filePath: String
    public var lineNumber: Int
    public var confidence: Double
    public var evidence: FindingEvidence
    public var ticketRef: String?
    public var createdAt: Date

    public init(
        id: String,
        jobID: String,
        fingerprint: String,
        role: SpecialistRole,
        severity: FindingSeverity,
        status: FindingStatus = .open,
        title: String,
        summary: String,
        recommendation: String,
        filePath: String,
        lineNumber: Int,
        confidence: Double,
        evidence: FindingEvidence,
        ticketRef: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.jobID = jobID
        self.fingerprint = fingerprint
        self.role = role
        self.severity = severity
        self.status = status
        self.title = title
        self.summary = summary
        self.recommendation = recommendation
        self.filePath = filePath
        self.lineNumber = lineNumber
        self.confidence = confidence
        self.evidence = evidence
        self.ticketRef = ticketRef
        self.createdAt = createdAt
    }
}

public struct TicketContext: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var provider: ProviderKind
    public var key: String
    public var title: String
    public var status: String
    public var acceptanceCriteria: [String]
    public var url: String
    public var verifiedMatch: Bool

    public init(
        id: String,
        provider: ProviderKind,
        key: String,
        title: String,
        status: String,
        acceptanceCriteria: [String],
        url: String,
        verifiedMatch: Bool = true
    ) {
        self.id = id
        self.provider = provider
        self.key = key
        self.title = title
        self.status = status
        self.acceptanceCriteria = acceptanceCriteria
        self.url = url
        self.verifiedMatch = verifiedMatch
    }
}

public struct ReviewJob: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var repoID: String
    public var pr: PRReference
    public var status: ReviewStatus
    public var profileName: String
    public var agentRuns: [AgentRun]
    public var findingsCount: Int
    public var criticalCount: Int
    public var highCount: Int
    public var worktreePath: String?
    public var worktreeBytes: Int64
    public var continuousReReview: Bool
    public var estimatedCostUSD: Double
    public var errorMessage: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var ticketContexts: [TicketContext]
    public var activeStage: String?
    public var riskReasons: [String]?
    public var coverageScore: Int?
    public var gateStatus: String?
    public var riskScore: Int?
    public var adjudicatorSummary: String?
    public var triggerSource: String?
    public var previousFindingsSummary: String?

    /// Older results and offline fixtures have no recorded behavior checks.
    public var hasValidatedReview: Bool {
        !agentRuns.isEmpty && agentRuns.allSatisfy {
            $0.status == .succeeded && $0.reviewChecks?.isEmpty == false &&
            $0.reviewChecks?.contains(where: { $0.verdict == .inconclusive }) == false
        } && (findingsCount > 0 || !agentRuns.contains { $0.reviewChecks?.contains(where: { $0.verdict == .mismatch }) == true })
    }

    public var reviewExitCode: Int32 {
        if status.isActive { return 3 }
        guard status == .completed || status == .awaitingApproval || status == .published,
              gateStatus != "SIMULATED", hasValidatedReview else { return 1 }
        return findingsCount > 0 || gateStatus == "BLOCKED" ? 2 : 0
    }

    public init(
        id: String,
        repoID: String,
        pr: PRReference,
        status: ReviewStatus = .queued,
        profileName: String = "Standard",
        agentRuns: [AgentRun] = [],
        findingsCount: Int = 0,
        criticalCount: Int = 0,
        highCount: Int = 0,
        worktreePath: String? = nil,
        worktreeBytes: Int64 = 0,
        continuousReReview: Bool = false,
        estimatedCostUSD: Double = 0,
        errorMessage: String? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        completedAt: Date? = nil,
        ticketContexts: [TicketContext] = [],
        activeStage: String? = nil,
        riskReasons: [String]? = nil,
        coverageScore: Int? = nil,
        gateStatus: String? = nil,
        riskScore: Int? = nil,
        adjudicatorSummary: String? = nil,
        triggerSource: String? = nil
    ) {
        self.id = id
        self.repoID = repoID
        self.pr = pr
        self.status = status
        self.profileName = profileName
        self.agentRuns = agentRuns
        self.findingsCount = findingsCount
        self.criticalCount = criticalCount
        self.highCount = highCount
        self.worktreePath = worktreePath
        self.worktreeBytes = worktreeBytes
        self.continuousReReview = continuousReReview
        self.estimatedCostUSD = estimatedCostUSD
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.ticketContexts = ticketContexts
        self.activeStage = activeStage
        self.riskReasons = riskReasons
        self.coverageScore = coverageScore
        self.gateStatus = gateStatus
        self.riskScore = riskScore
        self.adjudicatorSummary = adjudicatorSummary
        self.triggerSource = triggerSource
    }
}

public struct BatchSubmissionRequest: Codable, Sendable {
    public var urls: [String]
    public var profileName: String
    public var roles: [SpecialistRole]
    public var agentKind: AgentKind
    public var continuousReReview: Bool
    public var localRepoPath: String?
    public var triggerSource: String?

    public init(
        urls: [String],
        profileName: String = "Default",
        roles: [SpecialistRole] = SpecialistRole.allCases,
        agentKind: AgentKind = .builtInNoShell,
        continuousReReview: Bool = false,
        localRepoPath: String? = nil,
        triggerSource: String? = nil
    ) {
        self.urls = urls
        self.profileName = profileName
        self.roles = roles
        self.agentKind = agentKind
        self.continuousReReview = continuousReReview
        self.localRepoPath = localRepoPath
        self.triggerSource = triggerSource
    }
}

// MARK: - Diff & Syntax Models

public enum SyntaxTokenKind: String, Codable, Sendable, Hashable {
    case plain
    case keyword
    case string
    case comment
    case number
    case type
    case attribute
    case warningBiDi
}

public struct SyntaxToken: Codable, Sendable, Hashable {
    public var location: Int  // UTF-16 offset
    public var length: Int    // UTF-16 length
    public var kind: SyntaxTokenKind

    public init(location: Int, length: Int, kind: SyntaxTokenKind) {
        self.location = location
        self.length = length
        self.kind = kind
    }
}

public enum DiffLineKind: String, Codable, Sendable, Hashable {
    case context
    case addition
    case deletion
    case hunkHeader
    case spacer
    case minifiedNotice
    case findingBadge
}

public struct DiffLine: Codable, Sendable, Hashable {
    public var kind: DiffLineKind
    public var oldLineNumber: Int?
    public var newLineNumber: Int?
    public var text: String
    public var tokens: [SyntaxToken]
    public var hasBiDiEscape: Bool
    public var intralineRanges: [IntRange]

    public init(
        kind: DiffLineKind,
        oldLineNumber: Int? = nil,
        newLineNumber: Int? = nil,
        text: String,
        tokens: [SyntaxToken] = [],
        hasBiDiEscape: Bool = false,
        intralineRanges: [IntRange] = []
    ) {
        self.kind = kind
        self.oldLineNumber = oldLineNumber
        self.newLineNumber = newLineNumber
        self.text = text
        self.tokens = tokens
        self.hasBiDiEscape = hasBiDiEscape
        self.intralineRanges = intralineRanges
    }
}

public struct IntRange: Codable, Sendable, Hashable {
    public var location: Int
    public var length: Int

    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }
}

public struct PairedDiffRow: Codable, Sendable, Identifiable, Hashable {
    public var id: Int
    public var oldLineNumber: Int?
    public var oldText: String
    public var oldKind: DiffLineKind
    public var oldTokens: [SyntaxToken]
    public var oldIntraline: [IntRange]
    public var newLineNumber: Int?
    public var newText: String
    public var newKind: DiffLineKind
    public var newTokens: [SyntaxToken]
    public var newIntraline: [IntRange]
    public var hasBiDiEscape: Bool
    public var findingID: String?
    public var findingSeverity: FindingSeverity?
    public var findingTitle: String?

    public init(
        id: Int,
        oldLineNumber: Int? = nil,
        oldText: String = "",
        oldKind: DiffLineKind = .spacer,
        oldTokens: [SyntaxToken] = [],
        oldIntraline: [IntRange] = [],
        newLineNumber: Int? = nil,
        newText: String = "",
        newKind: DiffLineKind = .spacer,
        newTokens: [SyntaxToken] = [],
        newIntraline: [IntRange] = [],
        hasBiDiEscape: Bool = false,
        findingID: String? = nil,
        findingSeverity: FindingSeverity? = nil,
        findingTitle: String? = nil
    ) {
        self.id = id
        self.oldLineNumber = oldLineNumber
        self.oldText = oldText
        self.oldKind = oldKind
        self.oldTokens = oldTokens
        self.oldIntraline = oldIntraline
        self.newLineNumber = newLineNumber
        self.newText = newText
        self.newKind = newKind
        self.newTokens = newTokens
        self.newIntraline = newIntraline
        self.hasBiDiEscape = hasBiDiEscape
        self.findingID = findingID
        self.findingSeverity = findingSeverity
        self.findingTitle = findingTitle
    }
}

public struct DiffHunk: Codable, Sendable, Hashable {
    public var header: String
    public var oldStart: Int
    public var oldCount: Int
    public var newStart: Int
    public var newCount: Int
    public var lines: [DiffLine]

    public init(
        header: String,
        oldStart: Int,
        oldCount: Int,
        newStart: Int,
        newCount: Int,
        lines: [DiffLine]
    ) {
        self.header = header
        self.oldStart = oldStart
        self.oldCount = oldCount
        self.newStart = newStart
        self.newCount = newCount
        self.lines = lines
    }
}

public struct DiffFile: Codable, Sendable, Identifiable, Hashable {
    public var id: String { path }
    public var path: String
    public var oldPath: String?
    public var language: String
    public var additions: Int
    public var deletions: Int
    public var isMinified: Bool
    public var hasBiDiChars: Bool
    public var hunks: [DiffHunk]
    public var pairedRows: [PairedDiffRow]

    public init(
        path: String,
        oldPath: String? = nil,
        language: String,
        additions: Int,
        deletions: Int,
        isMinified: Bool = false,
        hasBiDiChars: Bool = false,
        hunks: [DiffHunk],
        pairedRows: [PairedDiffRow]
    ) {
        self.path = path
        self.oldPath = oldPath
        self.language = language
        self.additions = additions
        self.deletions = deletions
        self.isMinified = isMinified
        self.hasBiDiChars = hasBiDiChars
        self.hunks = hunks
        self.pairedRows = pairedRows
    }
}

// MARK: - Repository & Intelligence Models

public struct RepositoryRecord: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var provider: ProviderKind
    public var remoteURL: String
    public var numericRepoID: String?
    public var defaultBranch: String
    public var mirrorPath: String?
    public var activeWorktrees: Int
    public var diskUsageBytes: Int64
    public var unattendedPublishAllowed: Bool
    public var lastSyncedAt: Date?
    public var caseCollisionWarning: String?

    public init(
        id: String,
        name: String,
        provider: ProviderKind,
        remoteURL: String,
        numericRepoID: String? = nil,
        defaultBranch: String = "main",
        mirrorPath: String? = nil,
        activeWorktrees: Int = 0,
        diskUsageBytes: Int64 = 0,
        unattendedPublishAllowed: Bool = false,
        lastSyncedAt: Date? = nil,
        caseCollisionWarning: String? = nil
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.remoteURL = remoteURL
        self.numericRepoID = numericRepoID
        self.defaultBranch = defaultBranch
        self.mirrorPath = mirrorPath
        self.activeWorktrees = activeWorktrees
        self.diskUsageBytes = diskUsageBytes
        self.unattendedPublishAllowed = unattendedPublishAllowed
        self.lastSyncedAt = lastSyncedAt
        self.caseCollisionWarning = caseCollisionWarning
    }
}

public struct ChurnHotspot: Codable, Sendable, Hashable {
    public var path: String
    public var commitCount: Int

    public init(path: String, commitCount: Int) {
        self.path = path
        self.commitCount = commitCount
    }
}

public struct RepositoryIntelligence: Codable, Sendable, Identifiable, Hashable {
    public var id: String { repoID }
    public var repoID: String
    public var defaultBranch: String
    public var hasCodeowners: Bool
    public var codeownersSummary: String?
    public var agentInstructionFiles: [String]
    public var prTemplatePath: String?
    public var languageBreakdown: [String: Int]
    public var hotspots: [ChurnHotspot]
    public var updatedAt: Date

    public init(
        repoID: String,
        defaultBranch: String,
        hasCodeowners: Bool,
        codeownersSummary: String? = nil,
        agentInstructionFiles: [String] = [],
        prTemplatePath: String? = nil,
        languageBreakdown: [String: Int] = [:],
        hotspots: [ChurnHotspot] = [],
        updatedAt: Date = Date()
    ) {
        self.repoID = repoID
        self.defaultBranch = defaultBranch
        self.hasCodeowners = hasCodeowners
        self.codeownersSummary = codeownersSummary
        self.agentInstructionFiles = agentInstructionFiles
        self.prTemplatePath = prTemplatePath
        self.languageBreakdown = languageBreakdown
        self.hotspots = hotspots
        self.updatedAt = updatedAt
    }
}

// MARK: - Reviewers, Skills & Integrations

public struct ReviewerProfile: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var role: SpecialistRole
    public var agentKind: AgentKind
    public var description: String
    public var enabled: Bool
    public var healthStatus: String
    public var modelID: String
    public var enforcementMode: String
    public var contextScopes: [String]
    public var skillMarkdown: String
    public var runsCount: Int
    public var caughtCount: Int
    public var avgLatencySec: Int
    public var totalSpendUSD: Double
    public var isDefaultSwarm: Bool

    public init(
        id: String,
        name: String,
        role: SpecialistRole,
        agentKind: AgentKind,
        description: String,
        enabled: Bool = true,
        healthStatus: String = "Ready",
        modelID: String = "default",
        enforcementMode: String = "blocking",
        contextScopes: [String] = ["ownership", "invariants", "language_skills"],
        skillMarkdown: String = "",
        runsCount: Int = 0,
        caughtCount: Int = 0,
        avgLatencySec: Int = 0,
        totalSpendUSD: Double = 0,
        isDefaultSwarm: Bool = false
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.agentKind = agentKind
        self.description = description
        self.enabled = enabled
        self.healthStatus = healthStatus
        self.modelID = modelID
        self.enforcementMode = enforcementMode
        self.contextScopes = contextScopes
        self.skillMarkdown = skillMarkdown
        self.runsCount = runsCount
        self.caughtCount = caughtCount
        self.avgLatencySec = avgLatencySec
        self.totalSpendUSD = totalSpendUSD
        self.isDefaultSwarm = isDefaultSwarm
    }
}

public struct SkillPack: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var description: String
    public var fileGlobs: [String]
    public var defaultSeverity: FindingSeverity
    public var sourcePath: String
    public var sha256: String
    public var enabled: Bool
    public var trusted: Bool
    public var bodyMarkdown: String?

    public init(
        id: String,
        name: String,
        description: String,
        fileGlobs: [String],
        defaultSeverity: FindingSeverity = .medium,
        sourcePath: String,
        sha256: String,
        enabled: Bool = true,
        trusted: Bool = true,
        bodyMarkdown: String? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.fileGlobs = fileGlobs
        self.defaultSeverity = defaultSeverity
        self.sourcePath = sourcePath
        self.sha256 = sha256
        self.enabled = enabled
        self.trusted = trusted
        self.bodyMarkdown = bodyMarkdown
    }
}

public struct SkillCatalogSnapshot: Codable, Sendable {
    public var skills: [SkillPack]
    public var issues: [String]

    public init(skills: [SkillPack], issues: [String] = []) {
        self.skills = skills
        self.issues = issues
    }
}

public struct IntegrationConfig: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var provider: ProviderKind
    public var instanceName: String
    public var baseURL: String
    public var readCredentialRef: String?
    public var publishCredentialRef: String?
    public var authMode: String  // "keychain_split", "cli_reuse_read", "manual", "none"
    public var dataTransferConsentAccepted: Bool
    public var enabled: Bool
    public var lastTestStatus: String?
    public var lastTestAt: Date?
    public var warningMessage: String?
    public var lastTestOK: Bool?
    public var modelName: String?
    public var deepModelName: String?

    public init(
        id: String,
        provider: ProviderKind,
        instanceName: String,
        baseURL: String,
        readCredentialRef: String? = nil,
        publishCredentialRef: String? = nil,
        authMode: String = "keychain_split",
        dataTransferConsentAccepted: Bool = false,
        enabled: Bool = true,
        lastTestStatus: String? = nil,
        lastTestAt: Date? = nil,
        warningMessage: String? = nil,
        lastTestOK: Bool? = nil,
        modelName: String? = nil,
        deepModelName: String? = nil
    ) {
        self.id = id
        self.provider = provider
        self.instanceName = instanceName
        self.baseURL = baseURL
        self.readCredentialRef = readCredentialRef
        self.publishCredentialRef = publishCredentialRef
        self.authMode = authMode
        self.dataTransferConsentAccepted = dataTransferConsentAccepted
        self.enabled = enabled
        self.lastTestStatus = lastTestStatus
        self.lastTestAt = lastTestAt
        self.warningMessage = warningMessage
        self.lastTestOK = lastTestOK
        self.modelName = modelName
        self.deepModelName = deepModelName
    }
}

public struct DiscoveryCandidate: Codable, Sendable, Identifiable, Hashable {
    public var id: String { toolName }
    public var toolName: String
    public var found: Bool
    public var resolvedPath: String?
    public var version: String?
    public var compatible: Bool
    public var authDetected: Bool
    public var authNote: String?
    public var securityNote: String?

    public init(
        toolName: String,
        found: Bool,
        resolvedPath: String? = nil,
        version: String? = nil,
        compatible: Bool = false,
        authDetected: Bool = false,
        authNote: String? = nil,
        securityNote: String? = nil
    ) {
        self.toolName = toolName
        self.found = found
        self.resolvedPath = resolvedPath
        self.version = version
        self.compatible = compatible
        self.authDetected = authDetected
        self.authNote = authNote
        self.securityNote = securityNote
    }
}

// MARK: - Settings, Telemetry & Service Health

public struct TelemetryConfig: Codable, Sendable, Hashable {
    public var enabled: Bool
    public var endpointURL: String
    public var serviceName: String
    public var redactSensitiveAttributes: Bool

    public init(
        enabled: Bool = false,
        endpointURL: String = "http://127.0.0.1:4318/v1/traces",
        serviceName: String = "acrev-engine",
        redactSensitiveAttributes: Bool = true
    ) {
        self.enabled = enabled
        self.endpointURL = endpointURL
        self.serviceName = serviceName
        self.redactSensitiveAttributes = redactSensitiveAttributes
    }
}

public struct ResourceLimitsConfig: Codable, Sendable, Hashable {
    public var maxConcurrentReviews: Int
    public var maxConcurrentAgents: Int
    public var memoryLimitMB: Int
    public var diskQuotaGB: Int
    public var worktreeRetentionHours: Int
    public var jobDeadlineSeconds: Int
    public var dailyCostBudgetUSD: Double
    public var pollIntervalSeconds: Int
    public var preventSleepWhileActive: Bool
    public var unattendedPublishEnabled: Bool
    public var maxAutoCommentsPerPR: Int
    public var notificationsEnabled: Bool
    public var launchAtLogin: Bool
    public var globalHotkeyEnabled: Bool
    public var globalHotkeyPreset: String

    public init(
        maxConcurrentReviews: Int = 3,
        maxConcurrentAgents: Int = 8,
        memoryLimitMB: Int = 2048,
        diskQuotaGB: Int = 10,
        worktreeRetentionHours: Int = 48,
        jobDeadlineSeconds: Int = 600,
        dailyCostBudgetUSD: Double = 25.0,
        pollIntervalSeconds: Int = 180,
        preventSleepWhileActive: Bool = false,
        unattendedPublishEnabled: Bool = false,
        maxAutoCommentsPerPR: Int = 10,
        notificationsEnabled: Bool = true,
        launchAtLogin: Bool = false,
        globalHotkeyEnabled: Bool = false,
        globalHotkeyPreset: String = "Option+Shift+R"
    ) {
        self.maxConcurrentReviews = maxConcurrentReviews
        self.maxConcurrentAgents = maxConcurrentAgents
        self.memoryLimitMB = memoryLimitMB
        self.diskQuotaGB = diskQuotaGB
        self.worktreeRetentionHours = worktreeRetentionHours
        self.jobDeadlineSeconds = jobDeadlineSeconds
        self.dailyCostBudgetUSD = dailyCostBudgetUSD
        self.pollIntervalSeconds = pollIntervalSeconds
        self.preventSleepWhileActive = preventSleepWhileActive
        self.unattendedPublishEnabled = unattendedPublishEnabled
        self.maxAutoCommentsPerPR = maxAutoCommentsPerPR
        self.notificationsEnabled = notificationsEnabled
        self.launchAtLogin = launchAtLogin
        self.globalHotkeyEnabled = globalHotkeyEnabled
        self.globalHotkeyPreset = globalHotkeyPreset
    }
}

public enum WorkspacePurpose: String, Codable, CaseIterable, Sendable, Identifiable {
    case developer, openSource, enterprise
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .developer: "Individual Developer"
        case .openSource: "Open Source Contributor"
        case .enterprise: "Enterprise Engineering"
        }
    }

    public var shortBadge: String {
        switch self {
        case .developer: "DEVELOPER"
        case .openSource: "OPEN SOURCE"
        case .enterprise: "ENTERPRISE"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .developer: "laptopcomputer"
        case .openSource: "globe.americas.fill"
        case .enterprise: "building.2.fill"
        }
    }

    public var tagline: String {
        switch self {
        case .developer:
            "Fast local & PR inner loop with Intent, Correctness, Logic & Contract Verifier, and local Ollama or personal CLIs."
        case .openSource:
            "Zero-token public GitHub PR reviews, fork awareness, API compatibility, regression tests, and local-only draft comments."
        case .enterprise:
            "Custom GitHub/GitLab hosts, Okta/OIDC SSO discovery, corporate LLM gateways, Security, Kubernetes, Requirements & Blast Radius."
        }
    }
}

public struct AutoDetectorConfig: Codable, Sendable, Hashable {
    public var detectKubernetes: Bool
    public var detectSecurityAuth: Bool
    public var detectDatabase: Bool
    public var detectAPIContracts: Bool
    public var detectConcurrency: Bool
    public var detectIntentDrift: Bool
    public var detectOpenSourceContributions: Bool
    public var detectCustomSkillGlobs: Bool
    public var autoRouteModelsByChange: Bool

    public init(
        detectKubernetes: Bool = true,
        detectSecurityAuth: Bool = true,
        detectDatabase: Bool = true,
        detectAPIContracts: Bool = true,
        detectConcurrency: Bool = true,
        detectIntentDrift: Bool = true,
        detectOpenSourceContributions: Bool = true,
        detectCustomSkillGlobs: Bool = true,
        autoRouteModelsByChange: Bool = true
    ) {
        self.detectKubernetes = detectKubernetes
        self.detectSecurityAuth = detectSecurityAuth
        self.detectDatabase = detectDatabase
        self.detectAPIContracts = detectAPIContracts
        self.detectConcurrency = detectConcurrency
        self.detectIntentDrift = detectIntentDrift
        self.detectOpenSourceContributions = detectOpenSourceContributions
        self.detectCustomSkillGlobs = detectCustomSkillGlobs
        self.autoRouteModelsByChange = autoRouteModelsByChange
    }
}

public struct RuntimeCheckResult: Codable, Sendable, Hashable {
    public var ok: Bool
    public var message: String
    public var testedAt: Date

    public init(ok: Bool, message: String, testedAt: Date = Date()) {
        self.ok = ok
        self.message = message
        self.testedAt = testedAt
    }
}

public struct AppSettingsSnapshot: Codable, Sendable, Hashable {
    public var workspaceName: String
    public var operatorStandard: String
    public var riskAdaptiveSelection: Bool
    public var limits: ResourceLimitsConfig
    public var telemetry: TelemetryConfig
    public var activeProfile: String
    public var onboardingCompleted: Bool
    public var manualToolOverrides: [String: String]
    public var githubOAuthClientID: String?
    public var workspacePurpose: WorkspacePurpose?
    public var defaultAgentKind: AgentKind?
    public var runtimeModelOverrides: [String: String]?
    public var selectedGatewayID: String?
    public var runtimeChecks: [String: RuntimeCheckResult]?
    public var enterpriseSSOIssuer: String?
    public var enterpriseSSOCheck: RuntimeCheckResult?
    public var autoDetectors: AutoDetectorConfig?

    public var reviewPurpose: WorkspacePurpose { workspacePurpose ?? .developer }
    public var reviewAgentKind: AgentKind { defaultAgentKind ?? .builtInNoShell }
    public var effectiveAutoDetectors: AutoDetectorConfig { autoDetectors ?? AutoDetectorConfig() }
    public var defaultDispatchProfile: String { riskAdaptiveSelection ? "Auto · \(reviewPurpose.displayName)" : activeProfile }

    public init(
        workspaceName: String = "Principal-Workstation",
        operatorStandard: String = "Principal Staff Standard",
        riskAdaptiveSelection: Bool = true,
        limits: ResourceLimitsConfig = ResourceLimitsConfig(),
        telemetry: TelemetryConfig = TelemetryConfig(),
        activeProfile: String = "Standard",
        onboardingCompleted: Bool = false,
        manualToolOverrides: [String: String] = [:],
        githubOAuthClientID: String? = nil
    ) {
        self.workspaceName = workspaceName
        self.operatorStandard = operatorStandard
        self.riskAdaptiveSelection = riskAdaptiveSelection
        self.limits = limits
        self.telemetry = telemetry
        self.activeProfile = activeProfile
        self.onboardingCompleted = onboardingCompleted
        self.manualToolOverrides = manualToolOverrides
        self.githubOAuthClientID = githubOAuthClientID
    }
}

public struct ServiceStatus: Codable, Sendable, Hashable {
    public var running: Bool
    public var paused: Bool
    public var version: String
    public var protocolVersion: String
    public var mode: String
    public var pid: Int32
    public var uptimeSeconds: Int
    public var activeReviews: Int
    public var queuedReviews: Int
    public var awaitingApproval: Int
    public var failedReviews: Int
    public var memoryFootprintMB: Double
    public var diskUsageMB: Double
    public var socketPath: String
    public var dailyCostUsedUSD: Double
    public var integrityStatus: String
    public var lastEventSeq: Int64

    public init(
        running: Bool,
        paused: Bool,
        version: String = "1.1.0",
        protocolVersion: String = "1.0",
        mode: String = "standard",
        pid: Int32 = 0,
        uptimeSeconds: Int = 0,
        activeReviews: Int = 0,
        queuedReviews: Int = 0,
        awaitingApproval: Int = 0,
        failedReviews: Int = 0,
        memoryFootprintMB: Double = 0,
        diskUsageMB: Double = 0,
        socketPath: String = "",
        dailyCostUsedUSD: Double = 0,
        integrityStatus: String = "dev-adhoc",
        lastEventSeq: Int64 = 0
    ) {
        self.running = running
        self.paused = paused
        self.version = version
        self.protocolVersion = protocolVersion
        self.mode = mode
        self.pid = pid
        self.uptimeSeconds = uptimeSeconds
        self.activeReviews = activeReviews
        self.queuedReviews = queuedReviews
        self.awaitingApproval = awaitingApproval
        self.failedReviews = failedReviews
        self.memoryFootprintMB = memoryFootprintMB
        self.diskUsageMB = diskUsageMB
        self.socketPath = socketPath
        self.dailyCostUsedUSD = dailyCostUsedUSD
        self.integrityStatus = integrityStatus
        self.lastEventSeq = lastEventSeq
    }
}

public struct DoctorCheck: Codable, Sendable, Identifiable, Hashable {
    public var id: String { name }
    public var name: String
    public var passed: Bool
    public var summary: String
    public var remediation: String?

    public init(name: String, passed: Bool, summary: String, remediation: String? = nil) {
        self.name = name
        self.passed = passed
        self.summary = summary
        self.remediation = remediation
    }
}

public struct DoctorReport: Codable, Sendable, Hashable {
    public var healthy: Bool
    public var macOSVersion: String
    public var architecture: String
    public var checks: [DoctorCheck]
    public var discoveredTools: [DiscoveryCandidate]
    public var generatedAt: Date

    public init(
        healthy: Bool,
        macOSVersion: String,
        architecture: String,
        checks: [DoctorCheck],
        discoveredTools: [DiscoveryCandidate],
        generatedAt: Date = Date()
    ) {
        self.healthy = healthy
        self.macOSVersion = macOSVersion
        self.architecture = architecture
        self.checks = checks
        self.discoveredTools = discoveredTools
        self.generatedAt = generatedAt
    }
}

public struct PublishRequest: Codable, Sendable {
    public var jobID: String
    public var findingIDs: [String]
    public var humanApproved: Bool
    public var dryRun: Bool
    public var postToProvider: Bool

    public init(jobID: String, findingIDs: [String], humanApproved: Bool, dryRun: Bool = false, postToProvider: Bool = false) {
        self.jobID = jobID
        self.findingIDs = findingIDs
        self.humanApproved = humanApproved
        self.dryRun = dryRun
        self.postToProvider = postToProvider
    }
}

public struct PublishResult: Codable, Sendable, Hashable {
    public var jobID: String
    public var publishedCount: Int
    public var skippedDuplicates: Int
    public var blockedReasons: [String]
    public var sanitizedPreviews: [String]
    public var dryRun: Bool

    public init(
        jobID: String,
        publishedCount: Int,
        skippedDuplicates: Int,
        blockedReasons: [String],
        sanitizedPreviews: [String],
        dryRun: Bool
    ) {
        self.jobID = jobID
        self.publishedCount = publishedCount
        self.skippedDuplicates = skippedDuplicates
        self.blockedReasons = blockedReasons
        self.sanitizedPreviews = sanitizedPreviews
        self.dryRun = dryRun
    }
}

public struct ReviewEvent: Codable, Sendable, Identifiable, Hashable {
    public var id: Int64 { eventSeq }
    public var eventSeq: Int64
    public var kind: String
    public var jobID: String?
    public var message: String
    public var timestamp: Date

    public init(
        eventSeq: Int64,
        kind: String,
        jobID: String? = nil,
        message: String,
        timestamp: Date = Date()
    ) {
        self.eventSeq = eventSeq
        self.kind = kind
        self.jobID = jobID
        self.message = message
        self.timestamp = timestamp
    }
}

public struct ReviewDetailPayload: Codable, Sendable {
    public var job: ReviewJob
    public var findings: [Finding]
    public var diffFiles: [DiffFile]

    public init(job: ReviewJob, findings: [Finding], diffFiles: [DiffFile]) {
        self.job = job
        self.findings = findings
        self.diffFiles = diffFiles
    }
}

// MARK: - Live GitHub Integration DTOs

public struct GitHubUserProfile: Codable, Sendable, Hashable {
    public var login: String
    public var name: String?
    public var htmlURL: String
    public var publicRepos: Int
    public var totalPrivateRepos: Int?

    public init(
        login: String,
        name: String? = nil,
        htmlURL: String,
        publicRepos: Int = 0,
        totalPrivateRepos: Int? = nil
    ) {
        self.login = login
        self.name = name
        self.htmlURL = htmlURL
        self.publicRepos = publicRepos
        self.totalPrivateRepos = totalPrivateRepos
    }
}

public struct GitHubRepoSummary: Codable, Sendable, Identifiable, Hashable {
    public var id: Int
    public var fullName: String
    public var name: String
    public var isPrivate: Bool
    public var defaultBranch: String
    public var htmlURL: String
    public var openIssuesCount: Int
    public var language: String?
    public var description: String?
    public var pushedAt: Date?

    public init(
        id: Int,
        fullName: String,
        name: String,
        isPrivate: Bool,
        defaultBranch: String,
        htmlURL: String,
        openIssuesCount: Int = 0,
        language: String? = nil,
        description: String? = nil,
        pushedAt: Date? = nil
    ) {
        self.id = id
        self.fullName = fullName
        self.name = name
        self.isPrivate = isPrivate
        self.defaultBranch = defaultBranch
        self.htmlURL = htmlURL
        self.openIssuesCount = openIssuesCount
        self.language = language
        self.description = description
        self.pushedAt = pushedAt
    }
}

public struct GitHubPullRequestSummary: Codable, Sendable, Identifiable, Hashable {
    public var id: Int
    public var number: Int
    public var title: String
    public var description: String?
    public var userLogin: String
    public var headRef: String
    public var headSHA: String
    public var baseRef: String
    public var htmlURL: String
    public var isDraft: Bool
    public var isFork: Bool
    public var updatedAt: Date?

    public init(
        id: Int,
        number: Int,
        title: String,
        userLogin: String,
        headRef: String,
        headSHA: String,
        baseRef: String,
        htmlURL: String,
        isDraft: Bool = false,
        isFork: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.number = number
        self.title = title
        self.userLogin = userLogin
        self.headRef = headRef
        self.headSHA = headSHA
        self.baseRef = baseRef
        self.htmlURL = htmlURL
        self.isDraft = isDraft
        self.isFork = isFork
        self.updatedAt = updatedAt
    }
}

public struct GitHubConnectResult: Codable, Sendable {
    public var user: GitHubUserProfile
    public var integration: IntegrationConfig
    public var repos: [GitHubRepoSummary]
    public var message: String

    public init(
        user: GitHubUserProfile,
        integration: IntegrationConfig,
        repos: [GitHubRepoSummary],
        message: String
    ) {
        self.user = user
        self.integration = integration
        self.repos = repos
        self.message = message
    }
}

public struct GitHubDeviceFlowStart: Codable, Sendable, Hashable {
    public var deviceCode: String
    public var userCode: String
    public var verificationURI: String
    public var expiresIn: Int
    public var interval: Int

    public init(
        deviceCode: String,
        userCode: String,
        verificationURI: String,
        expiresIn: Int,
        interval: Int
    ) {
        self.deviceCode = deviceCode
        self.userCode = userCode
        self.verificationURI = verificationURI
        self.expiresIn = expiresIn
        self.interval = interval
    }
}

public struct GitHubDevicePollResult: Codable, Sendable {
    public var status: String // pending, slow_down, authorized, expired, denied, error
    public var interval: Int?
    public var message: String
    public var connectResult: GitHubConnectResult?

    public init(
        status: String,
        interval: Int? = nil,
        message: String = "",
        connectResult: GitHubConnectResult? = nil
    ) {
        self.status = status
        self.interval = interval
        self.message = message
        self.connectResult = connectResult
    }
}

public struct SharedContextPack: Codable, Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var description: String
    public var markdown: String
    public var repoIDs: [String]
    public var updatedAt: Date

    public init(
        id: String = "pack-\(UUID().uuidString.prefix(8).lowercased())",
        name: String,
        description: String = "",
        markdown: String,
        repoIDs: [String] = [],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.markdown = markdown
        self.repoIDs = repoIDs
        self.updatedAt = updatedAt
    }
}

public struct GeneratedRepoContext: Codable, Sendable, Hashable {
    public var repoID: String
    public var repoName: String
    public var detectedStack: [String]
    public var hasAgentsMD: Bool
    public var hasSkillMD: Bool
    public var agentsMarkdown: String
    public var skillMarkdown: String
    public var guardrailsMarkdown: String
    public var sourceSummary: String

    public init(
        repoID: String,
        repoName: String,
        detectedStack: [String] = [],
        hasAgentsMD: Bool = false,
        hasSkillMD: Bool = false,
        agentsMarkdown: String,
        skillMarkdown: String,
        guardrailsMarkdown: String,
        sourceSummary: String
    ) {
        self.repoID = repoID
        self.repoName = repoName
        self.detectedStack = detectedStack
        self.hasAgentsMD = hasAgentsMD
        self.hasSkillMD = hasSkillMD
        self.agentsMarkdown = agentsMarkdown
        self.skillMarkdown = skillMarkdown
        self.guardrailsMarkdown = guardrailsMarkdown
        self.sourceSummary = sourceSummary
    }
}
