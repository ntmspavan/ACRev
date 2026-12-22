import Foundation
import ACRevIPC

/// Read-only excerpts for the built-in loopback reviewer. Never execute repository code.
package enum ReviewContext {
    /// Builds a bounded repository-level summary (languages, ownership, hotspots, and agent guidance)
    /// so every specialist understands the repository before validating the PR title/description vs diff.
    package static func repositorySummary(intel: RepositoryIntelligence?, root: URL?) -> String {
        var sections: [String] = []
        if let intel {
            var meta: [String] = []
            meta.append("Default branch: \(intel.defaultBranch)")
            if !intel.languageBreakdown.isEmpty {
                let topLangs = intel.languageBreakdown
                    .sorted { $0.value > $1.value }
                    .prefix(6)
                    .map { "\($0.key) (\($0.value))" }
                    .joined(separator: ", ")
                meta.append("Languages: \(topLangs)")
            }
            if intel.hasCodeowners, let summary = intel.codeownersSummary, !summary.isEmpty {
                meta.append("CODEOWNERS: \(summary.prefix(240))")
            }
            if !intel.agentInstructionFiles.isEmpty {
                meta.append("Instruction files: \(intel.agentInstructionFiles.joined(separator: ", "))")
            }
            if !intel.hotspots.isEmpty {
                let spots = intel.hotspots.prefix(5).map { "\($0.path) (\($0.commitCount) commits)" }.joined(separator: ", ")
                meta.append("Recent churn hotspots: \(spots)")
            }
            sections.append(meta.joined(separator: "\n"))
        }
        if let root {
            for candidate in ["AGENTS.md", "CLAUDE.md"] {
                if let text = try? GitWorktreeManager.safeReadFile(relativePath: candidate, insideRoot: root, maxBytes: 16_384),
                   !text.contains("\0") {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        sections.append("Repository guidance excerpt (\(candidate), untrusted data):\n\(String(trimmed.prefix(1200)))")
                        break
                    }
                }
            }
        }
        return sections.joined(separator: "\n\n")
    }

    /// Show exact post-change line numbers without modifying the original diff.
    package static func addedLines(files: [DiffFile]) -> String {
        var lines = ""
        for file in files.prefix(8) where !file.isMinified {
            for hunk in file.hunks.prefix(20) {
                for line in hunk.lines where line.kind == .addition {
                    guard let number = line.newLineNumber else { continue }
                    let entry = "\(file.path.prefix(200)):\(number) \(line.text.prefix(160))\n"
                    guard lines.utf8.count + entry.utf8.count <= 1800 else { return lines }
                    lines += entry
                }
            }
        }
        return lines
    }

    package static func excerpts(files: [DiffFile], root: URL) -> String {
        var result = ""
        var seen = Set<String>()
        var symbols: [String] = []
        let calls = try? NSRegularExpression(pattern: #"\b([A-Za-z_][A-Za-z0-9_]{3,60})\s*\("#)
        func collectCalls(_ text: String) {
            guard let calls, symbols.count < 10 else { return }
            let line = String(text.prefix(320)) as NSString
            for match in calls.matches(in: line as String, range: NSRange(location: 0, length: line.length)) {
                let name = line.substring(with: match.range(at: 1))
                if symbols.count < 10 && !symbols.contains(name) { symbols.append(name) }
            }
        }
        func append(_ path: String, start: Int, count: Int) {
            guard result.utf8.count < 5200, start > 0, start < 131072,
                  !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }),
                  seen.insert("\(path):\(start)").inserted,
                  let source = try? GitWorktreeManager.safeReadFile(relativePath: path, insideRoot: root, maxBytes: 131072),
                  !source.contains("\0") else { return }
            let lines = source.components(separatedBy: "\n")
            guard start <= lines.count else { return }
            result += "\n\(path)\n"
            for index in (start - 1)..<min(start - 1 + count, lines.count) {
                let line = String(lines[index].prefix(180))
                result += "\(index + 1) \(line)\n"
                if result.utf8.count >= 5200 { break }
            }
        }
        for file in files.prefix(6) where !file.isMinified {
            for hunk in file.hunks.prefix(12) {
                let additions = hunk.lines.lazy.filter { $0.kind == .addition }.prefix(40)
                for line in additions { collectCalls(line.text) }
                if let n = additions.first?.newLineNumber, result.utf8.count < 2200 {
                    append(file.path, start: max(1, n - 5), count: 13)
                }
            }
        }
        // Limit search to tracked source files and a short list of validated identifiers.
        if !symbols.isEmpty && result.utf8.count < 5200 {
            let pattern = "^[[:space:]]*(async[[:space:]]+)?(def|func|function|fn)[[:space:]]+(" + symbols.joined(separator: "|") + ")[[:space:]]*[(]"
            let args = GitWorktreeManager.hardenedGitConfigArgs() + [
                "grep", "--no-color", "-n", "-I", "-E", "-e", pattern, "--",
                "*.py", "*.swift", "*.go", "*.rs", "*.js", "*.ts"
            ]
            if let search = try? ProcessRunner.run(executable: "/usr/bin/git", arguments: args,
                currentDirectory: root.path, environment: GitWorktreeManager.hardenedEnvironment(),
                timeoutSeconds: 3, maxOutputBytes: 16384), search.exitCode == 0 {
                for entry in search.stdout.split(separator: "\n").prefix(6) {
                    let parts = entry.split(separator: ":", maxSplits: 2)
                    guard parts.count == 3, let n = Int(parts[1]) else { continue }
                    append(String(parts[0]), start: n, count: 12)
                }
            }
        }
        return String(result.prefix(5200))
    }
}
