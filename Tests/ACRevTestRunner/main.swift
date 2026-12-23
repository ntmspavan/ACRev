import Darwin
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

/// Minimal zero-dependency loopback HTTP server for deterministic provider/gateway contract tests.
private final class MockLoopbackHTTPServer: @unchecked Sendable {
    struct Request: Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: String
    }

    struct Response: Sendable {
        let status: Int
        let headers: [String: String]
        let body: String
        init(status: Int = 200, headers: [String: String] = ["Content-Type": "application/json"], body: String) {
            self.status = status
            self.headers = headers
            self.body = body
        }
    }

    private let listenFD: Int32
    let port: UInt16
    private let queue = DispatchQueue(label: "acrev.test.mockhttp", attributes: .concurrent)
    private let handler: @Sendable (Request) -> Response
    private var running = true

    init(handler: @escaping @Sendable (Request) -> Response) throws {
        self.handler = handler
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw TestFailure(description: "mock http socket failed") }
        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bindRes == 0, Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            throw TestFailure(description: "mock http bind/listen failed")
        }
        var bound = sockaddr_in()
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &bound) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.getsockname(fd, $0, &len) }
        }
        self.listenFD = fd
        self.port = UInt16(bigEndian: bound.sin_port)
        self.startAcceptLoop()
    }

    var baseURL: String { "http://127.0.0.1:\(port)" }

    func stop() {
        running = false
        Darwin.shutdown(listenFD, SHUT_RDWR)
        Darwin.close(listenFD)
    }

    private func startAcceptLoop() {
        queue.async { [weak self] in
            while let self, self.running {
                var clientAddr = sockaddr_in()
                var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
                let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.accept(self.listenFD, $0, &clientLen) }
                }
                if clientFD < 0 { break }
                self.queue.async { self.handleClient(clientFD) }
            }
        }
    }

    private func handleClient(_ fd: Int32) {
        defer { Darwin.close(fd) }
        var raw = Data()
        var buf = [UInt8](repeating: 0, count: 8192)
        var headerEnd: Range<Data.Index>?
        var expectedBody = 0
        while true {
            let n = Darwin.read(fd, &buf, buf.count)
            if n <= 0 { break }
            raw.append(contentsOf: buf[0..<n])
            if headerEnd == nil, let range = raw.range(of: Data("\r\n\r\n".utf8)) {
                headerEnd = range
                let headText = String(decoding: raw[..<range.lowerBound], as: UTF8.self)
                for line in headText.split(separator: "\r\n") {
                    if line.lowercased().hasPrefix("content-length:"),
                       let val = Int(line.split(separator: ":", maxSplits: 1).last?.trimmingCharacters(in: .whitespaces) ?? "") {
                        expectedBody = val
                    }
                }
            }
            if let headerEnd, raw.count - headerEnd.upperBound >= expectedBody { break }
        }
        guard let headerEnd else { return }
        let headText = String(decoding: raw[..<headerEnd.lowerBound], as: UTF8.self)
        let lines = headText.components(separatedBy: "\r\n")
        let reqLine = (lines.first ?? "").split(separator: " ")
        let method = reqLine.first.map(String.init) ?? "GET"
        let path = reqLine.count > 1 ? String(reqLine[1]) : "/"
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let idx = line.firstIndex(of: ":") {
                let k = line[..<idx].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }
        let bodyData = raw[headerEnd.upperBound...]
        let body = String(decoding: bodyData.prefix(expectedBody), as: UTF8.self)
        let resp = handler(Request(method: method, path: path, headers: headers, body: body))
        var out = "HTTP/1.1 \(resp.status) OK\r\n"
        let respBytes = Data(resp.body.utf8)
        for (k, v) in resp.headers { out += "\(k): \(v)\r\n" }
        out += "Content-Length: \(respBytes.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(out.utf8)
        payload.append(respBytes)
        payload.withUnsafeBytes { ptr in
            if let base = ptr.baseAddress {
                _ = Darwin.write(fd, base, payload.count)
            }
        }
    }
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
        ("Validation requires explicit behavior checks and exact added-line evidence", {
            let raw = "diff --git a/src/a.py b/src/a.py\n--- a/src/a.py\n+++ b/src/a.py\n@@ -1,1 +1,2 @@\n unchanged\n+changed\n"
            let files = DiffEngine.parseUnifiedDiff(raw)
            try expect(ReviewContext.addedLines(files: files) == "src/a.py:2 changed\n")
            let runner = LiveAgentRunner()
            let check = #"{"input":"empty input","expected":"safe result","actual":"unsafe result","verdict":"mismatch","findingIndex":0}"#
            func finding(_ path: String, _ line: Int) -> String {
                """
                {"title":"Unsafe result","filePath":"\(path)","lineNumber":\(line),"severity":"high","confidence":0.9,"summary":"The input is unsafe.","recommendation":"Handle the empty value.","rationale":"The added expression is evaluated for empty input."}
                """
            }
            let valid = try await runner.parseReviewJSON(
                from: "{\"checks\":[\(check)],\"findings\":[\(finding("src/a.py", 2))]}",
                jobID: "case", role: .correctness, diffFiles: files)
            try expect(valid.findings[0].evidence.verifiedInDiff)
            try expect(valid.findings[0].evidence.snippet.contains("+ changed"))
            try expect(valid.validationIssue == nil)
            let unmatched = try await runner.parseReviewJSON(
                from: "{\"checks\":[\(check)],\"findings\":[\(finding("src/a.py", 1)),\(finding("a.py", 2))]}",
                jobID: "case", role: .correctness, diffFiles: files)
            try expect(unmatched.findings.allSatisfy { !$0.evidence.verifiedInDiff })
            try expect(unmatched.validationIssue != nil)
            let missingFinding = try await runner.parseReviewJSON(
                from: "{\"checks\":[\(check)],\"findings\":[]}",
                jobID: "case", role: .testing, diffFiles: files)
            try expect(missingFinding.validationIssue != nil)
            let inconclusive = try await runner.parseReviewJSON(
                from: "{\"checks\":[\(check.replacingOccurrences(of: "mismatch", with: "inconclusive"))],\"findings\":[]}",
                jobID: "case", role: .testing, diffFiles: files)
            try expect(inconclusive.validationIssue != nil)
            let mixedInconclusive = try await runner.parseReviewJSON(
                from: #"{"checks":[{"input":"changed path","expected":"safe result","actual":"safe result","verdict":"matched"},{"input":"out-of-excerpt helper","expected":"compatible","actual":"helper outside excerpt","verdict":"inconclusive"}],"findings":[]}"#,
                jobID: "case", role: .testing, diffFiles: files)
            try expect(mixedInconclusive.validationIssue == nil, "Mixed matched + inconclusive checks should not fail the specialist")
            let clean = try await runner.parseReviewJSON(
                from: #"{"checks":[{"input":"empty input","expected":"safe result","actual":"safe result","verdict":"matched"}],"findings":[]}"#,
                jobID: "case", role: .testing, diffFiles: files)
            try expect(clean.validationIssue == nil)
            for invalid in [
                "malformed", #"{"findings":[]}"#, #"{"checks":[],"findings":[]}"#,
                #"{"checks":[{"input":"case","expected":"expected","actual":"actual"}],"findings":[]}"#,
                #"{"checks":[{"input":"case","expected":"expected","actual":"actual","verdict":"passed"}],"findings":[]}"#,
                "{\"checks\":[\(check)],\"findings\":[{\"title\":\"missing location\"}]}"
            ] {
                do {
                    _ = try await runner.parseReviewJSON(from: invalid, jobID: "case", role: .testing, diffFiles: files)
                    throw TestFailure(description: "Invalid agent output was accepted")
                } catch is ProviderError {}
            }

            let pr = PRReference(url: "https://github.com/acme/repo/pull/1", provider: .github, host: "github.com", repoName: "acme/repo", prNumber: 1, title: "Validation fixture")
            var job = ReviewJob(id: "case", repoID: "repo", pr: pr, status: .completed,
                                agentRuns: [AgentRun(id: "agent", jobID: "case", role: .testing, status: .succeeded)])
            try expect(job.reviewExitCode == 1, "Legacy result with no checks must not pass")
            job.agentRuns[0].reviewChecks = clean.checks
            try expect(job.reviewExitCode == 0)
            job.findingsCount = 1
            job.status = .awaitingApproval
            try expect(job.reviewExitCode == 2)
            job.status = .partialFailure
            try expect(job.reviewExitCode == 1)
            job.status = .failed
            try expect(job.reviewExitCode == 1)
            job.status = .running
            try expect(job.reviewExitCode == 3)
            job.status = .completed
            job.gateStatus = "SIMULATED"
            try expect(job.reviewExitCode == 1)
        }),
        ("Real process exit and invalid output cannot pass a review", {
            let root = try makeTempDir("acrev-failed-agent")
            defer { try? FileManager.default.removeItem(at: root) }
            let executable = root.appendingPathComponent("reviewer")
            let pr = PRReference(url: "https://github.com/acme/repo/pull/1", provider: .github, host: "github.com", repoName: "acme/repo", prNumber: 1, title: "Validation fixture")
            for (command, expected) in [
                ("exit 23", "exited with code 23"),
                ("printf '%s' '{\"is_error\":false,\"subtype\":\"success\",\"structured_output\":{\"findings\":[]}}'", "invalid validation JSON")
            ] {
                let script = "#!/bin/sh\nif [ \"$1\" = --version ]; then echo 'test 1.0'; exit 0; fi\n" + command + "\n"
                try script.write(to: executable, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
                do {
                    _ = try await LiveAgentRunner().runSpecialist(
                        jobID: "failure", role: .testing, agentKind: .externalClaude, pr: pr,
                        rawDiff: "fixture", diffFiles: [], worktreePath: root.path, skillMarkdown: nil,
                        integrations: [], secrets: DevFileSecretStore(fileURL: root.appendingPathComponent("unused")),
                        manualToolOverrides: ["claude": executable.path])
                    throw TestFailure(description: "Failed process was accepted")
                } catch let error as ProviderError {
                    try expect(error.localizedDescription.contains(expected), error.localizedDescription)
                }
            }
        }),
        ("CLI envelopes reject errors and route configured models by specialist", {
            let claude = #"{"is_error":false,"subtype":"success","structured_output":{"checks":[],"findings":[]}}"#
            let claudeReply = try LiveAgentRunner.adapterReply(kind: .externalClaude, output: claude)
            try expect(claudeReply.contains("findings"))
            let gemini = #"{"response":"review-answer","stats":{}}"#
            let geminiReply = try LiveAgentRunner.adapterReply(kind: .externalGemini, output: gemini)
            try expect(geminiReply == "review-answer")
            let agy = #"{"status":"SUCCESS","response":"review-answer"}"#
            let agyReply = try LiveAgentRunner.adapterReply(kind: .externalAntigravity, output: agy)
            try expect(agyReply == "review-answer")
            let structuredAGY = #"{"status":"SUCCESS","response":"plan text","structured_output":{"checks":[{"verdict":"matched"}],"findings":[]},"usage":{"input_tokens":1200,"output_tokens":250}}"#
            let structuredReply = try LiveAgentRunner.adapterReply(kind: .externalAntigravity, output: structuredAGY)
            try expect(structuredReply.contains("checks") && !structuredReply.contains("plan text"))
            let agyUsage = LiveAgentRunner.antigravityUsage(from: structuredAGY)
            try expect(agyUsage?.input == 1200 && agyUsage?.output == 250)
            try expectThrows { _ = try LiveAgentRunner.adapterReply(kind: .externalAntigravity, output: #"{"status":"SUCCESS","response":"","denied_actions":[{"action":"command","display_name":"Bash"}]}"#) }
            let openCode = #"{"type":"text","part":{"text":"review-answer"}}"#
            let openReply = try LiveAgentRunner.adapterReply(kind: .externalOpenCode, output: openCode)
            try expect(openReply == "review-answer")
            try expectThrows { _ = try LiveAgentRunner.adapterReply(kind: .externalClaude, output: #"{"is_error":true,"subtype":"error","result":"{}"}"#) }
            try expectThrows { _ = try LiveAgentRunner.adapterReply(kind: .externalGemini, output: #"{"response":"{}","error":{"message":"auth"}} "#) }
            try expectThrows { _ = try LiveAgentRunner.adapterReply(kind: .externalOpenCode, output: #"{"type":"error"}"#) }
            let gateway = IntegrationConfig(id: "fixture", provider: .litellm, instanceName: "Fixture", baseURL: "https://example.invalid", modelName: "fast", deepModelName: "deep")
            try expect(LiveAgentRunner.routedModel(for: .kubernetes, integration: gateway) == "deep")
            try expect(LiveAgentRunner.routedModel(for: .documentation, integration: gateway) == "fast")
            try expect(LiveAgentRunner.routedModel(for: .kubernetes, integration: gateway, autoRoute: false) == "fast")
        }),
        ("AutoDetectorConfig toggles, model-tier routing, and reasoning tag stripping", {
            let k8sPlan = RiskAdaptiveSelector.plan(
                forPaths: ["deploy/k8s/deployment.yaml", "internal/auth/okta_sso.go"],
                purpose: .enterprise,
                rawDiff: "apiVersion: apps/v1\nkind: Deployment"
            )
            try expect(k8sPlan.roles.contains(.kubernetes) && k8sPlan.roles.contains(.blastRadius) && k8sPlan.roles.contains(.intent) && k8sPlan.roles.contains(.contractVerifier))
            try expect(k8sPlan.deepRoles.contains(.kubernetes) && k8sPlan.deepRoles.contains(.security))

            var disabledK8s = AutoDetectorConfig()
            disabledK8s.detectKubernetes = false
            disabledK8s.autoRouteModelsByChange = false
            let muted = RiskAdaptiveSelector.plan(
                forPaths: ["deploy/k8s/deployment.yaml"],
                purpose: .developer,
                rawDiff: "apiVersion: apps/v1\nkind: Deployment",
                detectors: disabledK8s
            )
            try expect(!muted.roles.contains(.kubernetes))
            try expect(muted.deepRoles.isEmpty)

            let files = DiffEngine.parseUnifiedDiff("diff --git a/a.py b/a.py\n--- a/a.py\n+++ a/a.py\n@@ -1,1 +1,2 @@\n def f():\n+    return 2\n")
            let thinkingOutput = "<think>reasoning trace with {braces}</think>\n{\"checks\":[{\"input\":\"f()\",\"expected\":\"2\",\"actual\":\"2\",\"verdict\":\"matched\",\"findingIndex\":null}],\"findings\":[]}"
            let parsed = try await LiveAgentRunner().parseReviewJSON(from: thinkingOutput, jobID: "think-test", role: .correctness, diffFiles: files)
            try expect(parsed.validationIssue == nil && parsed.checks.count == 1)
        }),
        ("All 6 CLI adapters pass end-to-end testRuntime, flag contracts, usage parsing, and auth/quota errors", {
            let root = try makeTempDir("acrev-cli-contracts")
            defer { try? FileManager.default.removeItem(at: root) }
            let secrets = DevFileSecretStore(fileURL: root.appendingPathComponent("unused"))
            let validReview = #"{"checks":[{"input":"answer()","expected":"2","actual":"2","verdict":"matched","findingIndex":null}],"findings":[]}"#
            func makeScript(_ name: String, _ body: String) throws -> String {
                let url = root.appendingPathComponent(name)
                try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
                try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
                return url.path
            }

            // 1. Antigravity CLI (single-turn JSON, no --json-schema retry loop, usage parsing)
            let agyBin = try makeScript("mock-agy", """
            if [ "$1" = --version ]; then echo '1.6.1'; exit 0; fi
            for a in "$@"; do
              if [ "$a" = "--json-schema" ]; then echo 'unexpected --json-schema' >&2; exit 9; fi
            done
            case "$*" in *--disable-slash-commands*--output-format*json*) ;; *) echo 'missing flags' >&2; exit 8;; esac
            printf '{"status":"SUCCESS","response":%s,"usage":{"input_tokens":410,"output_tokens":95}}' '\(String(decoding: try JSONEncoder().encode(validReview), as: UTF8.self))'
            """)
            let agyCheck = await LiveAgentRunner().testRuntime(kind: .externalAntigravity, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["agy": agyBin])
            try expect(agyCheck.ok, "Antigravity testRuntime failed: \(agyCheck.message)")

            // 2. Claude Code CLI (logged-in success + logged-out detection with exit 0 & loggedIn:false)
            let claudeBin = try makeScript("mock-claude", """
            if [ "$1" = --version ]; then echo '2.1.354 (Claude Code)'; exit 0; fi
            if [ "$1" = auth ] && [ "$2" = status ]; then printf '{"loggedIn":true}'; exit 0; fi
            case "$*" in *--permission-mode*plan*--no-session-persistence*) ;; *) exit 8;; esac
            printf '{"is_error":false,"subtype":"success","structured_output":%s,"usage":{"input_tokens":500,"output_tokens":80}}' '\(validReview)'
            """)
            let claudeCheck = await LiveAgentRunner().testRuntime(kind: .externalClaude, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["claude": claudeBin])
            try expect(claudeCheck.ok, "Claude testRuntime failed: \(claudeCheck.message)")

            let claudeLoggedOut = try makeScript("mock-claude-out", """
            if [ "$1" = --version ]; then echo '2.1.354'; exit 0; fi
            if [ "$1" = auth ] && [ "$2" = status ]; then printf '{"loggedIn": false}'; exit 0; fi
            exit 1
            """)
            let claudeOutCheck = await LiveAgentRunner().testRuntime(kind: .externalClaude, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["claude": claudeLoggedOut])
            try expect(!claudeOutCheck.ok && claudeOutCheck.message.contains("claude auth login"), "Expected login guidance: \(claudeOutCheck.message)")

            // 3. Codex CLI (read-only sandbox + output-last-message + JSONL usage + quota message)
            let codexBin = try makeScript("mock-codex", """
            if [ "$1" = --version ]; then echo 'codex-cli 0.179.0'; exit 0; fi
            if [ "$1" = exec ] && [ "$2" = --help ]; then echo '--ignore-user-config --ephemeral --no-subagents'; exit 0; fi
            OUT=""
            while [ "$#" -gt 0 ]; do
              if [ "$1" = "--output-last-message" ]; then shift; OUT="$1"; fi
              shift
            done
            printf '%s' '\(validReview)' > "$OUT"
            printf '{"type":"turn.completed","usage":{"input_tokens":620,"output_tokens":110}}\\n'
            """)
            let codexCheck = await LiveAgentRunner().testRuntime(kind: .externalCodex, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["codex": codexBin])
            try expect(codexCheck.ok, "Codex testRuntime failed: \(codexCheck.message)")

            let codexQuota = try makeScript("mock-codex-quota", """
            if [ "$1" = --version ]; then echo 'codex-cli 0.179.0'; exit 0; fi
            if [ "$1" = exec ] && [ "$2" = --help ]; then echo '--ephemeral'; exit 0; fi
            echo 'Error: usage limit reached (429)' >&2; exit 1
            """)
            let quotaCheck = await LiveAgentRunner().testRuntime(kind: .externalCodex, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["codex": codexQuota])
            try expect(!quotaCheck.ok && quotaCheck.message.contains("quota or rate limit"), "Expected quota message: \(quotaCheck.message)")

            // 4. Gemini CLI (leading untrusted-folder warning line before JSON + error code 41 inside JSON)
            let geminiBin = try makeScript("mock-gemini", """
            if [ "$1" = --version ]; then echo '0.74.1'; exit 0; fi
            echo 'Approval mode overridden to "default" because the current folder is not trusted.'
            printf '{"response":%s}' '\(String(decoding: try JSONEncoder().encode(validReview), as: UTF8.self))'
            """)
            let geminiCheck = await LiveAgentRunner().testRuntime(kind: .externalGemini, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["gemini": geminiBin])
            try expect(geminiCheck.ok, "Gemini testRuntime failed: \(geminiCheck.message)")

            let geminiAuthErr = try makeScript("mock-gemini-41", """
            if [ "$1" = --version ]; then echo '0.74.1'; exit 0; fi
            echo 'Approval mode overridden to "default" because the current folder is not trusted.'
            printf '{"error":{"type":"Error","message":"Set GEMINI_API_KEY","code":41}}'
            """)
            let gemini41Check = await LiveAgentRunner().testRuntime(kind: .externalGemini, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["gemini": geminiAuthErr])
            try expect(!gemini41Check.ok && gemini41Check.message.contains("authentication failed"), "Expected Gemini auth message: \(gemini41Check.message)")

            // 5. OpenCode CLI (OPENCODE_DISABLE_PROJECT_CONFIG=1 + --archived + JSONL events + step_finish tokens)
            let opencodeBin = try makeScript("mock-opencode", """
            if [ "$1" = --version ]; then echo 'opencode v2.6.6'; exit 0; fi
            if [ "$OPENCODE_DISABLE_PROJECT_CONFIG" != "1" ]; then exit 7; fi
            case "$*" in *--agent*plan*--format*json*--archived*) ;; *) exit 8;; esac
            printf '{"type":"text","part":{"text":%s}}\\n' '\(String(decoding: try JSONEncoder().encode(validReview), as: UTF8.self))'
            printf '{"type":"step_finish","part":{"tokens":{"input":910,"output":42}}}\\n'
            """)
            let opencodeCheck = await LiveAgentRunner().testRuntime(kind: .externalOpenCode, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["opencode": opencodeBin])
            try expect(opencodeCheck.ok, "OpenCode testRuntime failed: \(opencodeCheck.message)")

            // 6. Custom CLI Adapter
            let customBin = try makeScript("mock-custom", """
            if [ "$1" = --version ]; then echo 'custom 1.0'; exit 0; fi
            printf '%s' '\(validReview)'
            """)
            let customCheck = await LiveAgentRunner().testRuntime(kind: .externalCustom, gatewayID: nil, integrations: [], secrets: secrets, manualOverrides: ["custom": customBin])
            try expect(customCheck.ok, "Custom CLI testRuntime failed: \(customCheck.message)")
        }),
        ("Provider connectivity and HTTP model gateways pass loopback wire contract tests", {
            let validReview = #"{"checks":[{"input":"answer()","expected":"2","actual":"2","verdict":"matched","findingIndex":null}],"findings":[]}"#
            let validReviewEscaped = String(decoding: try JSONEncoder().encode(validReview), as: UTF8.self)
            let server = try MockLoopbackHTTPServer { req in
                switch req.path {
                case "/gh/user":
                    if req.headers["authorization"] == "Bearer sso-needed" {
                        return .init(status: 403, headers: ["Content-Type": "application/json", "X-GitHub-SSO": "required"], body: #"{"message":"SSO"}"#)
                    }
                    return .init(body: #"{"login":"octocat"}"#)
                case "/gl/user": return .init(body: #"{"username":"gitlab-user"}"#)
                case "/jira/rest/api/3/myself": return .init(body: #"{"accountId":"acc-1"}"#)
                case "/linear": return .init(body: #"{"data":{"viewer":{"id":"u-1"}}}"#)
                case "/ollama/api/tags": return .init(body: #"{"models":[{"name":"qwen2.5-coder:14b"}]}"#)
                case "/ollama/api/chat":
                    return .init(body: "{\"done\":true,\"done_reason\":\"stop\",\"prompt_eval_count\":120,\"eval_count\":45,\"message\":{\"content\":\(validReviewEscaped)}}")
                case "/openai/models", "/litellm/models": return .init(body: #"{"data":[{"id":"gpt-fast"},{"id":"gpt-deep"}]}"#)
                case "/custom/models": return .init(body: #"{"models":[{"id":"corp-model"}]}"#)
                case "/openai/chat/completions", "/litellm/chat/completions":
                    let model = req.body.contains("gpt-deep") ? "gpt-deep" : "gpt-fast"
                    return .init(body: "{\"model\":\"\(model)\",\"choices\":[{\"finish_reason\":\"stop\",\"message\":{\"content\":\(validReviewEscaped)}}],\"usage\":{\"prompt_tokens\":100,\"completion_tokens\":30}}")
                case "/anthropic/models":
                    guard req.headers["x-api-key"] == "sk-ant", req.headers["anthropic-version"] == "2023-06-01" else { return .init(status: 401, body: "{}") }
                    return .init(body: #"{"data":[{"id":"claude-sonnet"}]}"#)
                case "/anthropic/messages":
                    return .init(body: "{\"stop_reason\":\"end_turn\",\"content\":[{\"type\":\"text\",\"text\":\(validReviewEscaped)}],\"usage\":{\"input_tokens\":140,\"output_tokens\":40}}")
                case "/gemini/models":
                    guard req.headers["x-goog-api-key"] == "gem-key" else { return .init(status: 401, body: "{}") }
                    return .init(body: #"{"models":[{"name":"models/gemini-2.5-pro"}]}"#)
                case "/gemini/models/gemini-2.5-pro:generateContent":
                    return .init(body: "{\"candidates\":[{\"finishReason\":\"STOP\",\"content\":{\"parts\":[{\"text\":\(validReviewEscaped)}]}}],\"usageMetadata\":{\"promptTokenCount\":90,\"candidatesTokenCount\":25}}")
                default:
                    return .init(status: 404, body: #"{"error":"not found"}"#)
                }
            }
            defer { server.stop() }
            let conn = ProviderConnectivityClient()
            let root = try makeTempDir("acrev-http-contracts")
            defer { try? FileManager.default.removeItem(at: root) }
            let secrets = DevFileSecretStore(fileURL: root.appendingPathComponent("secrets.json"))
            try secrets.setSecret("tok", for: "ref.tok")
            try secrets.setSecret("sk-ant", for: "ref.ant")
            try secrets.setSecret("gem-key", for: "ref.gem")

            let ghOK = await conn.testIntegration(IntegrationConfig(id: "gh", provider: .github, instanceName: "GH", baseURL: server.baseURL + "/gh"), token: "tok")
            try expect(ghOK.ok, "Mock GitHub failed: \(ghOK.message)")
            let ghSSO = await conn.testIntegration(IntegrationConfig(id: "gh-sso", provider: .github, instanceName: "GH SSO", baseURL: server.baseURL + "/gh"), token: "sso-needed")
            try expect(!ghSSO.ok && ghSSO.message.contains("SSO"), "Expected GitHub SSO message: \(ghSSO.message)")
            let glOK = await conn.testIntegration(IntegrationConfig(id: "gl", provider: .gitlab, instanceName: "GL", baseURL: server.baseURL + "/gl"), token: "tok")
            try expect(glOK.ok)
            let jiraOK = await conn.testIntegration(IntegrationConfig(id: "j", provider: .jira, instanceName: "Jira", baseURL: server.baseURL + "/jira"), token: "tok")
            try expect(jiraOK.ok)
            let linOK = await conn.testIntegration(IntegrationConfig(id: "l", provider: .linear, instanceName: "Linear", baseURL: server.baseURL + "/linear"), token: "tok")
            try expect(linOK.ok)
            let ollamaOK = await conn.testIntegration(IntegrationConfig(id: "ol", provider: .ollama, instanceName: "Ollama", baseURL: server.baseURL + "/ollama"), token: nil)
            try expect(ollamaOK.ok)
            let customOK = await conn.testIntegration(IntegrationConfig(id: "cg", provider: .customGateway, instanceName: "Corp", baseURL: server.baseURL + "/custom"), token: nil)
            try expect(customOK.ok, "Custom gateway models[] format failed: \(customOK.message)")
            let antOK = await conn.testIntegration(IntegrationConfig(id: "ant", provider: .anthropic, instanceName: "Anthropic", baseURL: server.baseURL + "/anthropic"), token: "sk-ant")
            try expect(antOK.ok)
            let gemOK = await conn.testIntegration(IntegrationConfig(id: "gem", provider: .gemini, instanceName: "Gemini", baseURL: server.baseURL + "/gemini"), token: "gem-key")
            try expect(gemOK.ok)

            // Verify live HTTP inference + deep/standard auto-routing across Ollama, OpenAI/LiteLLM, Anthropic & Gemini
            let gateways: [IntegrationConfig] = [
                IntegrationConfig(id: "gw-ol", provider: .ollama, instanceName: "Mock Ollama", baseURL: server.baseURL + "/ollama", dataTransferConsentAccepted: true, modelName: "qwen2.5-coder:14b"),
                IntegrationConfig(id: "gw-litellm", provider: .litellm, instanceName: "Mock LiteLLM", baseURL: server.baseURL + "/litellm", readCredentialRef: "ref.tok", dataTransferConsentAccepted: true, modelName: "gpt-fast", deepModelName: "gpt-deep"),
                IntegrationConfig(id: "gw-ant", provider: .anthropic, instanceName: "Mock Anthropic", baseURL: server.baseURL + "/anthropic", readCredentialRef: "ref.ant", dataTransferConsentAccepted: true, modelName: "claude-sonnet"),
                IntegrationConfig(id: "gw-gem", provider: .gemini, instanceName: "Mock Gemini", baseURL: server.baseURL + "/gemini", readCredentialRef: "ref.gem", dataTransferConsentAccepted: true, modelName: "gemini-2.5-pro"),
            ]
            for gw in gateways {
                let check = await LiveAgentRunner().testRuntime(kind: .builtInNoShell, gatewayID: gw.id, integrations: gateways, secrets: secrets, manualOverrides: [:])
                try expect(check.ok, "Gateway \(gw.id) testRuntime failed: \(check.message)")
                if gw.id == "gw-litellm" {
                    try expect(check.message.contains("gpt-fast") && check.message.contains("gpt-deep"), "Expected dual-tier routing in testRuntime: \(check.message)")
                }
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
            let intel = RepositoryIntelligence(
                repoID: "r", defaultBranch: "main", hasCodeowners: true,
                codeownersSummary: "* @acme/platform", agentInstructionFiles: ["AGENTS.md"],
                languageBreakdown: ["python": 10, "go": 4],
                hotspots: [ChurnHotspot(path: "a.py", commitCount: 7)]
            )
            try "Always enforce idempotency.\n".write(to: root.appendingPathComponent("AGENTS.md"), atomically: true, encoding: .utf8)
            let repoSummary = ReviewContext.repositorySummary(intel: intel, root: root)
            try expect(repoSummary.contains("Languages: python (10)"))
            try expect(repoSummary.contains("CODEOWNERS: * @acme/platform"))
            try expect(repoSummary.contains("a.py (7 commits)"))
            try expect(repoSummary.contains("Always enforce idempotency"))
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
        ("OutboundSanitizer ranks by severity then confidence and surfaces cross-specialist overlaps", {
            let ev = FindingEvidence(filePath: "auth.swift", startLine: 42, endLine: 42, snippet: "+ check()", verifiedInDiff: true, ruleID: "test", rationale: "r")
            let lowHighConf = Finding(id: "f-low", jobID: "j1", fingerprint: "fp-same", role: .codeQuality, severity: .low, status: .open, title: "Nit", summary: "s", recommendation: "r", filePath: "auth.swift", lineNumber: 10, confidence: 0.99, evidence: ev)
            let critMedConf = Finding(id: "f-crit", jobID: "j1", fingerprint: "fp-same", role: .security, severity: .critical, status: .open, title: "Bypass", summary: "s", recommendation: "r", filePath: "auth.swift", lineNumber: 42, confidence: 0.85, evidence: ev)
            let corrSameLine = Finding(id: "f-corr", jobID: "j1", fingerprint: "fp-corr", role: .correctness, severity: .high, status: .open, title: "Breaks invariant", summary: "s", recommendation: "r", filePath: "auth.swift", lineNumber: 44, confidence: 0.90, evidence: ev)
            let lowOther = Finding(id: "f-nit", jobID: "j1", fingerprint: "fp-nit", role: .documentation, severity: .low, status: .open, title: "Doc typo", summary: "s", recommendation: "r", filePath: "auth.swift", lineNumber: 120, confidence: 0.95, evidence: ev)

            // Same fingerprint: critical (0.85) must NEVER be overwritten by low (0.99)
            let deduped = OutboundSanitizer.deduplicateFindings([critMedConf, lowHighConf, lowOther, corrSameLine])
            try expect(deduped.count == 3, "expected 3 deduped findings, got \(deduped.count)")
            try expect(deduped[0].id == "f-crit", "critical finding must rank first")
            try expect(deduped[1].id == "f-corr", "high finding must rank second")
            try expect(deduped[2].id == "f-nit", "low finding must rank last")

            // Cross-specialist overlap within +-3 lines preserves both and cross-references roles
            let overlapsForSec = OutboundSanitizer.overlappingSpecialists(for: deduped[0], in: deduped)
            try expect(overlapsForSec == [.correctness], "expected correctness overlap for security finding")
            let overlapsForNit = OutboundSanitizer.overlappingSpecialists(for: deduped[2], in: deduped)
            try expect(overlapsForNit.isEmpty, "distant line should have no overlap")
        }),
        ("DiffEngine filters lockfiles and chunks large diffs cleanly on file and hunk boundaries", {
            try expect(DiffEngine.isLowSignalGeneratedFile(path: "package-lock.json"))
            try expect(DiffEngine.isLowSignalGeneratedFile(path: "api/types.pb.go"))
            try expect(DiffEngine.isLowSignalGeneratedFile(path: "vendor/lib/foo.go"))
            try expect(!DiffEngine.isLowSignalGeneratedFile(path: "Sources/ACRevCore/Auth.swift"))

            func makeFileDiff(path: String, lineCount: Int) -> String {
                var out = "diff --git a/\(path) b/\(path)\n--- a/\(path)\n+++ b/\(path)\n@@ -1,1 +1,\(lineCount) @@\n"
                for i in 1...lineCount {
                    out += "+let value_\(i) = \"\(String(repeating: "x", count: 80))\"\n"
                }
                return out
            }

            let lockDiff = makeFileDiff(path: "package-lock.json", lineCount: 200)
            let docsDiff = makeFileDiff(path: "docs/notes.md", lineCount: 150)
            let authDiff = makeFileDiff(path: "Sources/Auth/token.swift", lineCount: 150)
            let coreDiff = makeFileDiff(path: "Sources/Core/formatter.swift", lineCount: 150)
            let combined = lockDiff + docsDiff + coreDiff + authDiff

            let plan = DiffEngine.planReviewChunks(rawDiff: combined, maxChunkChars: 18_000, maxChunks: 4)
            try expect(plan.skippedGeneratedFiles == ["package-lock.json"], "lockfile should be skipped")
            try expect(plan.chunks.count >= 2, "expected multi-chunk plan for large diff, got \(plan.chunks.count)")
            try expect(plan.chunks[0].filePaths.first == "Sources/Auth/token.swift", "high-risk auth file must be prioritized first")
            try expect(plan.omittedFiles.isEmpty, "all non-generated files should fit within 4 chunks")
            try expect(plan.summaryNote?.contains("chunks") == true, "summary note should mention chunking")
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
            try expect(initial.skills.count == 19)
            try expect(initial.skills.filter(\.enabled).count == 16)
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
            try expect(partial.skills.count == 20)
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
        ("DemoFixtures deterministic offline workspace and starter specialists", {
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
            try expect(reviewers.count == 16, "expected all 16 starter specialist reviewers")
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
            try expect(k8s.roles.contains(.kubernetes) && k8s.roles.contains(.blastRadius) && k8s.roles.contains(.reliability))
            let enterprise = RiskAdaptiveSelector.selectReviewers(forPaths: ["cmd/session.go"], purpose: .enterprise)
            try expect([SpecialistRole.intent, .security, .requirements, .contractVerifier, .blastRadius].allSatisfy { enterprise.roles.contains($0) })
            let fork = RiskAdaptiveSelector.selectReviewers(forPaths: ["a.go"], isFork: true)
            try expect(fork.roles.contains(.intent) && fork.roles.contains(.apiCompatibility))

            let api = RiskAdaptiveSelector.selectReviewers(forPaths: ["Sources/API/WebhookHandler.swift"])
            try expect(api.roles.contains(.apiCompatibility) && api.roles.contains(.documentation))

            let conc = RiskAdaptiveSelector.selectReviewers(forPaths: ["internal/queue/worker_pool.go"])
            try expect(conc.roles.contains(.concurrency) && conc.roles.contains(.performance))

            let pay = RiskAdaptiveSelector.selectReviewers(forPaths: ["Sources/Billing/RefundProcessor.swift"])
            try expect(pay.roles.contains(.security) && pay.roles.contains(.database))

            let docs = RiskAdaptiveSelector.selectReviewers(forPaths: ["README.md", "docs/guide.md"])
            try expect(docs.roles == [.documentation, .requirements, .intent])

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
                printf '%s' '{"checks":[{"input":"custom policy fixture","expected":"selected policy prompt","actual":"selected policy prompt","verdict":"matched","findingIndex":null}],"findings":[]}' > "$reply"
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
            try expect(outcome.review.checks.count == 1 && outcome.review.validationIssue == nil)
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
        ("Unsupported live input records a failed review rather than clean completion", {
            let root = try makeTempDir("acrev-invalid-review")
            defer { try? FileManager.default.removeItem(at: root) }
            let paths = AppPaths(mode: .dev, overrideHome: root.appendingPathComponent("home"))
            let server = try EngineServer(paths: paths)
            try await server.start()
            let client = UnixDomainSocketClient(socketPath: paths.socketPath, devToken: try paths.readOrCreateDevToken())
            let request = BatchSubmissionRequest(urls: ["https://gitlab.example.invalid/acme/sample/-/merge_requests/1"], roles: [.testing], agentKind: .externalCodex)
            let jobs: [ReviewJob] = try await client.call(method: RPCProtocol.Method.jobsSubmitBatch, params: request)
            guard let first = jobs.first else { throw TestFailure(description: "Review was not created") }
            var detail: ReviewDetailPayload = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: first.id))
            for _ in 0..<50 where detail.job.status.isActive {
                try await Task.sleep(nanoseconds: 100_000_000)
                detail = try await client.call(method: RPCProtocol.Method.reviewsDetail, params: IDParam(id: first.id))
            }
            try expect(detail.job.status == .failed)
            try expect(detail.job.reviewExitCode == 1 && detail.job.gateStatus == "INCOMPLETE")
            try expect(detail.job.errorMessage?.isEmpty == false && detail.findings.isEmpty)
            try expect(detail.job.agentRuns.allSatisfy { $0.status == .failed && $0.errorMessage?.isEmpty == false })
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

            // Regression: deleting a worktree directory without `git worktree remove`
            // must not break re-run checkout with "missing but already registered worktree".
            let rerunManager = GitWorktreeManager(
                reposDir: paths.reposURL,
                worktreesDir: paths.worktreesURL,
                allowLocalFileProtocol: true
            )
            let staleWT = try await rerunManager.createDetachedWorktree(repoID: repoID, jobID: "stale-rerun-job", commitish: "HEAD")
            try FileManager.default.removeItem(at: staleWT)
            let recreatedWT = try await rerunManager.createDetachedWorktree(repoID: repoID, jobID: "stale-rerun-job", commitish: "HEAD")
            try expect(FileManager.default.fileExists(atPath: recreatedWT.path), "recreated worktree missing after stale registration")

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
        ("Installed local CLI binaries accept every flag ACRev passes", {
            let env = EnvironmentDiscovery.agentEnvironment()
            let flagSpecs: [(tool: String, helpArgs: [String], requiredFlags: [String])] = [
                ("agy", ["--help"], ["--disable-slash-commands", "--effort", "--output-format", "--print-timeout", "-p"]),
                ("claude", ["--help"], ["--permission-mode", "--output-format", "--json-schema", "--tools", "--disallowedTools", "--strict-mcp-config", "--mcp-config", "--setting-sources", "--no-session-persistence", "--model"]),
                ("codex", ["exec", "--help"], ["--sandbox", "--output-schema", "--output-last-message", "--json"]),
                ("gemini", ["--help"], ["--approval-mode", "--output-format", "--extensions", "--allowed-mcp-server-names", "-p"]),
                ("opencode", ["run", "--help"], ["--agent", "--format", "--archived", "--model"]),
            ]
            for spec in flagSpecs {
                let candidate = EnvironmentDiscovery.discoverSingle(tool: spec.tool)
                guard candidate.found, candidate.compatible, let path = candidate.resolvedPath else { continue }
                let help = try ProcessRunner.run(executable: path, arguments: spec.helpArgs, environment: env, timeoutSeconds: 15)
                let combined = help.stdout + "\n" + help.stderr
                try expect(help.exitCode == 0, "\(spec.tool) \(spec.helpArgs.joined(separator: " ")) failed with exit \(help.exitCode)")
                for flag in spec.requiredFlags {
                    try expect(combined.contains(flag), "Installed \(spec.tool) (\(candidate.version ?? "unknown")) does not document flag '\(flag)' used by ACRev")
                }
            }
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
