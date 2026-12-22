import Darwin
import Foundation
import ACRevIPC

public enum GitWorktreeError: Error, LocalizedError, Sendable {
    case commandFailed(String)
    case unsafePath(String)
    case caseCollisionDetected([String])
    case repoNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let msg): "Git operation failed: \(msg)"
        case .unsafePath(let msg): "Refused unsafe filesystem path: \(msg)"
        case .caseCollisionDetected(let paths):
            "APFS case-collision detected in repository: \(paths.prefix(5).joined(separator: ", "))"
        case .repoNotFound(let id): "Repository not found: \(id)"
        }
    }
}

/// Manages hardened native Git bare mirrors and independent detached worktrees per PR/MR.
/// Serializes ALL mirror mutations per repository ID to avoid `packed-refs`/config races.
public actor GitWorktreeManager {
    public let reposDir: URL
    public let worktreesDir: URL
    public let gitExecutable: String
    public let allowLocalFileProtocol: Bool
    private var repoLocks: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    public init(
        reposDir: URL,
        worktreesDir: URL,
        gitExecutable: String = "/usr/bin/git",
        allowLocalFileProtocol: Bool = false
    ) {
        self.reposDir = reposDir
        self.worktreesDir = worktreesDir
        self.gitExecutable = gitExecutable
        self.allowLocalFileProtocol = allowLocalFileProtocol
    }

    /// Returns the complete hardened git configuration flags used on every invocation.
    public static func hardenedGitConfigArgs(allowLocalFileProtocol: Bool = false) -> [String] {
        var args = [
            "-c", "core.hooksPath=/dev/null",
            "-c", "core.fsmonitor=false",
            "-c", "core.pager=cat",
            "-c", "core.editor=false",
            "-c", "core.sshCommand=/bin/false",
            "-c", "core.gitProxy=",
            "-c", "core.askPass=",
            "-c", "credential.helper=",
            "-c", "diff.external=",
            "-c", "core.attributesFile=/dev/null",
            "-c", "protocol.allow=never",
            "-c", "protocol.https.allow=always",
            "-c", "submodule.recurse=false",
            "-c", "safe.bareRepository=explicit",
            "-c", "gc.auto=0",
            "-c", "filter.lfs.clean=false",
            "-c", "filter.lfs.smudge=false",
            "-c", "filter.lfs.process=",
        ]
        if allowLocalFileProtocol {
            args.append(contentsOf: ["-c", "protocol.file.allow=always"])
        }
        return args
    }

    public static func hardenedEnvironment() -> [String: String] {
        var env = [
            "PATH": "/usr/bin:/bin:/opt/homebrew/bin:/usr/local/bin",
            "LC_ALL": "C",
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": "/dev/null",
            "GIT_ATTR_NOSYSTEM": "1",
            "GIT_TERMINAL_PROMPT": "0",
            "GIT_ASKPASS": "/bin/echo",
        ]
        if let devDir = ProcessInfo.processInfo.environment["DEVELOPER_DIR"], !devDir.isEmpty {
            env["DEVELOPER_DIR"] = devDir
        } else if FileManager.default.isExecutableFile(atPath: "/Library/Developer/CommandLineTools/usr/bin/git") {
            env["DEVELOPER_DIR"] = "/Library/Developer/CommandLineTools"
        }
        return env
    }

    public func ensureBareMirror(repoID: String, remoteURL: String) async throws -> URL {
        try await withRepoLock(repoID) {
            let mirrorURL = self.mirrorURL(for: repoID)
            let fm = FileManager.default
            if !fm.fileExists(atPath: self.reposDir.path) {
                try fm.createDirectory(at: self.reposDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            if !fm.fileExists(atPath: mirrorURL.path) {
                var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
                args.append(contentsOf: ["clone", "--bare", "--filter=blob:none", "--", remoteURL, mirrorURL.path])
                var res = try ProcessRunner.run(
                    executable: self.gitExecutable,
                    arguments: args,
                    environment: Self.hardenedEnvironment(),
                    timeoutSeconds: 180
                )
                if res.exitCode != 0 && self.allowLocalFileProtocol {
                    // Local fixture repos without uploadpack.allowfilter fallback cleanly
                    var fallbackArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: true)
                    fallbackArgs.append(contentsOf: ["clone", "--bare", "--", remoteURL, mirrorURL.path])
                    res = try ProcessRunner.run(
                        executable: self.gitExecutable,
                        arguments: fallbackArgs,
                        environment: Self.hardenedEnvironment(),
                        timeoutSeconds: 180
                    )
                }
                guard res.exitCode == 0 else {
                    throw GitWorktreeError.commandFailed(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            } else {
                var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
                args.append(contentsOf: ["--git-dir", mirrorURL.path, "fetch", "--prune", "--", "origin", "+refs/heads/*:refs/heads/*"])
                _ = try ProcessRunner.run(
                    executable: self.gitExecutable,
                    arguments: args,
                    environment: Self.hardenedEnvironment(),
                    timeoutSeconds: 120
                )
            }
            return mirrorURL
        }
    }

    public func createDetachedWorktree(repoID: String, jobID: String, commitish: String) async throws -> URL {
        try await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            let fm = FileManager.default
            if !fm.fileExists(atPath: self.worktreesDir.path) {
                try fm.createDirectory(at: self.worktreesDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            let safeJobID = jobID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let wtURL = self.worktreesDir.appendingPathComponent(safeJobID, isDirectory: true)
            if fm.fileExists(atPath: wtURL.path) {
                try? self.removeWorktreeUnlocked(mirror: mirror, worktree: wtURL)
            }
            self.pruneWorktreesUnlocked(mirror: mirror)

            // Detect APFS case collisions before checkout
            let collisions = try self.detectCaseCollisions(mirror: mirror, commitish: commitish)
            if !collisions.isEmpty {
                throw GitWorktreeError.caseCollisionDetected(collisions)
            }

            var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            args.append(contentsOf: ["--git-dir", mirror.path, "worktree", "add", "--force", "--detach", "--", wtURL.path, commitish])
            let res = try ProcessRunner.run(
                executable: self.gitExecutable,
                arguments: args,
                environment: Self.hardenedEnvironment(),
                timeoutSeconds: 90
            )
            guard res.exitCode == 0 else {
                throw GitWorktreeError.commandFailed(res.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return wtURL
        }
    }

    /// Clones/updates a real remote GitHub bare mirror (shallow blobless for speed), fetches `refs/pull/<N>/head`,
    /// and checks out an isolated detached worktree for this review job.
    /// Auth header is passed strictly via in-memory CLI args and NEVER written to `.git/config` or logs.
    public func cloneAndCheckoutGitHubPR(
        repoID: String,
        ownerRepo: String,
        prNumber: Int,
        jobID: String,
        host: String = "github.com",
        bearerToken: String? = nil
    ) async throws -> URL {
        try await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            let fm = FileManager.default
            if !fm.fileExists(atPath: self.reposDir.path) {
                try fm.createDirectory(at: self.reposDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            if !fm.fileExists(atPath: self.worktreesDir.path) {
                try fm.createDirectory(at: self.worktreesDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }

            let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
            let gitHost = cleanHost.isEmpty ? "github.com" : cleanHost
            let remoteURL = "https://\(gitHost)/\(ownerRepo).git"

            var authArgs: [String] = []
            if let bearerToken, !bearerToken.isEmpty {
                let raw = "x-access-token:\(bearerToken)"
                let b64 = Data(raw.utf8).base64EncodedString()
                authArgs = ["-c", "http.extraHeader=Authorization: Basic \(b64)"]
            }

            if !fm.fileExists(atPath: mirror.path) {
                var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: false)
                args.append(contentsOf: authArgs)
                args.append(contentsOf: ["clone", "--bare", "--depth=50", "--", remoteURL, mirror.path])
                let res = try ProcessRunner.run(
                    executable: self.gitExecutable,
                    arguments: args,
                    environment: Self.hardenedEnvironment(),
                    timeoutSeconds: 180
                )
                guard res.exitCode == 0 else {
                    throw GitWorktreeError.commandFailed("Clone failed for \(ownerRepo): \(res.stderr.prefix(240))")
                }
            }

            let prRef = "refs/reviewops/pr-\(prNumber)"
            var fetchArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: false)
            fetchArgs.append(contentsOf: authArgs)
            fetchArgs.append(contentsOf: ["--git-dir", mirror.path, "fetch", "--depth=50", "--", remoteURL, "+refs/pull/\(prNumber)/head:\(prRef)"])
            let fetchRes = try ProcessRunner.run(
                executable: self.gitExecutable,
                arguments: fetchArgs,
                environment: Self.hardenedEnvironment(),
                timeoutSeconds: 120
            )
            guard fetchRes.exitCode == 0 else {
                throw GitWorktreeError.commandFailed("PR ref fetch failed for \(ownerRepo)#\(prNumber): \(fetchRes.stderr.prefix(240))")
            }

            let safeJobID = jobID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let wtURL = self.worktreesDir.appendingPathComponent(safeJobID, isDirectory: true)
            if fm.fileExists(atPath: wtURL.path) {
                try? self.removeWorktreeUnlocked(mirror: mirror, worktree: wtURL)
            }
            self.pruneWorktreesUnlocked(mirror: mirror)

            let collisions = try self.detectCaseCollisions(mirror: mirror, commitish: prRef)
            if !collisions.isEmpty {
                throw GitWorktreeError.caseCollisionDetected(collisions)
            }

            var wtArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: false)
            wtArgs.append(contentsOf: ["--git-dir", mirror.path, "worktree", "add", "--force", "--detach", "--", wtURL.path, prRef])
            let wtRes = try ProcessRunner.run(
                executable: self.gitExecutable,
                arguments: wtArgs,
                environment: Self.hardenedEnvironment(),
                timeoutSeconds: 90
            )
            guard wtRes.exitCode == 0 else {
                throw GitWorktreeError.commandFailed("Worktree checkout failed: \(wtRes.stderr.prefix(240))")
            }
            return wtURL
        }
    }

    public func checkedOutHead(at worktree: URL) throws -> String {
        let args = Self.hardenedGitConfigArgs() + ["-C", worktree.path, "rev-parse", "--verify", "HEAD"]
        let result = try ProcessRunner.run(executable: gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 15)
        guard result.exitCode == 0 else { throw GitWorktreeError.commandFailed("Unable to resolve checked-out revision.") }
        return result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public func validateReviewWorktree(at worktree: URL, expectedHead: String) throws {
        guard try checkedOutHead(at: worktree) == expectedHead else {
            throw GitWorktreeError.commandFailed("Review worktree revision changed. Rerun against a fresh checkout.")
        }
        let args = Self.hardenedGitConfigArgs() + ["-C", worktree.path, "status", "--porcelain", "--untracked-files=all"]
        let result = try ProcessRunner.run(executable: gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 15)
        guard result.exitCode == 0, !result.timedOut else {
            throw GitWorktreeError.commandFailed("Unable to verify review worktree integrity.")
        }
        guard result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw GitWorktreeError.commandFailed("The review worktree was modified. Results require a fresh, unchanged checkout.")
        }
    }

    public func listTreeFiles(repoID: String, commitish: String = "HEAD") async -> [String] {
        let mirror = self.mirrorURL(for: repoID)
        guard FileManager.default.fileExists(atPath: mirror.path) else { return [] }
        var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
        args.append(contentsOf: ["--git-dir", mirror.path, "ls-tree", "-r", "--name-only", commitish, "--"])
        guard let res = try? ProcessRunner.run(
            executable: self.gitExecutable,
            arguments: args,
            environment: Self.hardenedEnvironment(),
            timeoutSeconds: 20
        ), res.exitCode == 0 else {
            return []
        }
        return res.stdout.split(separator: "\n").map(String.init)
    }

    public func removeWorktree(repoID: String, jobID: String) async throws {
        try await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            let safeJobID = jobID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
            let wtURL = self.worktreesDir.appendingPathComponent(safeJobID, isDirectory: true)
            try self.removeWorktreeUnlocked(mirror: mirror, worktree: wtURL)
        }
    }

    public func pruneStaleWorktrees(repoID: String) async {
        try? await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            guard FileManager.default.fileExists(atPath: mirror.path) else { return }
            var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            args.append(contentsOf: ["--git-dir", mirror.path, "worktree", "prune"])
            _ = try? ProcessRunner.run(
                executable: self.gitExecutable,
                arguments: args,
                environment: Self.hardenedEnvironment(),
                timeoutSeconds: 30
            )
        }
    }

    public func diffBetween(repoID: String, base: String, head: String) async throws -> String {
        try await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            args.append(contentsOf: ["--git-dir", mirror.path, "diff", "--no-color", "--no-ext-diff", "--no-textconv", base, head, "--"])
            let res = try ProcessRunner.run(
                executable: self.gitExecutable,
                arguments: args,
                environment: Self.hardenedEnvironment(),
                timeoutSeconds: 60
            )
            guard res.exitCode == 0 else {
                throw GitWorktreeError.commandFailed(res.stderr)
            }
            return res.stdout
        }
    }

    public func extractRepositoryIntelligence(repoID: String, commitish: String = "HEAD") async throws -> RepositoryIntelligence {
        try await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)

            // Default branch
            var symArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            symArgs.append(contentsOf: ["--git-dir", mirror.path, "symbolic-ref", "--short", "HEAD"])
            let symRes = try? ProcessRunner.run(executable: self.gitExecutable, arguments: symArgs, environment: Self.hardenedEnvironment(), timeoutSeconds: 15)
            let defaultBranch = symRes?.exitCode == 0
                ? symRes!.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                : "main"

            // Tree file listing
            var lsArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            lsArgs.append(contentsOf: ["--git-dir", mirror.path, "ls-tree", "-r", "--name-only", commitish, "--"])
            let lsRes = try ProcessRunner.run(executable: self.gitExecutable, arguments: lsArgs, environment: Self.hardenedEnvironment(), timeoutSeconds: 30)
            let files = lsRes.stdout.split(separator: "\n").map(String.init)

            var hasCodeowners = false
            var agentFiles: [String] = []
            var prTemplate: String?
            var langCounts: [String: Int] = [:]

            for path in files {
                let lower = path.lowercased()
                if lower == "codeowners" || lower == ".github/codeowners" || lower == "docs/codeowners" {
                    hasCodeowners = true
                }
                if lower == "agents.md" || lower == "claude.md" || lower == ".acrev.yml" || lower == ".acrev.yaml" || lower == ".reviewops.yml" || lower == ".reviewops.yaml" {
                    agentFiles.append(path)
                }
                if lower.contains("pull_request_template") || lower.contains("merge_request_templates") {
                    prTemplate = path
                }
                let lang = DiffEngine.detectLanguage(from: path)
                if lang != "text" {
                    langCounts[lang, default: 0] += 1
                }
            }

            // Recent churn hotspots (last 100 commits)
            var logArgs = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            logArgs.append(contentsOf: ["--git-dir", mirror.path, "log", "-n", "100", "--name-only", "--pretty=format:"])
            let logRes = try? ProcessRunner.run(executable: self.gitExecutable, arguments: logArgs, environment: Self.hardenedEnvironment(), timeoutSeconds: 30)
            var churnMap: [String: Int] = [:]
            if let logOut = logRes?.stdout {
                for line in logOut.split(separator: "\n") where !line.isEmpty {
                    churnMap[String(line), default: 0] += 1
                }
            }
            let hotspots = churnMap
                .sorted { $0.value > $1.value }
                .prefix(8)
                .map { ChurnHotspot(path: $0.key, commitCount: $0.value) }

            return RepositoryIntelligence(
                repoID: repoID,
                defaultBranch: defaultBranch.isEmpty ? "main" : defaultBranch,
                hasCodeowners: hasCodeowners,
                codeownersSummary: hasCodeowners ? "CODEOWNERS detected in repository." : nil,
                agentInstructionFiles: agentFiles.sorted(),
                prTemplatePath: prTemplate,
                languageBreakdown: langCounts,
                hotspots: hotspots,
                updatedAt: Date()
            )
        }
    }

    public func listWorktrees(repoID: String) async -> [String] {
        (try? await withRepoLock(repoID) {
            let mirror = self.mirrorURL(for: repoID)
            guard FileManager.default.fileExists(atPath: mirror.path) else { return [] }
            var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: self.allowLocalFileProtocol)
            args.append(contentsOf: ["--git-dir", mirror.path, "worktree", "list", "--porcelain"])
            guard let res = try? ProcessRunner.run(executable: self.gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 20) else {
                return []
            }
            return res.stdout
                .split(separator: "\n")
                .filter { $0.hasPrefix("worktree ") }
                .map { String($0.dropFirst(9)) }
        }) ?? []
    }

    /// Reads a regular file safely from inside a worktree root using `O_NOFOLLOW | O_NONBLOCK`
    /// and `fstat(S_ISREG)` — defeats symlink escapes, hardlink surprises, and hanging FIFOs.
    public static func safeReadFile(relativePath: String, insideRoot rootURL: URL, maxBytes: Int = 1_048_576) throws -> String {
        guard !relativePath.hasPrefix("/"), !relativePath.split(separator: "/").contains("..") else {
            throw GitWorktreeError.unsafePath("Path traversal refused: \(relativePath)")
        }
        let targetURL = rootURL.appendingPathComponent(relativePath)
        let canonicalRoot = rootURL.resolvingSymlinksInPath().path
        let canonicalParent = targetURL.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard canonicalParent == canonicalRoot || canonicalParent.hasPrefix(canonicalRoot + "/") else {
            throw GitWorktreeError.unsafePath("Resolved path escapes worktree root: \(relativePath)")
        }

        let fd = open(targetURL.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {
            throw GitWorktreeError.unsafePath("Unable to safely open \(relativePath): \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            throw GitWorktreeError.unsafePath("fstat failed for \(relativePath)")
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            throw GitWorktreeError.unsafePath("Refused non-regular file (FIFO/symlink/device): \(relativePath)")
        }
        guard st.st_nlink <= 1 else {
            throw GitWorktreeError.unsafePath("Refused hardlinked file (nlink=\(st.st_nlink)): \(relativePath)")
        }

        var data = Data()
        var buf = [UInt8](repeating: 0, count: 16384)
        while data.count < maxBytes {
            let n = read(fd, &buf, min(buf.count, maxBytes - data.count))
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
        }
        return String(decoding: data, as: UTF8.self)
    }

    public func mirrorURL(for repoID: String) -> URL {
        let safe = repoID.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "..", with: "_")
        return reposDir.appendingPathComponent("\(safe).git", isDirectory: true)
    }

    // MARK: - Helpers

    private func removeWorktreeUnlocked(mirror: URL, worktree: URL) throws {
        if FileManager.default.fileExists(atPath: mirror.path) {
            var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: allowLocalFileProtocol)
            args.append(contentsOf: ["--git-dir", mirror.path, "worktree", "remove", "--force", "--", worktree.path])
            _ = try? ProcessRunner.run(executable: gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 30)
        }
        if FileManager.default.fileExists(atPath: worktree.path) {
            try? FileManager.default.removeItem(at: worktree)
        }
    }

    private func pruneWorktreesUnlocked(mirror: URL) {
        guard FileManager.default.fileExists(atPath: mirror.path) else { return }
        var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: allowLocalFileProtocol)
        args.append(contentsOf: ["--git-dir", mirror.path, "worktree", "prune"])
        _ = try? ProcessRunner.run(executable: gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 30)
    }

    private func detectCaseCollisions(mirror: URL, commitish: String) throws -> [String] {
        var args = Self.hardenedGitConfigArgs(allowLocalFileProtocol: allowLocalFileProtocol)
        args.append(contentsOf: ["--git-dir", mirror.path, "ls-tree", "-r", "--name-only", commitish, "--"])
        let res = try ProcessRunner.run(executable: gitExecutable, arguments: args, environment: Self.hardenedEnvironment(), timeoutSeconds: 20)
        guard res.exitCode == 0 else { return [] }
        var seen: [String: String] = [:]
        var collisions: [String] = []
        for raw in res.stdout.split(separator: "\n") {
            let path = String(raw)
            let folded = path.decomposedStringWithCanonicalMapping.lowercased()
            if let existing = seen[folded], existing != path {
                collisions.append("\(existing) <-> \(path)")
            } else {
                seen[folded] = path
            }
        }
        return collisions
    }

    private func withRepoLock<T>(_ repoID: String, operation: () throws -> T) async throws -> T {
        while repoLocks.contains(repoID) {
            await withCheckedContinuation { continuation in
                waiters[repoID, default: []].append(continuation)
            }
        }
        repoLocks.insert(repoID)
        defer {
            repoLocks.remove(repoID)
            if var queue = waiters[repoID], !queue.isEmpty {
                let next = queue.removeFirst()
                waiters[repoID] = queue.isEmpty ? nil : queue
                next.resume()
            }
        }
        return try operation()
    }
}
