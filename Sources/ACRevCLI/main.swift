import Foundation
import ACRevCore
import ACRevIPC

private func usage() -> String {
    """
    ACRev CLI — standalone macOS PR/MR review companion & universal trigger bridge
    Works seamlessly from Orca, T3, Rex, Cursor, Antigravity, VS Code, Zed, tmux, or Git hooks.

    USAGE:
      acrev [--dev|--demo] [--json] <command> [arguments]

    COMMANDS:
      review|trigger <url...>    Submit one or more PR/MR URLs (or --repo <path> for local Git)
        --repo <path>            Review a local Git checkout (isolated worktree)
        --branch <ref>           Target branch/range (e.g. main..HEAD)
        --staged                 Review staged changes
        --uncommitted            Review uncommitted working tree changes
        --source <tool>          Tag trigger origin (e.g. orca, t3, rex, cursor, vscode, zed, hook)
        --agent <kind>           Agent harness (native, agy, claude, codex, gemini, opencode)
        --profile <name>         Review profile (use Auto for risk-adaptive selection)
        --skill <folder>         Select an enabled skill (repeatable)
        --wait                   Wait for first review (exit 2 if blocked, 3 if still running at deadline)
      skills list                List installed reviewer skill folders
      mcp-serve                  Run native stdio MCP server for Orca, T3, Rex, Cursor, Antigravity, Claude
      jobs list                  List review jobs in the queue and history
      jobs get <job-id>          Inspect a review job and its verified findings
      jobs retry <job> <agent>   Retry a specific failed specialist agent independently
      jobs cancel <job>          Cancel a queued or running review job
      repos sync [repo-id]       Sync repository mirror(s) and persist repo intelligence
      integrations list          List configured integrations
      doctor                     Run local diagnostics and safe tool discovery
      service status             Inspect background review engine health
      service stop               Gracefully stop the background review engine
      service pause              Pause the review queue
      service resume             Resume the review queue
      --help                     Show this help message
    """
}

private func printJSON<T: Encodable>(_ value: T) throws {
    let encoder = RPCCodec.makeEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(value)
    print(String(decoding: data, as: UTF8.self))
}

private func parseAgentKind(_ raw: String?) -> AgentKind {
    switch (raw ?? "").lowercased() {
    case "agy", "antigravity": .externalAntigravity
    case "claude": .externalClaude
    case "codex": .externalCodex
    case "gemini": .externalGemini
    case "opencode": .externalOpenCode
    case "custom": .externalCustom
    default: .builtInNoShell
    }
}

private func resolveSkillRoles(_ requested: [String]?, client: UnixDomainSocketClient) async throws -> [SpecialistRole] {
    if let requested, !requested.isEmpty {
        return requested.map { SpecialistRole(rawValue: $0) }
    }
    let catalog: [SkillPack] = try await client.call(method: RPCProtocol.Method.skillsList, params: EmptyParams())
    let available = Set(catalog.filter(\.enabled).map { SpecialistRole(rawValue: $0.id) })
    let core: [SpecialistRole] = [.security, .correctness, .reliability, .testing]
    let selected = core.filter { available.contains($0) }
    return selected.isEmpty ? Array(available.sorted { $0.rawValue < $1.rawValue }.prefix(1)) : selected
}

// MARK: - Native Stdio Model Context Protocol (MCP) Server

