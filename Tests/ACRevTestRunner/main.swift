import Foundation
import ACRevCore
import ACRevIPC
import SQLite3

struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String = "Assertion failed", line: Int = #line) throws {
    if !condition() {
        throw TestFailure(description: "Line \(line): \(message)")
    }
}

private func expectThrows(_ message: String = "Expected throw", line: Int = #line, _ body: () throws -> Void) throws {
    do {
        try body()
        throw TestFailure(description: "Line \(line): \(message)")
    } catch is TestFailure {
        throw TestFailure(description: "Line \(line): \(message)")
    } catch {
        // Expected error thrown
    }
}

private func makeTempDir(_ prefix: String) throws -> URL {
    let url = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(12))", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func createSampleLocalRepo(at repoURL: URL) throws {
    try FileManager.default.createDirectory(at: repoURL, withIntermediateDirectories: true)
    let env = GitWorktreeManager.hardenedEnvironment()
    _ = try ProcessRunner.run(executable: "/usr/bin/git", arguments: ["init", "-b", "main", repoURL.path], environment: env)
    _ = try ProcessRunner.run(executable: "/usr/bin/git", arguments: ["-C", repoURL.path, "config", "user.email", "test@acrev.local"], environment: env)
    _ = try ProcessRunner.run(executable: "/usr/bin/git", arguments: ["-C", repoURL.path, "config", "user.name", "ACRev Test"], environment: env)
    try "* @acme/core\n".write(to: repoURL.appendingPathComponent("CODEOWNERS"), atomically: true, encoding: .utf8)
    try "# Agent rules\n".write(to: repoURL.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
    try "public func hello() -> String { \"hi\" }\n".write(to: repoURL.appendingPathComponent("Hello.swift"), atomically: true, encoding: .utf8)
    _ = try ProcessRunner.run(executable: "/usr/bin/git", arguments: ["-C", repoURL.path, "add", "."], environment: env)
    let res = try ProcessRunner.run(executable: "/usr/bin/git", arguments: ["-C", repoURL.path, "commit", "-m", "initial"], environment: env)
    try expect(res.exitCode == 0, "git commit failed: \(res.stderr)")
}

// MARK: - Core Unit Tests

