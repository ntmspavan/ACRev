import Foundation
import ACRevIPC

/// Pure-Swift diff parser, 4-column side-by-side row builder (with spacer rows for zero
/// vertical drift), intraline diff detector, semantic tokenizer, 200 KB minified-line guard,
/// and BiDi / Trojan Source invisible character escaper.
public enum DiffEngine {
    public static let maxLineBytes = 200_000

    private static let biDiScalars: [Unicode.Scalar: String] = [
        Unicode.Scalar(0x202A)!: "[LRE]",
        Unicode.Scalar(0x202B)!: "[RLE]",
        Unicode.Scalar(0x202C)!: "[PDF]",
        Unicode.Scalar(0x202D)!: "[LRO]",
        Unicode.Scalar(0x202E)!: "[RLO]",
        Unicode.Scalar(0x2066)!: "[LRI]",
        Unicode.Scalar(0x2067)!: "[RLI]",
        Unicode.Scalar(0x2068)!: "[FSI]",
        Unicode.Scalar(0x2069)!: "[PDI]",
        Unicode.Scalar(0x200B)!: "[ZWSP]",
        Unicode.Scalar(0x200C)!: "[ZWNJ]",
        Unicode.Scalar(0x200D)!: "[ZWJ]",
        Unicode.Scalar(0xFEFF)!: "[BOM]",
    ]

