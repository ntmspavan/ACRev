import CryptoKit
import Foundation
import ACRevIPC

/// Deterministic finding deduplication, evidence verification, outbound PR comment sanitization,
/// and secret/canary leakage scanning.
public enum OutboundSanitizer {
    private static let secretPatterns: [NSRegularExpression] = {
        let raw = [
            #"ghp_[A-Za-z0-9]{20,}"#,
            #"github_pat_[A-Za-z0-9_]{20,}"#,
            #"glpat-[A-Za-z0-9\-_]{16,}"#,
            #"sk-[A-Za-z0-9\-_]{20,}"#,
            #"AKIA[0-9A-Z]{16}"#,
            #"-----BEGIN [A-Z ]*PRIVATE KEY-----"#,
            #"CANARY_SECRET[A-Za-z0-9_\-]*"#,
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0) }
    }()

    public static func idempotencyMarker(repoID: String, prNumber: Int, headSHA: String, findingID: String) -> String {
        let input = "\(repoID)|\(prNumber)|\(headSHA)|\(findingID)"
        let digest = SHA256.hash(data: Data(input.utf8))
        let hex = digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        return "<!-- reviewops:idem:\(hex) -->"
    }

    public static func containsSecret(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return secretPatterns.contains { $0.firstMatch(in: text, range: range) != nil }
    }

    public static func redactSecrets(_ text: String) -> String {
        var result = text
        for regex in secretPatterns {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "[REDACTED_SECRET]")
        }
        return result
    }

    /// Sanitizes an outbound PR/MR comment before publication:
    /// 1. Strips ` ```suggestion ` blocks (prevents one-click backdoor commits in unattended mode).
    /// 2. Strips external markdown images `![](https://...)` (prevents tracking/exfil pixels).
    /// 3. Strips raw HTML tags (`<script>`, `<img>`, `<iframe>`, etc.) while keeping the ACRev marker.
    /// 4. Neutralizes `@team` / `@everyone` / `@username` mention spam.
    /// 5. Redacts any detected secrets or canary values.
    public static func sanitizeOutboundComment(_ raw: String, idempotencyMarker: String? = nil) -> (body: String, blockedSecret: Bool) {
        var text = raw
        let hadSecret = containsSecret(text)
        if hadSecret {
            text = redactSecrets(text)
        }

        // Strip ```suggestion ... ``` blocks
        if let suggestionRegex = try? NSRegularExpression(pattern: #"```suggestion[\s\S]*?```"#, options: [.caseInsensitive]) {
            let range = NSRange(text.startIndex..., in: text)
            text = suggestionRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "_[suggestion block removed for safety]_")
        }

        // Strip markdown images ![alt](url)
        if let imgRegex = try? NSRegularExpression(pattern: #"!\[[^\]]*\]\([^\)]+\)"#) {
            let range = NSRange(text.startIndex..., in: text)
            text = imgRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "_[image removed]_")
        }

        // Strip HTML tags
        if let htmlRegex = try? NSRegularExpression(pattern: #"<[^>]+>"#) {
            let range = NSRange(text.startIndex..., in: text)
            text = htmlRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        }

        // Neutralize @mentions (prefix with zero-width break or inline code style)
        if let mentionRegex = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])@([A-Za-z0-9][A-Za-z0-9_\-/]*)"#) {
            let range = NSRange(text.startIndex..., in: text)
            text = mentionRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "`@$1`")
        }

        // Escape BiDi / invisible Unicode characters
        text = DiffEngine.escapeDangerousUnicode(text).text

        if let marker = idempotencyMarker, !marker.isEmpty {
            text += "\n\n\(marker)"
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), hadSecret)
    }

    public static func deduplicateFindings(_ findings: [Finding]) -> [Finding] {
        var bestByFingerprint: [String: Finding] = [:]
        for finding in findings {
            let key = finding.fingerprint.isEmpty
                ? "\(finding.filePath):\(finding.lineNumber):\(finding.title.lowercased())"
                : finding.fingerprint
            if let existing = bestByFingerprint[key] {
                if finding.severity > existing.severity
                    || (finding.severity == existing.severity && finding.confidence > existing.confidence)
                {
                    bestByFingerprint[key] = finding
                }
            } else {
                bestByFingerprint[key] = finding
            }
        }
        return rankFindings(Array(bestByFingerprint.values))
    }

    /// Strict Severity -> Confidence -> File/Line ranking so high-signal findings
    /// always appear before low-confidence nits.
    public static func rankFindings(_ findings: [Finding]) -> [Finding] {
        findings.sorted { lhs, rhs in
            if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
            if abs(lhs.confidence - rhs.confidence) > 0.0001 { return lhs.confidence > rhs.confidence }
            if lhs.filePath != rhs.filePath { return lhs.filePath < rhs.filePath }
            if lhs.lineNumber != rhs.lineNumber { return lhs.lineNumber < rhs.lineNumber }
            return lhs.role.rawValue < rhs.role.rawValue
        }
    }

    /// Identifies other specialists that flagged the same file within `lineWindow` lines
    /// so human reviewers can compare corroborating or competing recommendations side by side.
    public static func overlappingSpecialists(
        for finding: Finding,
        in allFindings: [Finding],
        lineWindow: Int = 3
    ) -> [SpecialistRole] {
        var roles: Set<SpecialistRole> = []
        for other in allFindings where other.id != finding.id && other.status != .dismissed {
            guard other.role != finding.role,
                  other.filePath == finding.filePath,
                  abs(other.lineNumber - finding.lineNumber) <= lineWindow else { continue }
            roles.insert(other.role)
        }
        return roles.sorted { $0.rawValue < $1.rawValue }
    }

    public static func verifyEvidence(_ finding: Finding, against diffFiles: [DiffFile]) -> Bool {
        guard let file = diffFiles.first(where: { $0.path == finding.filePath }) else {
            return false
        }
        let targetLine = finding.lineNumber
        for hunk in file.hunks {
            for line in hunk.lines {
                if line.newLineNumber == targetLine || line.oldLineNumber == targetLine {
                    return true
                }
            }
        }
        return false
    }
}