/// Exposes ACRev as a zero-dependency local stdio MCP server so Orca, T3, Rex,
/// Antigravity, Cursor, Claude Code, and Zed can trigger and inspect reviews directly.
private func runMCPServer(client: UnixDomainSocketClient) async {
    let toolDefinitions: [[String: Any]] = [
        [
            "name": "acrev_trigger_review",
            "description": "Trigger a ACRev multi-agent code review for a GitHub PR / GitLab MR URL or local Git repository path.",
            "inputSchema": [
                "type": "object",
                "properties": [
                    "url": ["type": "string", "description": "GitHub PR or GitLab MR URL (optional if repoPath is provided)"],
                    "repoPath": ["type": "string", "description": "Absolute local Git repository path for local branch/diff review"],
                    "source": ["type": "string", "description": "Calling IDE/agent/tool name (e.g. orca, t3, rex, cursor, antigravity, zed)"],
                    "profile": ["type": "string", "description": "Review profile (Standard, Quick, Deep, Security)"],
                    "agent": ["type": "string", "description": "Agent harness (native, agy, claude, codex, gemini, opencode)"],
                    "skills": ["type": "array", "items": ["type": "string"], "description": "Enabled skill folder IDs to run"],
                ],
            ],
        ],
        [
            "name": "acrev_get_review",
            "description": "Fetch live status, gate decision, worktree details, and verified findings for a ACRev job ID.",
            "inputSchema": [
                "type": "object",
                "required": ["jobID"],
                "properties": [
                    "jobID": ["type": "string", "description": "Review job ID returned by acrev_trigger_review"],
                ],
            ],
        ],
        [
            "name": "acrev_list_reviews",
            "description": "List recent ACRev pull request / merge request reviews and their current statuses.",
            "inputSchema": ["type": "object", "properties": [:]],
        ],
        [
            "name": "acrev_service_status",
            "description": "Check ACRev local background engine health, queue depth, memory footprint, and socket status.",
            "inputSchema": ["type": "object", "properties": [:]],
        ],
    ]

    func writeLine(_ dict: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: dict),
           var line = String(data: data, encoding: .utf8)
        {
            line.append("\n")
            FileHandle.standardOutput.write(Data(line.utf8))
        }
    }

    while let line = readLine(strippingNewline: true) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { continue }
        guard let reqData = trimmed.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: reqData) as? [String: Any],
              let method = req["method"] as? String else {
            continue
        }
        let idVal = req["id"]

        if method == "notifications/initialized" || idVal == nil {
            continue
        }

        switch method {
        case "initialize":
            writeLine([
                "jsonrpc": "2.0",
                "id": idVal!,
                "result": [
                    "protocolVersion": "2024-11-05",
                    "capabilities": ["tools": [:]],
                    "serverInfo": ["name": "acrev", "version": "1.0.0"],
                ],
            ])

        case "tools/list":
            writeLine([
                "jsonrpc": "2.0",
                "id": idVal!,
                "result": ["tools": toolDefinitions],
            ])

        case "tools/call":
            let params = req["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? ""
            let args = params["arguments"] as? [String: Any] ?? [:]
            do {
                let textResult: String
                switch name {
                case "acrev_trigger_review", "reviewops_trigger_review":
                    let url = args["url"] as? String
                    let repoPath = args["repoPath"] as? String
                    let source = (args["source"] as? String) ?? "mcp"
                    let profile = (args["profile"] as? String) ?? "Standard"
                    let agent = parseAgentKind(args["agent"] as? String)
                    let targets: [String]
                    if let url, !url.isEmpty {
                        targets = [url]
                    } else if let repoPath, !repoPath.isEmpty {
                        targets = ["local://uncommitted/\(URL(fileURLWithPath: repoPath).lastPathComponent)"]
                    } else {
                        throw IPCError.remote(code: -32602, message: "Provide either 'url' or 'repoPath'.")
                    }
                    let requestedSkills = args["skills"] as? [String]
                    let selected = try await resolveSkillRoles(requestedSkills, client: client)
                    let batch = BatchSubmissionRequest(
                        urls: targets,
                        profileName: profile,
                        roles: selected,
                        agentKind: agent,
                        localRepoPath: repoPath,
                        triggerSource: source
                    )
                    let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: batch)
                    let encoded = try RPCCodec.makeEncoder().encode(jobs)
                    textResult = String(decoding: encoded, as: UTF8.self)

                case "acrev_get_review", "reviewops_get_review":
                    guard let jobID = args["jobID"] as? String, !jobID.isEmpty else {
                        throw IPCError.remote(code: -32602, message: "Missing required 'jobID'.")
                    }
                    let detail: ReviewDetailPayload = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: jobID))
                    let encoded = try RPCCodec.makeEncoder().encode(detail)
                    textResult = String(decoding: encoded, as: UTF8.self)

                case "acrev_list_reviews", "reviewops_list_reviews":
                    let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsList, params: EmptyParams())
                    let encoded = try RPCCodec.makeEncoder().encode(jobs)
                    textResult = String(decoding: encoded, as: UTF8.self)

                case "acrev_service_status", "reviewops_service_status":
                    let status: ServiceStatus = try await client.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams())
                    let encoded = try RPCCodec.makeEncoder().encode(status)
                    textResult = String(decoding: encoded, as: UTF8.self)

                default:
                    throw IPCError.remote(code: -32601, message: "Unknown tool: \(name)")
                }

                writeLine([
                    "jsonrpc": "2.0",
                    "id": idVal!,
                    "result": [
                        "content": [["type": "text", "text": textResult]],
                        "isError": false,
                    ],
                ])
            } catch {
                writeLine([
                    "jsonrpc": "2.0",
                    "id": idVal!,
                    "result": [
                        "content": [["type": "text", "text": "ACRev error: \(error.localizedDescription)"]],
                        "isError": true,
                    ],
                ])
            }

        default:
            writeLine([
                "jsonrpc": "2.0",
                "id": idVal!,
                "error": ["code": -32601, "message": "Unsupported MCP method: \(method)"],
            ])
        }
    }
}