func unitTests() -> [(String, @Sendable () async throws -> Void)] {
    [
        ("Only exact added lines count as matched evidence", {
            let raw = "diff --git a/src/a.py b/src/a.py\n--- a/src/a.py\n+++ b/src/a.py\n@@ -1,1 +1,2 @@\n unchanged\n+changed\n"
            let files = DiffEngine.parseUnifiedDiff(raw)
            try expect(ReviewContext.addedLines(files: files) == "src/a.py:2 changed\n")
            let runner = LiveAgentRunner()
            let result = try await runner.parseFindingsJSON(
                from: #"{"findings":[{"title":"valid","filePath":"src/a.py","lineNumber":2},{"title":"context","filePath":"src/a.py","lineNumber":1},{"title":"suffix","filePath":"a.py","lineNumber":2}]}"#,
                jobID: "case", role: .correctness, diffFiles: files)
            try expect(result.map(\.evidence.verifiedInDiff) == [true, false, false])
            try expect(result[0].evidence.snippet.contains("+ changed"))
            for invalid in ["malformed", #"{"findings":[{"title":"missing location"}]}"#] {
                do {
                    _ = try await runner.parseFindingsJSON(from: invalid, jobID: "case", role: .testing, diffFiles: files)
                    throw TestFailure(description: "Invalid agent output was accepted")
                } catch is ProviderError {}
            }
        }),
        ("Local review context includes bounded, numbered excerpts from the worktree", {
            let root = try makeTempDir("acrev-context")
            defer { try? FileManager.default.removeItem(at: root) }
            try "def example():\n    return 42\n".write(to: root.appendingPathComponent("a.py"), atomically: true, encoding: .utf8)
            let files = DiffEngine.parseUnifiedDiff("diff --git a/a.py b/a.py\n--- a/a.py\n+++ b/a.py\n@@ -1,1 +1,2 @@\n def example():\n+    return 42\n")
            let excerpt = ReviewContext.excerpts(files: files, root: root)
            try expect(excerpt.contains("2     return 42"))
            try expect(excerpt.count <= 5200)
        }),
        ("SQLite WAL persistence and VACUUM INTO backup", {
            let dir = try makeTempDir("ro-unit-wal")
            defer { try? FileManager.default.removeItem(at: dir) }

            let store = try SQLiteStore(databaseURL: dir.appendingPathComponent("acrev.db"), backupsURL: dir.appendingPathComponent("backups"))
            let version = try await store.schemaVersion()
            try expect(version == SQLiteStore.currentSchemaVersion, "schema version mismatch")

            let intel = RepositoryIntelligence(
                repoID: "repo-test",
                defaultBranch: "main",
                hasCodeowners: true,
                agentInstructionFiles: ["AGENTS.md"],
                languageBreakdown: ["swift": 12],
                hotspots: [ChurnHotspot(path: "Sources/App.swift", commitCount: 9)]
            )
            try await store.upsertRepoIntelligence(intel)
            let backupURL = try await store.backupDatabase(tag: "test")
            try expect(FileManager.default.fileExists(atPath: backupURL.path), "backup file missing")
            await store.close()

            let reopened = try SQLiteStore(databaseURL: dir.appendingPathComponent("acrev.db"), backupsURL: dir.appendingPathComponent("backups"))
            let loaded = try await reopened.getRepoIntelligence(repoID: "repo-test")
            try expect(loaded?.defaultBranch == "main", "defaultBranch mismatch")
            try expect(loaded?.hasCodeowners == true, "hasCodeowners mismatch")
            try expect(loaded?.hotspots.first?.path == "Sources/App.swift", "hotspot mismatch")
            await reopened.close()
        }),
        ("SQLite rejects newer schema version cleanly", {
            let dir = try makeTempDir("ro-unit-schema")
            defer { try? FileManager.default.removeItem(at: dir) }
            let dbURL = dir.appendingPathComponent("future.db")

            var handle: OpaquePointer?
            try expect(sqlite3_open(dbURL.path, &handle) == SQLITE_OK)
            try expect(sqlite3_exec(handle, "PRAGMA user_version = 99;", nil, nil, nil) == SQLITE_OK)
            sqlite3_close(handle)

            var threwExpected = false
            do {
                _ = try SQLiteStore(databaseURL: dbURL, backupsURL: dir.appendingPathComponent("backups"))
            } catch let err as SQLiteError {
                if case .schemaNewerThanApp(let dbV, let appV) = err {
                    try expect(dbV == 99 && appV == SQLiteStore.currentSchemaVersion)
                    threwExpected = true
                }
            }
            try expect(threwExpected, "expected schemaNewerThanApp error")
        }),
        ("Hardened Git flags contain all safety overrides", {
            let args = GitWorktreeManager.hardenedGitConfigArgs()
            let joined = args.joined(separator: " ")
            for flag in [
                "core.hooksPath=/dev/null",
                "core.fsmonitor=false",
                "protocol.allow=never",
                "protocol.https.allow=always",
                "submodule.recurse=false",
                "safe.bareRepository=explicit",
                "gc.auto=0",
                "filter.lfs.clean=false",
            ] {
                try expect(joined.contains(flag), "missing hardened git flag: \(flag)")
            }
            let env = GitWorktreeManager.hardenedEnvironment()
            try expect(env["GIT_CONFIG_NOSYSTEM"] == "1")
            try expect(env["GIT_CONFIG_GLOBAL"] == "/dev/null")
            try expect(env["GIT_ATTR_NOSYSTEM"] == "1")
        }),
        ("DiffEngine paired rows, BiDi escaping, and 200KB minified guard", {
            let files = DiffEngine.parseUnifiedDiff(DemoFixtures.samplePaymentsDiff)
            try expect(files.count == 2)
            try expect(files[0].hasBiDiChars, "expected BiDi U+202E detection")
            try expect(files[0].pairedRows.contains(where: { $0.newText.contains("[RLO]") }), "expected [RLO] escape marker")

            let hugeLine = String(repeating: "a", count: DiffEngine.maxLineBytes + 500)
            let hugeDiff = "diff --git a/bundle.min.js b/bundle.min.js\n--- a/bundle.min.js\n+++ b/bundle.min.js\n@@ -1,1 +1,1 @@\n+\(hugeLine)\n"
            let parsedHuge = DiffEngine.parseUnifiedDiff(hugeDiff)
            try expect(parsedHuge.first?.isMinified == true)
            try expect(parsedHuge.first?.pairedRows.contains(where: { $0.newKind == .minifiedNotice }) == true)
        }),
        ("OutboundSanitizer strips suggestion blocks, images, HTML, mentions, and secrets", {
            let fakeGH = ["ghp", "_", "ABCDEFGHIJKLMNOPQRSTUVWXYZ123456"].joined()
            let raw = "Look:\n```suggestion\nrm -rf /\n```\n![px](https://attacker.example/t)\n<script>alert(1)</script>\nPing @everyone!\nToken: \(fakeGH) CANARY_SECRET_XYZ"
            let marker = OutboundSanitizer.idempotencyMarker(repoID: "r1", prNumber: 42, headSHA: "abc", findingID: "f1")
            let result = OutboundSanitizer.sanitizeOutboundComment(raw, idempotencyMarker: marker)
            try expect(result.blockedSecret)
            try expect(!result.body.contains("rm -rf /"))
            try expect(!result.body.contains("attacker.example"))
            try expect(!result.body.contains("<script>"))
            try expect(!result.body.contains("ghp_"))
            try expect(!result.body.contains("CANARY_SECRET_XYZ"))
            try expect(result.body.contains("`@everyone`"))
            try expect(result.body.contains(marker))
        }),
        ("SkillPackLoader rejects worktree and oversized skills + linear glob", {
            let dir = try makeTempDir("ro-unit-skill")
            defer { try? FileManager.default.removeItem(at: dir) }
            let wtDir = dir.appendingPathComponent("worktree", isDirectory: true)
            try FileManager.default.createDirectory(at: wtDir, withIntermediateDirectories: true)
            try expectThrows("must reject PR worktree skills") {
                _ = try SkillPackLoader.loadApprovedSkills(from: wtDir, worktreeRoot: wtDir)
            }
            let approved = dir.appendingPathComponent("skills/huge", isDirectory: true)
            try FileManager.default.createDirectory(at: approved, withIntermediateDirectories: true)
            try String(repeating: "x", count: SkillPackLoader.maxFileBytes + 10).write(to: approved.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
            try expectThrows("must reject oversized SKILL.md") {
                _ = try SkillPackLoader.loadApprovedSkills(from: dir.appendingPathComponent("skills"))
            }
            try expect(SkillPackLoader.matchesGlob("*.swift", path: "App.swift"))
            try expect(!SkillPackLoader.matchesGlob("*.swift", path: "App.go"))
        }),
        ("Folder skill catalog installs defaults, discovers and safely manages custom reviewers", {
            let root = try makeTempDir("acrev-skills")
            defer { try? FileManager.default.removeItem(at: root) }
            try SkillPackLoader.installDefaults(into: root)
            let initial = try SkillPackLoader.catalog(from: root)
            try expect(initial.skills.count == 15)
            try expect(initial.skills.filter(\.enabled).count == 12)
            try expect(initial.skills.allSatisfy { $0.bodyMarkdown?.isEmpty == false && $0.sha256.count == 64 })
            let custom = root.appendingPathComponent("kubernetes-policy", isDirectory: true)
            try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: false)
            let file = custom.appendingPathComponent("SKILL.md")
            try """
            ---
            name: Kubernetes Policy
            description: Check deployment safeguards.
            globs: **/*.yaml, *.yml
            severity: high
            enabled: true
            ---
            Look for missing resource limits and unsafe permissions.
            """.write(to: file, atomically: true, encoding: .utf8)
            let scanned = try SkillPackLoader.catalog(from: root)
            guard var pack = scanned.skills.first(where: { $0.id == "kubernetes-policy" }) else {
                throw TestFailure(description: "custom folder was not discovered")
            }
            try expect(pack.enabled && pack.name == "Kubernetes Policy")
            try expect(SkillPackLoader.matches(pack, paths: ["deployment.yaml"]))
            try expect(!SkillPackLoader.matches(pack, paths: ["Sources/App.swift"]))
            let role = SpecialistRole(rawValue: pack.id)
            let encoded = try RPCCodec.encode(role)
            let decoded = try RPCCodec.decode(SpecialistRole.self, from: encoded)
            try expect(decoded == role)
            let oldRole = try RPCCodec.decode(SpecialistRole.self, from: Data("\"security\"".utf8))
            try expect(oldRole == .security)
            let oldHash = pack.sha256
            pack.enabled = false
            pack.bodyMarkdown = "Check termination grace periods."
            let updated = try SkillPackLoader.save(pack, into: root)
            try expect(!updated.enabled && updated.sha256 != oldHash)
            try SkillPackLoader.installDefaults(into: root)
            let afterReseed = try SkillPackLoader.loadSkillFile(at: file, approvedRoot: root)
            try expect(afterReseed.sha256 == updated.sha256)
            let outside = try makeTempDir("acrev-outside")
            defer { try? FileManager.default.removeItem(at: outside) }
            try "Untrusted prompt".write(to: outside.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
            try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("escape"), withDestinationURL: outside)
            let partial = try SkillPackLoader.catalog(from: root)
            try expect(partial.issues.count == 1)
            try expect(partial.skills.count == 16)
            try SkillPackLoader.remove(id: pack.id, from: root)
            let removed = try SkillPackLoader.catalog(from: root)
            try expect(!removed.skills.contains { $0.id == pack.id })
            try expectThrows { try SkillPackLoader.remove(id: "security", from: root) }
        }),
        ("OTLP exporter redacts sensitive attributes and respects disabled flag", {
            let exporter = OTLPExporter()
            let span = OTLPExporter.SpanRecord(
                name: "reviewops.job.execute",
                startNanos: 1,
                endNanos: 2,
                statusOK: true,
                attributes: [
                    "reviewops.job_status": "completed",
                    "gen_ai.prompt": "CANARY_SECRET_PROMPT_LEAK",
                    "repo.local_path": "/Users/secret/private-repo",
                ]
            )
            let cfg = TelemetryConfig(enabled: false, endpointURL: "http://127.0.0.1:1/v1/traces", redactSensitiveAttributes: true)
            let sent = await exporter.export(spans: [span], config: cfg)
            try expect(!sent)
            let payload = try await exporter.buildPayloadJSON(spans: [span], config: cfg)
            let text = String(decoding: payload, as: UTF8.self)
            try expect(text.contains("completed"))
            try expect(!text.contains("CANARY_SECRET_PROMPT_LEAK"))
            try expect(!text.contains("/Users/secret/private-repo"))
        }),
        ("OTLP uses Unix timestamps and limits trigger labels in traces and logs", {
            let clock = OTLPExporter.SpanClock()
            try expect(clock.startNanos > 1_700_000_000_000_000_000)
            try expect(clock.elapsedNanos < 60_000_000_000)
            try expect(OTLPExporter.sourceCategory("T3") == "t3")
            try expect(OTLPExporter.sourceCategory("rex") == "rex")
            try expect(OTLPExporter.sourceCategory("orca") == "orca")
            let source = OTLPExporter.sourceCategory("sensitive/path")
            try expect(source == "other")
            let attrs = ["reviewops.trigger_source": source, "reviewops.execution_mode": "simulated", "repo": "private-fixture"]
            let exporter = OTLPExporter()
            let cfg = TelemetryConfig()
            let span = OTLPExporter.SpanRecord(name: "reviewops.job.execute", startNanos: clock.startNanos, endNanos: clock.startNanos + clock.elapsedNanos, statusOK: true, attributes: attrs)
            let log = OTLPExporter.LogRecord(severityText: "INFO", severityNumber: 9, body: "complete", attributes: attrs)
            let traces = try await exporter.buildPayloadJSON(spans: [span], config: cfg)
            let logs = try await exporter.buildLogsPayloadJSON(logs: [log], config: cfg)
            for data in [traces, logs] {
                let text = String(decoding: data, as: UTF8.self)
                try expect(text.contains("simulated") && text.contains("other"))
                try expect(!text.contains("private-fixture"))
            }
            let disabled = await exporter.exportLogs(logs: [log], config: cfg)
            try expect(!disabled)
        }),
        ("DemoFixtures deterministic offline workspace with live in-flight review & 12 specialists", {
            let dir = try makeTempDir("ro-unit-demo")
            defer { try? FileManager.default.removeItem(at: dir) }
            let store = try SQLiteStore(databaseURL: dir.appendingPathComponent("demo.db"), backupsURL: dir.appendingPathComponent("backups"))
            try await DemoFixtures.seedDemoStore(store)
            let jobs = try await store.listJobs()
            let repos = try await store.listRepositories()
            let reviewers = DemoFixtures.defaultReviewers()
            try expect(jobs.count == 5, "expected 5 seeded demo jobs")
            try expect(jobs.contains(where: { $0.id == "demo-job-128" && $0.status == .running }), "expected live in-flight review demo-job-128")
            try expect(repos.count == 3, "expected 3 seeded repos")
            try expect(reviewers.count == 12, "expected all 12 P0 specialist reviewers")
            try expect(SpecialistRole.allCases.count == 12, "expected 12 SpecialistRole cases")
            try expect(DemoFixtures.sampleTenPRBatchURLs.count == 10, "expected 10-PR batch preset")
            await store.close()
        }),
        ("RiskAdaptiveSelector routes all P1 change surfaces accurately", {
            let auth = RiskAdaptiveSelector.selectReviewers(forPaths: ["Sources/Auth/SessionVerifier.swift"])
            try expect(auth.roles.contains(.security) && auth.roles.contains(.correctness) && auth.roles.contains(.testing))

            let sql = RiskAdaptiveSelector.selectReviewers(forPaths: ["db/migrations/004_ledger.sql"])
            try expect(sql.roles.contains(.database) && sql.roles.contains(.reliability) && sql.roles.contains(.performance))

            let k8s = RiskAdaptiveSelector.selectReviewers(forPaths: ["deploy/k8s/helm/values.yaml"])
            try expect(k8s.roles.contains(.reliability) && k8s.roles.contains(.security) && k8s.roles.contains(.architecture))

            let api = RiskAdaptiveSelector.selectReviewers(forPaths: ["Sources/API/WebhookHandler.swift"])
            try expect(api.roles.contains(.apiCompatibility) && api.roles.contains(.documentation))

            let conc = RiskAdaptiveSelector.selectReviewers(forPaths: ["internal/queue/worker_pool.go"])
            try expect(conc.roles.contains(.concurrency) && conc.roles.contains(.performance))

            let pay = RiskAdaptiveSelector.selectReviewers(forPaths: ["Sources/Billing/RefundProcessor.swift"])
            try expect(pay.roles.contains(.security) && pay.roles.contains(.database))

            let docs = RiskAdaptiveSelector.selectReviewers(forPaths: ["README.md", "docs/guide.md"])
            try expect(docs.roles == [.documentation, .requirements])

            let ollama = EnvironmentDiscovery.discoverSingle(tool: "ollama")
            try expect(ollama.toolName == "ollama")
            let gemini = EnvironmentDiscovery.discoverSingle(tool: "gemini")
            try expect(gemini.toolName == "gemini")
            let opencode = EnvironmentDiscovery.discoverSingle(tool: "opencode")
            try expect(opencode.toolName == "opencode")
        }),
        ("EndpointValidator blocks cloud metadata and plaintext remote HTTP", {
            try expectThrows("metadata IP blocked") { _ = try EndpointValidator.validate("http://169.254.169.254/latest/meta-data") }
            try expectThrows("remote plaintext http blocked") { _ = try EndpointValidator.validate("http://api.github.com") }
            _ = try EndpointValidator.validate("https://api.github.com")
            _ = try EndpointValidator.validate("http://127.0.0.1:4318/v1/traces")
        }),
    ]
}

