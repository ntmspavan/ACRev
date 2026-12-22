import CryptoKit
import Foundation
import ACRevIPC

public enum SkillPackError: Error, LocalizedError, Sendable {
    case oversized(String)
    case untrustedLocation(String)
    case tooManyAliases
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .oversized(let msg): "Skill pack exceeds safety size limit: \(msg)"
        case .untrustedLocation(let msg): "Refused skill pack outside approved directory: \(msg)"
        case .tooManyAliases: "Skill pack rejected due to YAML alias/anchor bomb protection."
        case .invalid(let msg): "Invalid skill pack: \(msg)"
        }
    }
}

/// The user's approved skills directory is the only runtime source of reviewer instructions.
/// A folder's stable ID is its name. Files in review worktrees are never read as skill packs.
public enum SkillPackLoader {
    public static let maxFileBytes = 64 * 1024
    public static let maxSkills = 128

    public static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 80 && id.utf8.allSatisfy {
            (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        } && id.first?.isLetter == true
    }

    private static func skillFiles(from directory: URL) throws -> [URL] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }
        let folders = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        return folders.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap { folder in
            // Inspect immediate children only. No recursion into untrusted directories.
            let file = folder.appendingPathComponent("SKILL.md")
            return fm.fileExists(atPath: file.path) ? file : nil
        }
    }

    public static func loadApprovedSkills(from directory: URL, worktreeRoot: URL? = nil) throws -> [SkillPack] {
        if let wt = worktreeRoot {
            let canonicalDir = directory.resolvingSymlinksInPath().path
            let canonicalWT = wt.resolvingSymlinksInPath().path
            if canonicalDir == canonicalWT || canonicalDir.hasPrefix(canonicalWT + "/") {
                throw SkillPackError.untrustedLocation("Skills may never be auto-loaded from an untrusted PR worktree.")
            }
        }
        let files = try skillFiles(from: directory)
        guard files.count <= maxSkills else { throw SkillPackError.invalid("At most \(maxSkills) skills are supported.") }
        return try files.map { try loadSkillFile(at: $0, approvedRoot: directory) }
    }

    /// Invalid packs are surfaced individually, so a malformed community skill cannot hide the rest.
    public static func catalog(from directory: URL) throws -> SkillCatalogSnapshot {
        let files = try skillFiles(from: directory)
        var result = SkillCatalogSnapshot(skills: [])
        if files.count > maxSkills {
            result.issues.append("Only the first \(maxSkills) skill folders can be loaded.")
        }
        for file in files.prefix(maxSkills) {
            do {
                result.skills.append(try loadSkillFile(at: file, approvedRoot: directory))
            } catch {
                result.issues.append("\(file.deletingLastPathComponent().lastPathComponent): \(error.localizedDescription)")
            }
        }
        return result
    }

    public static func loadSkillFile(at url: URL, approvedRoot: URL) throws -> SkillPack {
        let folder = url.deletingLastPathComponent()
        let id = folder.lastPathComponent
        guard validID(id), url.lastPathComponent == "SKILL.md" else {
            throw SkillPackError.invalid("Use a lowercase folder slug and SKILL.md.")
        }
        let canonicalRoot = approvedRoot.resolvingSymlinksInPath().standardizedFileURL.path
        let canonicalFile = url.resolvingSymlinksInPath().standardizedFileURL.path
        let folderValues = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let fileValues = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard canonicalFile == canonicalRoot + "/" + id + "/SKILL.md",
              folderValues.isDirectory == true, folderValues.isSymbolicLink != true,
              fileValues.isRegularFile == true, fileValues.isSymbolicLink != true else {
            throw SkillPackError.untrustedLocation("Skill folders and files must be regular entries directly inside the skills directory.")
        }
        guard (fileValues.fileSize ?? 0) <= maxFileBytes else { throw SkillPackError.oversized(id) }
        let data = try Data(contentsOf: url)
        guard data.count <= maxFileBytes else { throw SkillPackError.oversized(id) }
        guard let content = String(data: data, encoding: .utf8) else { throw SkillPackError.invalid("SKILL.md must be UTF-8.") }
        let (meta, markdown) = try parse(content)
        guard !markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SkillPackError.invalid("SKILL.md needs review instructions.")
        }
        let globs = (meta["globs"] ?? "*").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !globs.isEmpty, globs.count <= 50, globs.allSatisfy({ $0.count <= 200 }) else {
            throw SkillPackError.invalid("Provide 1–50 comma-separated globs, each at most 200 characters.")
        }
        let enabled = (meta["enabled"] ?? "true").lowercased()
        guard ["true", "false"].contains(enabled) else { throw SkillPackError.invalid("enabled must be true or false.") }
        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let role = SpecialistRole(rawValue: id)
        return SkillPack(
            id: id,
            name: meta["name"] ?? role.displayName,
            description: meta["description"] ?? "User-defined review skill.",
            fileGlobs: globs,
            defaultSeverity: FindingSeverity(rawValue: (meta["severity"] ?? "medium").lowercased()) ?? .medium,
            sourcePath: canonicalFile,
            sha256: sha,
            enabled: enabled == "true",
            trusted: true,
            bodyMarkdown: markdown
        )
    }

    /// Seeds bundled files only once per missing file, preserving edits in the user's library.
    public static func installDefaults(into directory: URL) throws {
        let environment = ProcessInfo.processInfo.environment
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("skills", isDirectory: true),
            environment["ACREV_SKILLS_SOURCE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        ].compactMap { $0 }
        guard let bundled = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else {
            throw SkillPackError.invalid("Bundled skills are missing. Use the packaged app or Makefile test targets.")
        }
        let fm = FileManager.default
        for pack in try loadApprovedSkills(from: bundled) {
            let folder = directory.appendingPathComponent(pack.id, isDirectory: true)
            let file = folder.appendingPathComponent("SKILL.md")
            if !fm.fileExists(atPath: folder.path) {
                try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                try fm.copyItem(at: URL(fileURLWithPath: pack.sourcePath), to: file)
                _ = chmod(file.path, 0o600)
            }
        }
    }

    /// Writes only to a validated folder under the approved root. Source paths supplied by RPC
    /// callers are ignored. Existing files are replaced atomically.
    public static func save(_ pack: SkillPack, into directory: URL) throws -> SkillPack {
        guard validID(pack.id) else { throw SkillPackError.invalid("Use a lowercase folder slug.") }
        let fm = FileManager.default
        let folder = directory.appendingPathComponent(pack.id, isDirectory: true)
        let file = folder.appendingPathComponent("SKILL.md")
        let newFolder = !fm.fileExists(atPath: folder.path)
        if newFolder {
            guard try skillFiles(from: directory).count < maxSkills else { throw SkillPackError.invalid("Skill library is full.") }
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        }
        let folderValues = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let canonicalRoot = directory.resolvingSymlinksInPath().standardizedFileURL.path
        guard folderValues.isDirectory == true, folderValues.isSymbolicLink != true,
              folder.resolvingSymlinksInPath().standardizedFileURL.path == canonicalRoot + "/" + pack.id else {
            throw SkillPackError.untrustedLocation("Invalid skill folder.")
        }
        if fm.fileExists(atPath: file.path) {
            _ = try loadSkillFile(at: file, approvedRoot: directory)
        }
        func oneLine(_ value: String) -> String {
            value.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        }
        let body = pack.bodyMarkdown ?? ""
        let text = """
        ---
        name: \(oneLine(pack.name))
        description: \(oneLine(pack.description))
        globs: \(pack.fileGlobs.map(oneLine).joined(separator: ", "))
        severity: \(pack.defaultSeverity.rawValue)
        enabled: \(pack.enabled)
        ---

        \(body)
        """
        let data = Data(text.utf8)
        guard data.count <= maxFileBytes else { throw SkillPackError.oversized(pack.id) }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SkillPackError.invalid("Add review instructions before saving.")
        }
        _ = try parse(text)
        guard !pack.fileGlobs.isEmpty, pack.fileGlobs.count <= 50,
              pack.fileGlobs.allSatisfy({ !$0.isEmpty && $0.count <= 200 && !$0.contains(",") }) else {
            throw SkillPackError.invalid("Invalid file globs.")
        }
        try data.write(to: file, options: [.atomic])
        _ = chmod(file.path, 0o600)
        return try loadSkillFile(at: file, approvedRoot: directory)
    }

    public static func remove(id: String, from directory: URL) throws {
        guard validID(id) else { throw SkillPackError.invalid("Invalid skill ID.") }
        guard !SpecialistRole.starterRoles.contains(SpecialistRole(rawValue: id)) else {
            throw SkillPackError.invalid("Disable a built-in reviewer instead of deleting it.")
        }
        let file = directory.appendingPathComponent(id, isDirectory: true).appendingPathComponent("SKILL.md")
        _ = try loadSkillFile(at: file, approvedRoot: directory)
        try FileManager.default.removeItem(at: file)
    }

    public static func matches(_ pack: SkillPack, paths: [String]) -> Bool {
        paths.contains { path in
            pack.fileGlobs.contains { pattern in
                matchesGlob(pattern, path: path) ||
                (pattern.hasPrefix("**/") && matchesGlob(String(pattern.dropFirst(3)), path: path))
            }
        }
    }

    /// Linear-time glob matcher (no backtracking regex ReDoS risk).
    public static func matchesGlob(_ pattern: String, path: String) -> Bool {
        let p = Array(pattern), s = Array(path)
        var pi = 0, si = 0, starIdx = -1, matchIdx = 0
        while si < s.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == s[si]) {
                pi += 1; si += 1
            } else if pi < p.count && p[pi] == "*" {
                starIdx = pi; matchIdx = si; pi += 1
            } else if starIdx != -1 {
                pi = starIdx + 1; matchIdx += 1; si = matchIdx
            } else { return false }
        }
        while pi < p.count && p[pi] == "*" { pi += 1 }
        return pi == p.count
    }

    private static func parse(_ text: String) throws -> ([String: String], String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard lines.first == "---" else { return ([:], normalized) }
        guard let end = lines.dropFirst().firstIndex(of: "---") else {
            throw SkillPackError.invalid("Missing closing frontmatter delimiter.")
        }
        let header = lines[1..<end]
        let anchors = header.joined(separator: "\n").filter { $0 == "&" }.count
        guard anchors <= 20 else { throw SkillPackError.tooManyAliases }
        var map: [String: String] = [:]
        for line in header {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, (value.first == "\"" && value.last == "\"") || (value.first == "'" && value.last == "'") {
                value = String(value.dropFirst().dropLast())
            }
            if !key.isEmpty && !value.isEmpty { map[key] = value }
        }
        return (map, lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .newlines))
    }
}