    public static func escapeDangerousUnicode(_ input: String) -> (text: String, found: Bool) {
        var found = false
        var out = String()
        out.reserveCapacity(input.count)
        for scalar in input.unicodeScalars {
            if let marker = biDiScalars[scalar] {
                found = true
                out.append(marker)
            } else if scalar.value >= 0xE0000 && scalar.value <= 0xE007F {
                // Invisible Unicode tag characters used in prompt injection
                found = true
                out.append(String(format: "[TAG:%X]", scalar.value))
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return (out, found)
    }

    public static func parseUnifiedDiff(_ unifiedDiff: String, findings: [Finding] = []) -> [DiffFile] {
        let lines = unifiedDiff.components(separatedBy: "\n")
        var files: [DiffFile] = []

        var currentPath: String?
        var currentOldPath: String?
        var currentHunks: [DiffHunk] = []
        var activeHunkHeader: String?
        var activeHunkOldStart = 0
        var activeHunkOldCount = 0
        var activeHunkNewStart = 0
        var activeHunkNewCount = 0
        var activeHunkLines: [DiffLine] = []
        var oldLineCursor = 0
        var newLineCursor = 0
        var additions = 0
        var deletions = 0
        var isMinified = false
        var hasBiDi = false

        func flushHunk() {
            if let header = activeHunkHeader {
                currentHunks.append(
                    DiffHunk(
                        header: header,
                        oldStart: activeHunkOldStart,
                        oldCount: activeHunkOldCount,
                        newStart: activeHunkNewStart,
                        newCount: activeHunkNewCount,
                        lines: activeHunkLines
                    )
                )
            }
            activeHunkHeader = nil
            activeHunkLines = []
        }

        func flushFile() {
            flushHunk()
            if let path = currentPath {
                let lang = detectLanguage(from: path)
                let fileFindings = findings.filter { $0.filePath == path }
                let paired = buildPairedRows(hunks: currentHunks, findings: fileFindings)
                files.append(
                    DiffFile(
                        path: path,
                        oldPath: currentOldPath,
                        language: lang,
                        additions: additions,
                        deletions: deletions,
                        isMinified: isMinified,
                        hasBiDiChars: hasBiDi,
                        hunks: currentHunks,
                        pairedRows: paired
                    )
                )
            }
            currentPath = nil
            currentOldPath = nil
            currentHunks = []
            additions = 0
            deletions = 0
            isMinified = false
            hasBiDi = false
        }

        for rawLine in lines {
            if rawLine.hasPrefix("diff --git ") {
                flushFile()
                let parts = rawLine.split(separator: " ")
                if parts.count >= 4 {
                    currentOldPath = String(parts[2]).replacingOccurrences(of: "a/", with: "", options: .anchored)
                    currentPath = String(parts[3]).replacingOccurrences(of: "b/", with: "", options: .anchored)
                }
                continue
            }
            if rawLine.hasPrefix("--- a/") {
                currentOldPath = String(rawLine.dropFirst(6))
                continue
            }
            if rawLine.hasPrefix("+++ b/") {
                currentPath = String(rawLine.dropFirst(6))
                continue
            }
            if rawLine.hasPrefix("@@ ") {
                flushHunk()
                activeHunkHeader = rawLine
                let parsed = parseHunkHeader(rawLine)
                activeHunkOldStart = parsed.oldStart
                activeHunkOldCount = parsed.oldCount
                activeHunkNewStart = parsed.newStart
                activeHunkNewCount = parsed.newCount
                oldLineCursor = parsed.oldStart
                newLineCursor = parsed.newStart
                continue
            }
            guard activeHunkHeader != nil else { continue }
            if rawLine.hasPrefix("\\ No newline") { continue }

            if rawLine.utf8.count > maxLineBytes {
                isMinified = true
                let preview = "Line exceeds \(maxLineBytes / 1000) KB guard (minified/generated content collapsed)."
                activeHunkLines.append(
                    DiffLine(
                        kind: .minifiedNotice,
                        oldLineNumber: oldLineCursor,
                        newLineNumber: newLineCursor,
                        text: preview
                    )
                )
                oldLineCursor += 1
                newLineCursor += 1
                continue
            }

            let lang = detectLanguage(from: currentPath ?? "")
            if rawLine.hasPrefix("+") {
                let rawContent = String(rawLine.dropFirst())
                let (safe, foundBiDi) = escapeDangerousUnicode(rawContent)
                if foundBiDi { hasBiDi = true }
                additions += 1
                activeHunkLines.append(
                    DiffLine(
                        kind: .addition,
                        oldLineNumber: nil,
                        newLineNumber: newLineCursor,
                        text: safe,
                        tokens: tokenize(safe, language: lang),
                        hasBiDiEscape: foundBiDi
                    )
                )
                newLineCursor += 1
            } else if rawLine.hasPrefix("-") {
                let rawContent = String(rawLine.dropFirst())
                let (safe, foundBiDi) = escapeDangerousUnicode(rawContent)
                if foundBiDi { hasBiDi = true }
                deletions += 1
                activeHunkLines.append(
                    DiffLine(
                        kind: .deletion,
                        oldLineNumber: oldLineCursor,
                        newLineNumber: nil,
                        text: safe,
                        tokens: tokenize(safe, language: lang),
                        hasBiDiEscape: foundBiDi
                    )
                )
                oldLineCursor += 1
            } else if rawLine.hasPrefix(" ") {
                let rawContent = String(rawLine.dropFirst())
                let (safe, foundBiDi) = escapeDangerousUnicode(rawContent)
                if foundBiDi { hasBiDi = true }
                activeHunkLines.append(
                    DiffLine(
                        kind: .context,
                        oldLineNumber: oldLineCursor,
                        newLineNumber: newLineCursor,
                        text: safe,
                        tokens: tokenize(safe, language: lang),
                        hasBiDiEscape: foundBiDi
                    )
                )
                oldLineCursor += 1
                newLineCursor += 1
            }
        }
        flushFile()
        return files
    }

    /// Builds synchronized 4-column rows (`old | new`) with spacer rows so the single `NSTableView`
    /// never suffers dual-scroll vertical drift.
    public static func buildPairedRows(hunks: [DiffHunk], findings: [Finding]) -> [PairedDiffRow] {
        var rows: [PairedDiffRow] = []
        var nextID = 0
        let findingsByLine = Dictionary(grouping: findings, by: { $0.lineNumber })

        func appendFindingBadges(forNewLine lineNo: Int?) {
            guard let lineNo, let matched = findingsByLine[lineNo] else { return }
            for finding in matched {
                rows.append(
                    PairedDiffRow(
                        id: nextID,
                        oldKind: .findingBadge,
                        newKind: .findingBadge,
                        findingID: finding.id,
                        findingSeverity: finding.severity,
                        findingTitle: "[\(finding.severity.displayName.uppercased())] \(finding.title)"
                    )
                )
                nextID += 1
            }
        }

        for hunk in hunks {
            rows.append(
                PairedDiffRow(
                    id: nextID,
                    oldText: hunk.header,
                    oldKind: .hunkHeader,
                    newText: hunk.header,
                    newKind: .hunkHeader
                )
            )
            nextID += 1

            var i = 0
            let lines = hunk.lines
            while i < lines.count {
                let line = lines[i]
                if line.kind == .deletion {
                    var delBatch: [DiffLine] = []
                    while i < lines.count && lines[i].kind == .deletion {
                        delBatch.append(lines[i])
                        i += 1
                    }
                    var addBatch: [DiffLine] = []
                    while i < lines.count && lines[i].kind == .addition {
                        addBatch.append(lines[i])
                        i += 1
                    }
                    let count = max(delBatch.count, addBatch.count)
                    for idx in 0..<count {
                        let d = idx < delBatch.count ? delBatch[idx] : nil
                        let a = idx < addBatch.count ? addBatch[idx] : nil
                        var dIntra: [IntRange] = []
                        var aIntra: [IntRange] = []
                        if let dText = d?.text, let aText = a?.text {
                            let pair = computeIntralineDiff(old: dText, new: aText)
                            dIntra = pair.old
                            aIntra = pair.new
                        }
                        rows.append(
                            PairedDiffRow(
                                id: nextID,
                                oldLineNumber: d?.oldLineNumber,
                                oldText: d?.text ?? "",
                                oldKind: d?.kind ?? .spacer,
                                oldTokens: d?.tokens ?? [],
                                oldIntraline: dIntra,
                                newLineNumber: a?.newLineNumber,
                                newText: a?.text ?? "",
                                newKind: a?.kind ?? .spacer,
                                newTokens: a?.tokens ?? [],
                                newIntraline: aIntra,
                                hasBiDiEscape: (d?.hasBiDiEscape ?? false) || (a?.hasBiDiEscape ?? false)
                            )
                        )
                        nextID += 1
                        appendFindingBadges(forNewLine: a?.newLineNumber)
                    }
                } else if line.kind == .addition {
                    rows.append(
                        PairedDiffRow(
                            id: nextID,
                            oldLineNumber: nil,
                            oldText: "",
                            oldKind: .spacer,
                            newLineNumber: line.newLineNumber,
                            newText: line.text,
                            newKind: .addition,
                            newTokens: line.tokens,
                            hasBiDiEscape: line.hasBiDiEscape
                        )
                    )
                    nextID += 1
                    appendFindingBadges(forNewLine: line.newLineNumber)
                    i += 1
                } else {
                    rows.append(
                        PairedDiffRow(
                            id: nextID,
                            oldLineNumber: line.oldLineNumber,
                            oldText: line.text,
                            oldKind: line.kind,
                            oldTokens: line.tokens,
                            newLineNumber: line.newLineNumber,
                            newText: line.text,
                            newKind: line.kind,
                            newTokens: line.tokens,
                            hasBiDiEscape: line.hasBiDiEscape
                        )
                    )
                    nextID += 1
                    appendFindingBadges(forNewLine: line.newLineNumber)
                    i += 1
                }
            }
        }
        return rows
    }

    public static func detectLanguage(from path: String) -> String {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "swift": return "swift"
        case "go": return "go"
        case "ts", "tsx": return "typescript"
        case "js", "jsx": return "javascript"
        case "py": return "python"
        case "rs": return "rust"
        case "sql": return "sql"
        case "yaml", "yml": return "yaml"
        case "json": return "json"
        case "md": return "markdown"
        case "sh", "zsh": return "shell"
        default: return "text"
        }
    }

    public static func tokenize(_ line: String, language: String) -> [SyntaxToken] {
        var tokens: [SyntaxToken] = []
        let ns = line as NSString
        let fullLen = ns.length
        if fullLen == 0 { return [] }

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix("--") {
            return [SyntaxToken(location: 0, length: fullLen, kind: .comment)]
        }

        let keywords = Set([
            "func", "let", "var", "struct", "class", "actor", "enum", "protocol", "import", "return",
            "guard", "if", "else", "switch", "case", "for", "while", "async", "await", "try", "throws",
            "catch", "public", "private", "internal", "static", "final", "defer", "do", "true", "false",
            "nil", "def", "from", "const", "export", "function", "SELECT", "FROM", "WHERE", "INSERT",
            "UPDATE", "DELETE", "package", "type", "fn", "pub", "impl",
        ])

        var idx = 0
        while idx < fullLen {
            let ch = ns.character(at: idx)
            if ch == 0x22 {  // double-quoted string
                let start = idx
                idx += 1
                while idx < fullLen {
                    let c = ns.character(at: idx)
                    if c == 0x5C { idx += 2; continue }
                    idx += 1
                    if c == 0x22 { break }
                }
                tokens.append(SyntaxToken(location: start, length: min(idx, fullLen) - start, kind: .string))
                continue
            }
            if ch == 0x40 {  // @attribute
                let start = idx
                idx += 1
                while idx < fullLen && isIdentChar(ns.character(at: idx)) { idx += 1 }
                if idx - start > 1 {
                    tokens.append(SyntaxToken(location: start, length: idx - start, kind: .attribute))
                }
                continue
            }
            if ch == 0x5B && ns.substring(from: idx).hasPrefix("[RLO]") {
                tokens.append(SyntaxToken(location: idx, length: 5, kind: .warningBiDi))
                idx += 5
                continue
            }
            if ch >= 0x30 && ch <= 0x39 {  // digit
                let start = idx
                while idx < fullLen && ((ns.character(at: idx) >= 0x30 && ns.character(at: idx) <= 0x39) || ns.character(at: idx) == 0x2E) {
                    idx += 1
                }
                tokens.append(SyntaxToken(location: start, length: idx - start, kind: .number))
                continue
            }
            if isIdentStart(ch) {
                let start = idx
                idx += 1
                while idx < fullLen && isIdentChar(ns.character(at: idx)) { idx += 1 }
                let word = ns.substring(with: NSRange(location: start, length: idx - start))
                if keywords.contains(word) {
                    tokens.append(SyntaxToken(location: start, length: idx - start, kind: .keyword))
                } else if let first = word.unicodeScalars.first, CharacterSet.uppercaseLetters.contains(first), word.count > 1 {
                    tokens.append(SyntaxToken(location: start, length: idx - start, kind: .type))
                }
                continue
            }
            idx += 1
        }
        return tokens
    }

    private static func isIdentStart(_ c: unichar) -> Bool {
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
    }

    private static func isIdentChar(_ c: unichar) -> Bool {
        isIdentStart(c) || (c >= 0x30 && c <= 0x39)
    }

    private static func computeIntralineDiff(old: String, new: String) -> (old: [IntRange], new: [IntRange]) {
        let oldUnits = Array(old.utf16)
        let newUnits = Array(new.utf16)
        var prefix = 0
        let minLen = min(oldUnits.count, newUnits.count)
        while prefix < minLen && oldUnits[prefix] == newUnits[prefix] {
            prefix += 1
        }
        var oldEnd = oldUnits.count
        var newEnd = newUnits.count
        while oldEnd > prefix && newEnd > prefix && oldUnits[oldEnd - 1] == newUnits[newEnd - 1] {
            oldEnd -= 1
            newEnd -= 1
        }
        let oldRange = oldEnd > prefix ? [IntRange(location: prefix, length: oldEnd - prefix)] : []
        let newRange = newEnd > prefix ? [IntRange(location: prefix, length: newEnd - prefix)] : []
        return (oldRange, newRange)
    }

    private static func parseHunkHeader(_ header: String) -> (oldStart: Int, oldCount: Int, newStart: Int, newCount: Int) {
        let pattern = #"@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
            let match = regex.firstMatch(in: header, range: NSRange(header.startIndex..., in: header))
        else {
            return (1, 0, 1, 0)
        }
        func intGroup(_ i: Int, fallback: Int = 1) -> Int {
            let r = match.range(at: i)
            guard r.location != NSNotFound, let swiftRange = Range(r, in: header) else { return fallback }
            return Int(header[swiftRange]) ?? fallback
        }
        return (intGroup(1), intGroup(2), intGroup(3), intGroup(4))
    }

    // MARK: - Large-Diff Noise Filtering & File/Hunk Chunking

    public struct DiffChunk: Sendable {
        public let index: Int
        public let total: Int
        public let rawDiff: String
        public let filePaths: [String]
    }

    public struct DiffChunkPlan: Sendable {
        public let chunks: [DiffChunk]
        public let skippedGeneratedFiles: [String]
        public let omittedFiles: [String]

        public var summaryNote: String? {
            var parts: [String] = []
            if chunks.count > 1 {
                parts.append("Large diff reviewed across \(chunks.count) chunks")
            }
            if !skippedGeneratedFiles.isEmpty {
                parts.append("\(skippedGeneratedFiles.count) lock/generated file(s) skipped")
            }
            if !omittedFiles.isEmpty {
                parts.append("\(omittedFiles.count) lower-priority file(s) omitted beyond chunk budget")
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }
    }

    private static let generatedBasenames: Set<String> = [
        "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "cargo.lock",
        "podfile.lock", "package.resolved", "go.sum", "poetry.lock",
        "composer.lock", "gemfile.lock", "flake.lock", "uv.lock",
    ]

    public static func isLowSignalGeneratedFile(path: String) -> Bool {
        let lower = path.lowercased()
        let base = URL(fileURLWithPath: lower).lastPathComponent
        if generatedBasenames.contains(base) { return true }
        if lower.hasPrefix("vendor/") || lower.contains("/vendor/")
            || lower.hasPrefix("node_modules/") || lower.contains("/node_modules/")
            || lower.hasPrefix("dist/") || lower.contains("/dist/")
        {
            return true
        }
        let generatedSuffixes = [".min.js", ".min.css", ".map", ".pb.go", ".pb.swift", ".snap", ".svg"]
        if generatedSuffixes.contains(where: { lower.hasSuffix($0) }) { return true }
        if lower.contains(".generated.") || lower.contains("_generated.") { return true }
        return false
    }

    /// Lower score = reviewed earlier when a PR spans multiple chunks.
    public static func filePriority(path: String) -> Int {
        let lower = path.lowercased()
        let highRisk = ["auth", "security", "oauth", "rbac", "token", "secret", "payment", "billing", "refund", "ledger", "migration", ".sql", "k8s", "helm", "deploy", "router", "api", "handler", "concurrency", "lock", "mutex", "worker", "queue"]
        if highRisk.contains(where: { lower.contains($0) }) { return 0 }
        let lowRisk = ["test", "spec", "fixture", "mock", "docs/", ".md", "readme", "changelog"]
        if lowRisk.contains(where: { lower.contains($0) }) { return 2 }
        return 1
    }

    /// Filters lock/generated noise, prioritizes high-risk code files, and splits large diffs cleanly
    /// on `diff --git` file boundaries (or `@@` hunk boundaries for giant single-file diffs).
    public static func planReviewChunks(
        rawDiff: String,
        maxChunkChars: Int = 24_000,
        maxChunks: Int = 4
    ) -> DiffChunkPlan {
        let effectiveMaxChars = max(2_000, maxChunkChars)
        let effectiveMaxChunks = max(1, maxChunks)
        let sections = splitByFileSections(rawDiff)

        // Fallback for non-standard raw diffs without `diff --git` headers
        guard !sections.isEmpty else {
            let trimmed = String(rawDiff.prefix(effectiveMaxChars))
            return DiffChunkPlan(
                chunks: [DiffChunk(index: 0, total: 1, rawDiff: trimmed, filePaths: [])],
                skippedGeneratedFiles: [],
                omittedFiles: []
            )
        }

        var kept: [(path: String, text: String, order: Int)] = []
        var skipped: [String] = []
        for (i, sec) in sections.enumerated() {
            if isLowSignalGeneratedFile(path: sec.path) {
                skipped.append(sec.path)
            } else {
                kept.append((sec.path, sec.text, i))
            }
        }
        // If a PR only touched lock/generated files, keep them so the review still executes.
        if kept.isEmpty {
            kept = sections.enumerated().map { ($0.element.path, $0.element.text, $0.offset) }
            skipped = []
        }

        // Prioritize high-risk code files first, preserving original order within each tier.
        kept.sort { lhs, rhs in
            let lp = filePriority(path: lhs.path)
            let rp = filePriority(path: rhs.path)
            if lp != rp { return lp < rp }
            return lhs.order < rhs.order
        }

        // Expand any single file exceeding `effectiveMaxChars` along `@@ ` hunk boundaries.
        var units: [(path: String, text: String)] = []
        for item in kept {
            if item.text.count <= effectiveMaxChars {
                units.append((item.path, item.text))
            } else {
                for slice in splitOversizedFileSection(item.text, maxChars: effectiveMaxChars) {
                    units.append((item.path, slice))
                }
            }
        }

        var rawChunks: [(text: String, paths: [String])] = []
        var currentText = ""
        var currentPaths: [String] = []
        var omitted: [String] = []

        for unit in units {
            if !currentText.isEmpty && currentText.count + unit.text.count > effectiveMaxChars {
                rawChunks.append((currentText, currentPaths))
                currentText = ""
                currentPaths = []
            }
            if rawChunks.count >= effectiveMaxChunks {
                if !omitted.contains(unit.path) { omitted.append(unit.path) }
                continue
            }
            currentText += unit.text
            if !currentPaths.contains(unit.path) { currentPaths.append(unit.path) }
        }
        if !currentText.isEmpty && rawChunks.count < effectiveMaxChunks {
            rawChunks.append((currentText, currentPaths))
        }

        let total = max(1, rawChunks.count)
        let chunks = rawChunks.enumerated().map { idx, item in
            DiffChunk(index: idx, total: total, rawDiff: item.text, filePaths: item.paths)
        }
        return DiffChunkPlan(chunks: chunks, skippedGeneratedFiles: skipped, omittedFiles: omitted)
    }

    private static func splitByFileSections(_ rawDiff: String) -> [(path: String, text: String)] {
        let lines = rawDiff.components(separatedBy: "\n")
        var sections: [(path: String, text: String)] = []
        var currentPath: String?
        var currentLines: [String] = []

        func flush() {
            if let path = currentPath, !currentLines.isEmpty {
                sections.append((path, currentLines.joined(separator: "\n") + "\n"))
            }
            currentPath = nil
            currentLines = []
        }

        for line in lines {
            if line.hasPrefix("diff --git ") {
                flush()
                let parts = line.split(separator: " ")
                if parts.count >= 4 {
                    let bPart = String(parts[3])
                    currentPath = bPart.hasPrefix("b/") ? String(bPart.dropFirst(2)) : bPart
                } else {
                    currentPath = "unknown"
                }
                currentLines = [line]
            } else if currentPath != nil {
                if line.hasPrefix("+++ b/") {
                    currentPath = String(line.dropFirst(6))
                }
                currentLines.append(line)
            }
        }
        flush()
        return sections
    }

    private static func splitOversizedFileSection(_ section: String, maxChars: Int) -> [String] {
        let lines = section.components(separatedBy: "\n")
        var headerLines: [String] = []
        var hunks: [[String]] = []
        var currentHunk: [String] = []
        var inHunks = false

        for line in lines {
            if line.hasPrefix("@@ ") {
                inHunks = true
                if !currentHunk.isEmpty { hunks.append(currentHunk) }
                currentHunk = [line]
            } else if inHunks {
                currentHunk.append(line)
            } else {
                headerLines.append(line)
            }
        }
        if !currentHunk.isEmpty { hunks.append(currentHunk) }
        guard !hunks.isEmpty else {
            return [String(section.prefix(maxChars))]
        }

        let header = headerLines.joined(separator: "\n") + "\n"
        var out: [String] = []
        var buf = header
        for hunk in hunks {
            let hunkText = hunk.joined(separator: "\n") + "\n"
            if buf.count > header.count && buf.count + hunkText.count > maxChars {
                out.append(buf)
                buf = header
            }
            if header.count + hunkText.count > maxChars {
                let budget = max(500, maxChars - header.count)
                out.append(header + String(hunkText.prefix(budget)) + "\n")
            } else {
                buf += hunkText
            }
        }
        if buf.count > header.count {
            out.append(buf)
        }
        return out.isEmpty ? [String(section.prefix(maxChars))] : out
    }
}