// MARK: - Integration & Adversarial Security Tests

func integrationTests() -> [(String, @Sendable () async throws -> Void)] {
    [
        ("Custom reviewer is discoverable over IPC, selected by ID, and its instructions reach the CLI adapter", {
            let root = try makeTempDir("acrev-custom-review")
            defer { try? FileManager.default.removeItem(at: root) }
            let paths = AppPaths(mode: .demo, overrideHome: root.appendingPathComponent("home"))
            let server = try EngineServer(paths: paths)
            try await server.start()
            let folder = paths.skillsURL.appendingPathComponent("custom-policy", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try """
            ---
            name: Custom Policy
            globs: *.swift
            ---
            CHECK_CUSTOM_POLICY_SENTINEL
            """.write(to: folder.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
            let client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: try paths.readOrCreateDevToken())
            let catalog: SkillCatalogSnapshot = try await client.call(method: RPCProtocol.Method.skillsCatalog, params: EmptyParams())
            guard let skill = catalog.skills.first(where: { $0.id == "custom-policy" }) else {
                throw TestFailure(description: "custom skill not returned by IPC")
            }
            let role = SpecialistRole(rawValue: skill.id)
            let request = BatchSubmissionRequest(urls: ["https://github.com/acme/sample/pull/99"], roles: [role])
            let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: request)
            try expect(jobs.first?.agentRuns.first?.role == role)

            // A deterministic test executable fails unless the actual custom Markdown is present in the adapter prompt.
            let adapter = root.appendingPathComponent("mock-codex")
            try #"""
            #!/bin/sh
            if [ "$1" = "--version" ]; then
              printf '%s\n' 'codex-cli 0.179.0'
              exit 0
            fi
            if [ "$1" = "exec" ] && [ "$2" = "--help" ]; then
              printf '%s\n' '--ignore-user-config --ephemeral --no-subagents'
              exit 0
            fi
            schema="" reply="" sandbox="" approval="" json=0
            while [ "$#" -gt 1 ]; do
              case "$1" in
                -a) approval="$2"; shift 2 ;;
                --sandbox) sandbox="$2"; shift 2 ;;
                --output-schema) schema="$2"; shift 2 ;;
                --output-last-message) reply="$2"; shift 2 ;;
                --json) json=1; shift ;;
                *) shift ;;
              esac
            done
            [ "$approval" = "never" ] && [ "$sandbox" = "read-only" ] && [ "$json" = "1" ] && [ -f "$schema" ] && [ -n "$reply" ] || exit 8
            case "$1" in
              *CHECK_CUSTOM_POLICY_SENTINEL*)
                printf '%s' '{"checks":[],"findings":[]}' > "$reply"
                printf '%s\n' '{"type":"turn.completed","usage":{"input_tokens":123,"output_tokens":45}}'
                ;;
              *) exit 9 ;;
            esac
            """#.write(to: adapter, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: adapter.path)
            let runner = LiveAgentRunner()
            let outcome = try await runner.runSpecialist(
                jobID: "custom-job", role: role, agentKind: .externalCodex, pr: jobs[0].pr,
                rawDiff: "diff --git a/App.swift b/App.swift", diffFiles: [],
                worktreePath: root.path, skillMarkdown: skill.bodyMarkdown,
                integrations: [], secrets: DevFileSecretStore(fileURL: paths.devSecretsURL),
                manualToolOverrides: ["codex": adapter.path]
            )
            try expect(outcome.findings.isEmpty && outcome.runtimeLabel.contains("codex-cli 0.179.0"))
            try expect(outcome.inputTokens == 123 && outcome.outputTokens == 45)
            do {
                _ = try await runner.runSpecialist(
                    jobID: "missing-codex", role: role, agentKind: .externalCodex, pr: jobs[0].pr,
                    rawDiff: "diff --git a/App.swift b/App.swift", diffFiles: [],
                    worktreePath: root.path, skillMarkdown: skill.bodyMarkdown,
                    integrations: [], secrets: DevFileSecretStore(fileURL: paths.devSecretsURL),
                    manualToolOverrides: ["codex": root.appendingPathComponent("missing-codex").path]
                )
                throw TestFailure(description: "An unavailable explicit reviewer silently fell back")
            } catch is ProviderError {}
            await server.stop()
        }),
        ("10-PR parallel batch creates independent worktrees, persists repo intelligence, blocks bad IPC & symlinks", {
            let dir = try makeTempDir("ro-int-batch")
            defer { try? FileManager.default.removeItem(at: dir) }

            let localRepo = dir.appendingPathComponent("sample-repo", isDirectory: true)
            try createSampleLocalRepo(at: localRepo)

            let engineHome = dir.appendingPathComponent("home", isDirectory: true)
            let paths = AppPaths(mode: .dev, overrideHome: engineHome)
            let server = try EngineServer(paths: paths, allowLocalFileProtocol: true)
            try await server.start()

            let token = try paths.readOrCreateDevToken()
            let client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: token)

            let urls = (1...10).map { "https://github.com/acme/sample-repo/pull/\($0)" }
            let req = BatchSubmissionRequest(urls: urls, localRepoPath: localRepo.path)
            let created: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: req)
            try expect(created.count == 10, "expected 10 created jobs")

            var finished = false
            for _ in 0..<120 {
                let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsList, params: EmptyParams())
                if jobs.count == 10 && jobs.allSatisfy({ !$0.status.isActive }) {
                    let uniqueWorktrees = Set(jobs.compactMap(\.worktreePath))
                    try expect(uniqueWorktrees.count == 10, "expected 10 unique worktrees, got \(uniqueWorktrees.count)")
                    for wt in uniqueWorktrees {
                        try expect(FileManager.default.fileExists(atPath: wt), "missing worktree \(wt)")
                    }
                    finished = true
                    break
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            try expect(finished, "10-PR batch timed out")

            let repoID = created[0].repoID
            let intel: RepositoryIntelligence = try await client.call(method: RPCProtocol.Method.reposIntelligence, params: IDParam(id: repoID))
            try expect(intel.hasCodeowners, "CODEOWNERS not persisted")
            try expect(intel.agentInstructionFiles.contains("AGENTS.md"), "AGENTS.md not persisted")
            try expect(intel.languageBreakdown["swift"] == 1, "swift count mismatch")

            let badClient = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: "invalid-token")
            var rejected = false
            do {
                let _: ServiceStatus = try await badClient.call(method: RPCProtocol.Method.serviceStatus, params: EmptyParams())
            } catch let err as IPCError {
                if case .remote(let code, _) = err {
                    try expect(code == -32003, "unexpected IPC error code \(code)")
                    rejected = true
                }
            }
            try expect(rejected, "invalid dev token was NOT rejected")

            let wtDir = URL(fileURLWithPath: created[0].worktreePath ?? localRepo.path)
            let escapeLink = wtDir.appendingPathComponent("escape.txt")
            try? FileManager.default.createSymbolicLink(atPath: escapeLink.path, withDestinationPath: "/etc/hosts")
            try expectThrows("symlink escape must be blocked") {
                _ = try GitWorktreeManager.safeReadFile(relativePath: "escape.txt", insideRoot: wtDir)
            }

            await server.stop(persistStoppedState: true)
        }),
        ("Crash recovery, independent retry, canary secret sweep, removal, idempotency, and fork block", {
            let dir = try makeTempDir("ro-int-sec")
            defer { try? FileManager.default.removeItem(at: dir) }

            let engineHome = dir.appendingPathComponent("home", isDirectory: true)
            let paths = AppPaths(mode: .demo, overrideHome: engineHome)
            let server1 = try EngineServer(paths: paths)
            try await server1.start()

            let crashedJob = ReviewJob(
                id: "job-crashed-1",
                repoID: "repo-payments",
                pr: PRReference(url: "https://github.com/acme/payments/pull/999", provider: .github, host: "github.com", repoName: "acme/payments", prNumber: 999, title: "Interrupted job"),
                status: .running,
                agentRuns: [
                    AgentRun(id: "ar-crash-sec", jobID: "job-crashed-1", role: .security, status: .running),
                    AgentRun(id: "ar-crash-perf", jobID: "job-crashed-1", role: .performance, status: .failed, errorMessage: "Timeout"),
                ]
            )
            try await server1.store.upsertJob(crashedJob)
            await server1.stop(persistStoppedState: false)

            let server2 = try EngineServer(paths: paths)
            try await server2.start()
            let token = try paths.readOrCreateDevToken()
            let client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: token)

            let recoveredJob: ReviewJob = try await client.call(method: RPCProtocol.Method.jobsGet, params: IDParam(id: "job-crashed-1"))
            try expect(recoveredJob.status != .running, "interrupted job stayed running after restart")

            let retried: ReviewJob = try await client.call(
                method: RPCProtocol.Method.jobsRetryAgent,
                params: RetryAgentParam(jobID: "demo-job-412", agentRunID: "ar-412-perf")
            )
            let perfRun = retried.agentRuns.first(where: { $0.id == "ar-412-perf" })
            try expect(perfRun?.status == .succeeded && perfRun?.attempt == 2, "independent retry failed")

            let cfg = IntegrationConfig(
                id: "int-canary",
                provider: .github,
                instanceName: "Canary GH",
                baseURL: "https://api.github.com",
                dataTransferConsentAccepted: true
            )
            let readCanary = UUID().uuidString
            let publishCanary = UUID().uuidString
            let saved: IntegrationConfig = try await client.call(
                method: RPCProtocol.Method.integrationsUpsert,
                params: UpsertIntegrationParam(integration: cfg, readSecret: readCanary, publishSecret: publishCanary)
            )
            try expect(saved.readCredentialRef != nil && saved.publishCredentialRef != nil)

            let dbString = String(decoding: try Data(contentsOf: paths.databaseURL), as: UTF8.self)
            try expect(!dbString.contains(readCanary), "read canary leaked into SQLite")
            try expect(!dbString.contains(publishCanary), "publish canary leaked into SQLite")

            let removed: BoolResult = try await client.call(method: RPCProtocol.Method.integrationsRemove, params: IDParam(id: "int-canary"))
            try expect(removed.ok)
            let readAfter = try server2.secrets.getSecret(for: "integration.int-canary.read")
            let pubAfter = try server2.secrets.getSecret(for: "integration.int-canary.publish")
            try expect(readAfter == nil)
            try expect(pubAfter == nil)

            let pub1: PublishResult = try await client.call(
                method: RPCProtocol.Method.reviewsPublish,
                params: PublishRequest(jobID: "demo-job-412", findingIDs: ["f-412-1"], humanApproved: true, dryRun: false)
            )
            try expect(pub1.publishedCount == 1)
            let pub2: PublishResult = try await client.call(
                method: RPCProtocol.Method.reviewsPublish,
                params: PublishRequest(jobID: "demo-job-412", findingIDs: ["f-412-1"], humanApproved: true, dryRun: false)
            )
            try expect(pub2.skippedDuplicates == 1, "expected idempotency dedup on second publish")

            let forkJob = ReviewJob(
                id: "job-fork",
                repoID: "repo-payments",
                pr: PRReference(url: "https://github.com/acme/payments/pull/777", provider: .github, host: "github.com", repoName: "acme/payments", prNumber: 777, title: "External Fork", isFork: true),
                status: .awaitingApproval
            )
            try await server2.store.upsertJob(forkJob)
            var settings = try await server2.store.loadSettings()
            settings.limits.unattendedPublishEnabled = true
            try await server2.store.saveSettings(settings)
            var repo = try await server2.store.getRepository(id: "repo-payments")!
            repo.unattendedPublishAllowed = true
            try await server2.store.upsertRepository(repo)

            let forkPub: PublishResult = try await client.call(
                method: RPCProtocol.Method.reviewsPublish,
                params: PublishRequest(jobID: "job-fork", findingIDs: [], humanApproved: false, dryRun: true)
            )
            try expect(forkPub.publishedCount == 0)
            try expect(forkPub.blockedReasons.contains(where: { $0.contains("fork") }), "expected fork block reason")

            await server2.stop(persistStoppedState: true)
        }),
    ]
}

// Opt in separately. Exercise real worktrees and inference with only the bundled example.
private func reviewFixture(refund: Bool) async throws {
    let name = refund ? "refund" : "expiry"
    let filename = refund ? "worker.py" : "reset.py"
    let title = refund ? "Retry timed-out partial refunds once" : "Expire password reset links at 15 minutes"
    let root = try makeTempDir("acrev-" + name)
    defer { try? FileManager.default.removeItem(at: root) }
    let repo = root.appendingPathComponent("sample")
    try createSampleLocalRepo(at: repo)
    let fixture = URL(fileURLWithPath: refund ? "Tests/Fixtures/refund-retry/worker.py" : "Tests/Fixtures/reset-expiry/reset.py")
    let target = repo.appendingPathComponent(filename)
    func git(_ args: [String]) throws -> String {
        let result = try ProcessRunner.run(executable: "/usr/bin/git", arguments: GitWorktreeManager.hardenedGitConfigArgs() + args,
            currentDirectory: repo.path, environment: GitWorktreeManager.hardenedEnvironment())
        try expect(result.exitCode == 0, "Git fixture preparation failed: \(result.stderr)")
        return result.stdout
    }
    if refund {
        let before = fixture.deletingLastPathComponent().appendingPathComponent("before.py")
        try Data(contentsOf: before).write(to: target)
    } else {
        try "def link_is_valid(age_seconds):\n    return age_seconds < 30 * 60\n".write(to: target, atomically: true, encoding: .utf8)
    }
    _ = try git(["add", filename])
    _ = try git(["commit", "-m", "Baseline"])
    try Data(contentsOf: fixture).write(to: target)
    _ = try git(["commit", "-am", title])
    let diff = try git(["diff", "--no-ext-diff", "HEAD~1", "HEAD"])
    let files = DiffEngine.parseUnifiedDiff(diff)
    let manager = GitWorktreeManager(reposDir: root.appendingPathComponent("mirrors"), worktreesDir: root.appendingPathComponent("trees"), allowLocalFileProtocol: true)
    _ = try await manager.ensureBareMirror(repoID: name, remoteURL: repo.path)
    let catalog = try SkillPackLoader.catalog(from: URL(fileURLWithPath: "skills"))
    let pr = PRReference(url: "fixture:" + name, provider: .github, host: "example.invalid", repoName: "example/" + name, prNumber: 1, title: title)
    try await withThrowingTaskGroup(of: (String, Bool).self) { group in
        for role in [SpecialistRole.correctness, .security, .testing, .reliability] {
            let tree = try await manager.createDetachedWorktree(repoID: name, jobID: role.rawValue, commitish: "HEAD")
            guard let skill = catalog.skills.first(where: { $0.id == role.rawValue })?.bodyMarkdown else {
                throw TestFailure(description: "Missing reviewer")
            }
            group.addTask {
                let outcome = try await LiveAgentRunner().runSpecialist(jobID: name, role: role, agentKind: .builtInNoShell,
                    pr: pr, rawDiff: diff, diffFiles: files, worktreePath: tree.path, skillMarkdown: skill,
                    integrations: [], secrets: DevFileSecretStore(fileURL: root.appendingPathComponent("unused")), manualToolOverrides: [:])
                let data = try JSONEncoder().encode(outcome.findings)
                let matched = outcome.findings.contains { $0.evidence.verifiedInDiff && $0.filePath == filename && $0.lineNumber == (refund ? 14 : 3) }
                return ("\(role.rawValue) \(outcome.runtimeLabel) \(outcome.durationMs)ms \(String(decoding: data, as: UTF8.self))", matched)
            }
        }
        var located = false
        for try await (output, matched) in group {
            print(output)
            located = located || matched
        }
        try expect(located, "No reviewer cited the target line. Inspect the output before counting a hit.")
    }
}

@main
struct ACRevTestRunnerMain {
    static func main() async {
        let mode = CommandLine.arguments.dropFirst().first ?? "all"
        var tests: [(String, @Sendable () async throws -> Void)] = []
        if mode == "expiry" { tests.append(("Controlled expiry review via local Ollama", { try await reviewFixture(refund: false) })) }
        if mode == "refund" { tests.append(("Controlled refund review via local Ollama", { try await reviewFixture(refund: true) })) }
        if mode == "unit" || mode == "all" { tests.append(contentsOf: unitTests()) }
        if mode == "integration" || mode == "all" { tests.append(contentsOf: integrationTests()) }

        var passed = 0
        var failed = 0
        print("==> Running \(tests.count) test(s) [mode=\(mode)]")
        for (name, body) in tests {
            let start = DispatchTime.now().uptimeNanoseconds
            do {
                try await body()
                let ms = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
                print("  [PASS] \(name) (\(ms) ms)")
                passed += 1
            } catch {
                print("  [FAIL] \(name) — \(error)")
                failed += 1
            }
        }
        print("==> Summary: \(passed) passed, \(failed) failed")
        if failed > 0 { exit(1) }
    }
}