@main
struct ACRevCLIMain {
    static func main() async {
        var rawArgs = Array(CommandLine.arguments.dropFirst())
        let jsonOutput = rawArgs.contains("--json")
        rawArgs.removeAll { $0 == "--json" }

        let mode: AppPaths.Mode
        if rawArgs.contains("--demo") {
            mode = .demo
            rawArgs.removeAll { $0 == "--demo" }
        } else if rawArgs.contains("--dev") {
            mode = .dev
            rawArgs.removeAll { $0 == "--dev" }
        } else {
            mode = .standard
        }

        if rawArgs.isEmpty || rawArgs.contains("--help") || rawArgs.contains("-h") {
            print(usage())
            return
        }

        let paths = AppPaths(mode: mode)
        let token = try? String(contentsOf: paths.devTokenURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: token)

        let cmd = rawArgs[0]
        let rest = Array(rawArgs.dropFirst())

        do {
            switch (cmd, rest.first) {
            case ("mcp-serve", _):
                await runMCPServer(client: client)

            case ("skills", "list"):
                let catalog: SkillCatalogSnapshot = try await client.call(method: RPCProtocol.Method.skillsCatalog, params: EmptyParams())
                if jsonOutput {
                    try printJSON(catalog)
                } else {
                    for pack in catalog.skills { print("\(pack.id)  \(pack.enabled ? "enabled" : "disabled")  \(pack.name)") }
                    for issue in catalog.issues { fputs(issue + "\n", stderr) }
                }

            case ("service", "status"):
                let status: ServiceStatus = try await client.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams())
                if jsonOutput {
                    try printJSON(status)
                } else {
                    print("Engine: running=\(status.running) paused=\(status.paused) mode=\(status.mode) pid=\(status.pid)")
                    print("Queue: active=\(status.activeReviews) queued=\(status.queuedReviews) awaiting_approval=\(status.awaitingApproval) failed=\(status.failedReviews)")
                    print(String(format: "Resources: phys_footprint=%.1f MB disk=%.1f MB socket=%@", status.memoryFootprintMB, status.diskUsageMB, status.socketPath))
                }

            case ("service", "stop"):
                let res: BoolResult = try await client.call(method: RPCProtocol.Method.serviceStop, params: EmptyParams())
                jsonOutput ? try printJSON(res) : print(res.message)

            case ("service", "pause"):
                let res: BoolResult = try await client.call(method: RPCProtocol.Method.servicePause, params: EmptyParams())
                jsonOutput ? try printJSON(res) : print(res.message)

            case ("service", "resume"):
                let res: BoolResult = try await client.call(method: RPCProtocol.Method.serviceResume, params: EmptyParams())
                jsonOutput ? try printJSON(res) : print(res.message)

            case ("review", _), ("trigger", _):
                var urls: [String] = []
                var repoPath: String?
                var branchRef = "HEAD"
                var localMode = "uncommitted"
                var source = "cli"
                var profile = "Standard"
                var agentRaw: String?
                var requestedSkills: [String] = []
                var waitForCompletion = false

                var i = 0
                while i < rest.count {
                    let arg = rest[i]
                    switch arg {
                    case "--repo":
                        if i + 1 < rest.count {
                            let raw = rest[i + 1]
                            repoPath = raw == "." ? FileManager.default.currentDirectoryPath : URL(fileURLWithPath: raw).standardizedFileURL.path
                            i += 2
                        } else { i += 1 }
                    case "--branch":
                        if i + 1 < rest.count { branchRef = rest[i + 1]; localMode = "branch"; i += 2 } else { i += 1 }
                    case "--staged":
                        localMode = "staged"; i += 1
                    case "--uncommitted":
                        localMode = "uncommitted"; i += 1
                    case "--source":
                        if i + 1 < rest.count { source = rest[i + 1]; i += 2 } else { i += 1 }
                    case "--profile":
                        if i + 1 < rest.count { profile = rest[i + 1]; i += 2 } else { i += 1 }
                    case "--agent":
                        if i + 1 < rest.count { agentRaw = rest[i + 1]; i += 2 } else { i += 1 }
                    case "--skill":
                        guard i + 1 < rest.count else { throw IPCError.remote(code: -32602, message: "--skill requires a folder ID") }
                        requestedSkills.append(rest[i + 1]); i += 2
                    case "--wait":
                        waitForCompletion = true; i += 1
                    default:
                        if !arg.hasPrefix("--") { urls.append(arg) }
                        i += 1
                    }
                }

                if urls.isEmpty, let repoPath {
                    urls = ["local://\(localMode)/\(branchRef)"]
                }
                guard !urls.isEmpty else {
                    fputs("Error: provide at least one PR/MR URL or --repo <path>.\n", stderr)
                    exit(2)
                }

                let selected = try await resolveSkillRoles(requestedSkills.isEmpty ? nil : requestedSkills, client: client)
                let req = BatchSubmissionRequest(
                    urls: urls,
                    profileName: profile,
                    roles: selected,
                    agentKind: parseAgentKind(agentRaw),
                    localRepoPath: repoPath,
                    triggerSource: source
                )
                let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: req)

                if waitForCompletion, let first = jobs.first {
                    var current = first
                    let settings: AppSettingsSnapshot? = try? await client.call(method: RPCProtocol.Method.settingsGet, params: EmptyParams())
                    let timeout = max(30, min(3600, settings?.limits.jobDeadlineSeconds ?? 600))
                    let deadline = Date().addingTimeInterval(TimeInterval(timeout))
                    while current.status.isActive && Date() < deadline {
                        try await Task.sleep(nanoseconds: 500_000_000)
                        current = try await client.call(method: RPCProtocol.Method.jobsGet, params: IDParam(id: first.id))
                    }
                    let detail: ReviewDetailPayload = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: current.id))
                    if jsonOutput {
                        try printJSON(detail)
                    } else {
                        print("\(detail.job.status.displayName) \(detail.job.id) [source=\(source)] gate=\(detail.job.gateStatus ?? "PENDING") findings=\(detail.findings.count)")
                        for f in detail.findings {
                            print("  [\(f.severity.displayName.uppercased())] \(f.filePath):\(f.lineNumber) — \(f.title)")
                        }
                    }
                    if detail.job.status.isActive { exit(3) }
                    if [.failed, .partialFailure, .cancelled, .stale].contains(detail.job.status) { exit(1) }
                    if detail.job.gateStatus == "BLOCKED" || detail.job.criticalCount > 0 {
                        exit(2)
                    }
                } else if jsonOutput {
                    try printJSON(jobs)
                } else {
                    print("Submitted \(jobs.count) review job(s) [source=\(source)]:")
                    for job in jobs {
                        print("  - \(job.id): \(job.pr.repoName)#\(job.pr.prNumber) [\(job.status.displayName)]")
                    }
                }

            case ("jobs", "list"):
                let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsList, params: EmptyParams())
                if jsonOutput {
                    try printJSON(jobs)
                } else if jobs.isEmpty {
                    print("No review jobs found.")
                } else {
                    for job in jobs {
                        print("\(job.id)\t\(job.status.rawValue)\t\(job.pr.repoName)#\(job.pr.prNumber)\tfindings=\(job.findingsCount)\tsource=\(job.triggerSource ?? "desktop")")
                    }
                }

            case ("jobs", "get"):
                guard rest.count >= 2 else {
                    fputs("Usage: acrev jobs get <job-id>\n", stderr)
                    exit(2)
                }
                let detail: ReviewDetailPayload = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: rest[1]))
                if jsonOutput {
                    try printJSON(detail)
                } else {
                    print("\(detail.job.id) · \(detail.job.pr.repoName)#\(detail.job.pr.prNumber) · \(detail.job.status.displayName) · gate=\(detail.job.gateStatus ?? "N/A")")
                    for f in detail.findings {
                        print("  [\(f.severity.displayName.uppercased())] \(f.filePath):\(f.lineNumber) — \(f.title)")
                    }
                }

            case ("jobs", "retry"):
                guard rest.count >= 3 else {
                    fputs("Usage: acrev jobs retry <job-id> <agent-run-id>\n", stderr)
                    exit(2)
                }
                let job: ReviewJob = try await client.call(
                    method: RPCProtocol.Method.jobsRetryAgent,
                    params: RetryAgentParam(jobID: rest[1], agentRunID: rest[2])
                )
                jsonOutput ? try printJSON(job) : print("Retried agent on \(job.id); status now \(job.status.displayName).")

            case ("jobs", "cancel"):
                guard rest.count >= 2 else {
                    fputs("Usage: acrev jobs cancel <job-id>\n", stderr)
                    exit(2)
                }
                let job: ReviewJob = try await client.call(method: RPCProtocol.Method.jobsCancel, params: IDParam(id: rest[1]))
                jsonOutput ? try printJSON(job) : print("Cancelled \(job.id).")

            case ("repos", "sync"):
                let repoID = rest.count >= 2 ? rest[1] : ""
                let res: BoolResult = try await client.call(method: RPCProtocol.Method.reposSync, params: IDParam(id: repoID))
                jsonOutput ? try printJSON(res) : print(res.message)

            case ("integrations", "list"):
                let list: [IntegrationConfig] = try await client.call(method: RPCProtocol.Method.integrationsList, params: EmptyParams())
                if jsonOutput {
                    try printJSON(list)
                } else if list.isEmpty {
                    print("No integrations configured.")
                } else {
                    for item in list {
                        print("\(item.id)\t\(item.provider.displayName)\t\(item.instanceName)\t\(item.baseURL)")
                    }
                }

            case ("doctor", _):
                let report: DoctorReport
                if let remote: DoctorReport = try? await client.call(method: RPCProtocol.Method.doctorRun, params: EmptyParams()) {
                    report = remote
                } else {
                    let tools = EnvironmentDiscovery.discover(tools: ["git", "gh", "glab", "agy", "claude", "codex", "gemini", "opencode", "ollama"])
                    #if arch(arm64)
                    let arch = "arm64"
                    #else
                    let arch = "x86_64"
                    #endif
                    let checks = [
                        DoctorCheck(name: "Architecture", passed: arch == "arm64", summary: "Running on \(arch)"),
                        DoctorCheck(name: "IPC Socket Path", passed: paths.socketPath.utf8.count <= 103, summary: "\(paths.socketPath) (\(paths.socketPath.utf8.count)/103 bytes)"),
                        DoctorCheck(name: "Background Engine", passed: true, summary: "Not currently running (start ACRev.app or acrev-engine)."),
                        DoctorCheck(name: "Git CLI", passed: tools.first(where: { $0.toolName == "git" })?.compatible == true, summary: tools.first(where: { $0.toolName == "git" })?.version ?? "not found"),
                    ]
                    report = DoctorReport(
                        healthy: checks.allSatisfy(\.passed),
                        macOSVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                        architecture: arch,
                        checks: checks,
                        discoveredTools: tools
                    )
                }
                if jsonOutput {
                    try printJSON(report)
                } else {
                    print("ACRev Doctor — healthy=\(report.healthy) arch=\(report.architecture)")
                    for check in report.checks {
                        print("  [\(check.passed ? "OK" : "FAIL")] \(check.name): \(check.summary)")
                    }
                    print("Discovered tools:")
                    for tool in report.discoveredTools {
                        let status = tool.found ? (tool.version ?? "found") : "not found"
                        print("  - \(tool.toolName): \(status)\(tool.resolvedPath.map { " (\($0))" } ?? "")")
                    }
                }

            default:
                fputs("Unknown command: \(cmd) \(rest.joined(separator: " "))\n\n\(usage())\n", stderr)
                exit(2)
            }
        } catch {
            if jsonOutput {
                let err = ["error": error.localizedDescription]
                try? printJSON(err)
            } else {
                fputs("Error: \(error.localizedDescription)\n", stderr)
            }
            exit(1)
        }
    }
}
