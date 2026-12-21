import Darwin
import Foundation
import ReviewOpsIPC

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
            "/usr/bin",
            "/bin",
            "\(home)/.local/bin",
            "\(home)/.antigravity/bin",
            "\(home)/.antigravity/antigravity/bin",
            "/Applications/Antigravity.app/Contents/Resources/app/bin",
            "\(home)/.local/share/mise/shims",
            "\(home)/.asdf/shims",
            "\(home)/.npm-global/bin",
            "/run/current-system/sw/bin",
        ])
        var seen = Set<String>()
        return dirs.filter { !$0.isEmpty && seen.insert($0).inserted }
    }()

    public static func discover(tools: [String], manualOverrides: [String: String] = [:]) -> [DiscoveryCandidate] {
        tools.map { tool in
            discoverSingle(tool: tool, manualOverride: manualOverrides[tool])
        }
    }

    public static func discoverSingle(tool: String, manualOverride: String? = nil) -> DiscoveryCandidate {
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
        let versionRes = try? ProcessRunner.run(
            executable: path,
            arguments: ["--version"],
            environment: GitWorktreeManager.hardenedEnvironment(),
            timeoutSeconds: 5
        )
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
            if fm.fileExists(atPath: "\(home)/.codex") || ProcessInfo.processInfo.environment["OPENAI_API_KEY"] != nil {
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
