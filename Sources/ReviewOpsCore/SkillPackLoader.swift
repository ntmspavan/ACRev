import CryptoKit
import Foundation
import ReviewOpsIPC

public enum SkillPackError: Error, LocalizedError, Sendable {
    case oversized(String)
    case untrustedLocation(String)
    case tooManyAliases

    public var errorDescription: String? {
        switch self {
        case .oversized(let msg): "Skill pack exceeds safety size limit: \(msg)"
        case .untrustedLocation(let msg): "Refused skill pack outside approved directory: \(msg)"
        case .tooManyAliases: "Skill pack rejected due to YAML alias/anchor bomb protection."
        }
    }
}

/// Loads data-only Markdown/YAML `SKILL.md` packs strictly from user-approved local directories.
/// Never auto-loads skills from untrusted PR head worktrees.
public enum SkillPackLoader {
    public static let maxFileBytes = 64 * 1024  // 64 KB cap prevents prompt stuffing / DoS

    public static func loadApprovedSkills(from directory: URL, worktreeRoot: URL? = nil) throws -> [SkillPack] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: directory.path) else { return [] }
        let canonicalDir = directory.resolvingSymlinksInPath().path

        if let wt = worktreeRoot {
            let canonicalWT = wt.resolvingSymlinksInPath().path
            if canonicalDir == canonicalWT || canonicalDir.hasPrefix(canonicalWT + "/") {
                throw SkillPackError.untrustedLocation("Skills may never be auto-loaded from an untrusted PR worktree.")
            }
        }

        let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
        var packs: [SkillPack] = []
        while let fileURL = enumerator?.nextObject() as? URL {
            guard fileURL.lastPathComponent == "SKILL.md" else { continue }
            let pack = try loadSkillFile(at: fileURL, approvedRoot: directory)
            packs.append(pack)
        }
        return packs.sorted { $0.name < $1.name }
    }

    public static func loadSkillFile(at url: URL, approvedRoot: URL) throws -> SkillPack {
        let canonicalRoot = approvedRoot.resolvingSymlinksInPath().path
        let canonicalFile = url.resolvingSymlinksInPath().path
        guard canonicalFile.hasPrefix(canonicalRoot + "/") else {
            throw SkillPackError.untrustedLocation("\(url.path) resolves outside \(approvedRoot.path)")
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: canonicalFile)
        if let size = (attrs[.size] as? NSNumber)?.intValue, size > maxFileBytes {
            throw SkillPackError.oversized("\(url.lastPathComponent) is \(size) bytes (limit \(maxFileBytes))")
        }

        let data = try Data(contentsOf: URL(fileURLWithPath: canonicalFile))
        let content = String(decoding: data, as: UTF8.self)

        // Simple YAML anchor/alias bomb guard (&anchor / *alias flood)
        let aliasCount = content.components(separatedBy: "&").count - 1 + content.components(separatedBy: "*").count - 1
        if content.hasPrefix("---") && aliasCount > 20 {
            throw SkillPackError.tooManyAliases
        }

        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let meta = parseFrontmatter(content)

        let id = url.deletingLastPathComponent().lastPathComponent
        return SkillPack(
            id: id,
            name: meta["name"] ?? id.replacingOccurrences(of: "-", with: " ").capitalized,
            description: meta["description"] ?? "Local data-only review skill pack.",
            fileGlobs: (meta["globs"] ?? "*").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) },
            defaultSeverity: FindingSeverity(rawValue: (meta["severity"] ?? "medium").lowercased()) ?? .medium,
            sourcePath: canonicalFile,
            sha256: sha,
            enabled: true,
            trusted: true
        )
    }

    /// Linear-time glob matcher (no backtracking regex ReDoS risk).
    public static func matchesGlob(_ pattern: String, path: String) -> Bool {
        let p = Array(pattern)
        let s = Array(path)
        var pi = 0
        var si = 0
        var starIdx = -1
        var matchIdx = 0

        while si < s.count {
            if pi < p.count && (p[pi] == "?" || p[pi] == s[si]) {
                pi += 1
                si += 1
            } else if pi < p.count && p[pi] == "*" {
                starIdx = pi
                matchIdx = si
                pi += 1
            } else if starIdx != -1 {
                pi = starIdx + 1
                matchIdx += 1
                si = matchIdx
            } else {
                return false
            }
        }
        while pi < p.count && p[pi] == "*" {
            pi += 1
        }
        return pi == p.count
    }

    private static func parseFrontmatter(_ text: String) -> [String: String] {
        guard text.hasPrefix("---") else { return [:] }
        let parts = text.components(separatedBy: "---")
        guard parts.count >= 3 else { return [:] }
        var map: [String: String] = [:]
        for line in parts[1].split(separator: "\n") {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            if !key.isEmpty && !val.isEmpty {
                map[key] = val
            }
        }
        return map
    }
}
