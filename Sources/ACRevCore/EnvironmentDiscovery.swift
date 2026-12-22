import Darwin
import Foundation
import ACRevIPC

/// Safe macOS environment discovery for selected tools without executing arbitrary shell startup scripts.
public enum EnvironmentDiscovery {
    private static let standardSearchDirs: [String] = {
        let home = NSHomeDirectory()
        var dirs: [String] = []
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            dirs.append(contentsOf: pathEnv.split(separator: ":").map(String.init))
        }
        dirs.append(contentsOf: [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/local/opt/node/bin",
            "/usr/bin",
            "/bin",
            "\(home)/.local/bin",
            "\(home)/.claude/local",
            "\(home)/.opencode/bin",
            "\(home)/.antigravity/bin",
            "\(home)/.antigravity/antigravity/bin",
            "/Applications/Antigravity.app/Contents/Resources/app/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.asdf/shims",
            "\(home)/.volta/bin",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin",
            "\(home)/.npm-global/bin",
            "/run/current-system/sw/bin",
        ])
        let nvm = URL(fileURLWithPath: home).appendingPathComponent(".nvm/versions/node")
        if let versions = try? FileManager.default.contentsOfDirectory(at: nvm, includingPropertiesForKeys: nil) {
            dirs.append(contentsOf: versions.sorted { $0.lastPathComponent.compare($1.lastPathComponent, options: .numeric) == .orderedDescending }.map { $0.appendingPathComponent("bin").path })
        }
        var seen = Set<String>()
        return dirs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }()

    public static func discover(tools: [String], manualOverrides: [String: String] = [:]) -> [DiscoveryCandidate] {
        tools.map { tool in
            discoverSingle(tool: tool, manualOverride: manualOverrides[tool], nodeOverride: manualOverrides["node"])
        }
    }

    /// Selects a zero-friction default execution runtime on first launch:
    /// prefers an installed & authenticated open CLI when local Ollama is not running.
    public static func recommendedDefaultAgent(manualOverrides: [String: String] = [:], hasLocalOllamaModels: Bool) -> AgentKind {
        let priority: [AgentKind] = [.externalAntigravity, .externalClaude, .externalCodex, .externalGemini, .externalOpenCode]
        if !hasLocalOllamaModels {
            let candidates = priority.compactMap { kind -> (AgentKind, DiscoveryCandidate)? in
                guard let tool = kind.cliTool else { return nil }
                let found = discoverSingle(tool: tool, manualOverride: manualOverrides[tool], nodeOverride: manualOverrides["node"])
                return found.found && found.compatible ? (kind, found) : nil
            }
            if let authed = candidates.first(where: { $0.1.authDetected }) { return authed.0 }
            if let any = candidates.first { return any.0 }
        }
        return .builtInNoShell
    }

    public static func agentEnvironment(nodeOverride: String? = nil, for agentKind: AgentKind? = nil) -> [String: String] {
        var env = GitWorktreeManager.hardenedEnvironment()
        env["HOME"] = NSHomeDirectory()
        let candidates = ([nodeOverride].compactMap { $0 }) + standardSearchDirs.map { "\($0)/node" }
        if let node = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) && !isWorldWritable(path: ($0 as NSString).deletingLastPathComponent) }) {
            let directory = (node as NSString).deletingLastPathComponent
            env["PATH"] = "\(directory):\(env["PATH"] ?? "/usr/bin:/bin")"
        }
        // Forward only provider-specific API key env vars scoped to the exact selected CLI (never cross-leaking).
        let parentEnv = ProcessInfo.processInfo.environment
        let allowedKeys: [String]
        switch agentKind {
        case .externalClaude: allowedKeys = ["ANTHROPIC_API_KEY"]
        case .externalCodex: allowedKeys = ["OPENAI_API_KEY", "CODEX_HOME"]
        case .externalGemini: allowedKeys = ["GEMINI_API_KEY", "GOOGLE_API_KEY", "GOOGLE_GENAI_USE_VERTEXAI", "GOOGLE_GENAI_USE_GCA"]
        default: allowedKeys = []
        }
        for key in allowedKeys {
            if let value = parentEnv[key], !value.isEmpty {
                env[key] = value
            }
        }
        return env
    }

    public static func discoverSingle(tool: String, manualOverride: String? = nil, nodeOverride: String? = nil) -> DiscoveryCandidate {
        let fm = FileManager.default
        var candidatePath: String?
        var securityNote: String?

        if let manualOverride, !manualOverride.isEmpty {
            if fm.isExecutableFile(atPath: manualOverride) {
                candidatePath = canonicalize(path: manualOverride)
            } else {
                return DiscoveryCandidate(
                    toolName: tool,
                    found: false,
                    compatible: false,
                    securityNote: "Configured manual override path is not executable: \(manualOverride)"
                )
            }
        } else {
            for dir in standardSearchDirs {
                let candidate = (dir as NSString).appendingPathComponent(tool)
                if fm.isExecutableFile(atPath: candidate) {
                    if isWorldWritable(path: dir) {
                        securityNote = "Skipped world-writable directory: \(dir)"
                        continue
                    }
                    candidatePath = canonicalize(path: candidate)
                    break
                }
            }
        }

        guard let path = candidatePath else {
            return DiscoveryCandidate(toolName: tool, found: false, compatible: false, securityNote: securityNote)
        }

        // Validate executable version directly (no shell startup scripts!)
        let versionRes: ProcessResult?
        do {
            versionRes = try ProcessRunner.run(executable: path, arguments: ["--version"], environment: agentEnvironment(nodeOverride: nodeOverride), timeoutSeconds: 10)
            if let versionRes, versionRes.exitCode != 0 {
                securityNote = versionRes.timedOut ? "Executable found, but its version check timed out." : "Executable found, but its version check exited with code \(versionRes.exitCode)."
            }
        } catch {
            versionRes = nil
            securityNote = "Executable found, but the background engine could not start it. Check file permissions and use a local CLI directory outside protected Documents folders."
        }
        let rawVersion = versionRes?.stdout.split(separator: "\n").first.map(String.init)
            ?? versionRes?.stderr.split(separator: "\n").first.map(String.init)
        let compatible = (versionRes?.exitCode == 0)

        var authDetected = false
        var authNote: String?
        let home = NSHomeDirectory()
        switch tool {
        case "gh":
            let hostsFile = "\(home)/.config/gh/hosts.yml"
            if fm.fileExists(atPath: hostsFile) {
                authDetected = true
                authNote = "Existing gh config detected (read-only/discovery reuse recommended; verify token scopes)."
            }
        case "glab":
            let glabFile = "\(home)/.config/glab-cli/config.yml"
            if fm.fileExists(atPath: glabFile) {
                authDetected = true
                authNote = "Existing glab config detected (verify Reporter vs Maintainer token scope)."
            }
        case "agy":
            if fm.fileExists(atPath: "\(home)/.gemini/antigravity-cli") || fm.fileExists(atPath: "\(home)/.gemini/antigravity") {
                authDetected = true
                authNote = "Antigravity CLI state detected (runs non-interactively via `agy -p` in PR worktree)."
            }
        case "claude":
            if fm.fileExists(atPath: "\(home)/.claude") || ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"] != nil {
                authDetected = true
                authNote = "Existing Claude CLI state detected (opt-in Tier 2 harness)."
            }
        case "codex":
            if fm.fileExists(atPath: "\(home)/.codex")
                || fm.fileExists(atPath: "\(home)/.local/share/ekko-agents/codex-home")
                || ProcessInfo.processInfo.environment["OPENAI_API_KEY"] != nil
                || ProcessInfo.processInfo.environment["CODEX_HOME"] != nil
            {
                authDetected = true
                authNote = "Existing Codex CLI state detected (opt-in Tier 2 harness)."
            }
        case "gemini":
            if fm.fileExists(atPath: "\(home)/.gemini") || ProcessInfo.processInfo.environment["GEMINI_API_KEY"] != nil {
                authDetected = true
                authNote = "Existing Gemini CLI state detected (opt-in Tier 2 harness)."
            }
        case "opencode":
            if fm.fileExists(atPath: "\(home)/.config/opencode") {
                authDetected = true
                authNote = "Existing OpenCode config detected (opt-in Tier 2 harness)."
            }
        case "ollama":
            authDetected = true
            authNote = "Check the configured model and destination before sending code."
        default:
            break
        }

        return DiscoveryCandidate(
            toolName: tool,
            found: true,
            resolvedPath: path,
            version: rawVersion?.trimmingCharacters(in: .whitespacesAndNewlines),
            compatible: compatible,
            authDetected: authDetected,
            authNote: authNote,
            securityNote: securityNote
        )
    }

    private static func isWorldWritable(path: String) -> Bool {
        var st = stat()
        guard stat(path, &st) == 0 else { return false }
        // Ignore sticky-bit directories like /tmp; block ordinary world-writable dirs
        let worldWrite = (st.st_mode & S_IWOTH) != 0
        let sticky = (st.st_mode & S_ISVTX) != 0
        return worldWrite && !sticky
    }

    private static func canonicalize(path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}
