import AppKit
import ReviewOpsIPC
import SwiftUI

/// Native AppKit 4-column virtualized `NSTableView` diff viewer (`old gutter | old code | new gutter | new code`).
/// Uses pre-paired rows with spacer rows so side-by-side scrolling NEVER drifts vertically,
/// resolves semantic token colors dynamically for Light/Dark appearance, visibly highlights
/// BiDi/Trojan Source markers, renders compact read-only finding badges that focus the inspector,
/// and supports clean `Cmd+C` copying without gutters or opposite-pane text.
public struct NativeDiffView: NSViewRepresentable {
    public let diffFile: DiffFile
    public let sideBySide: Bool
    public let onSelectFinding: (String) -> Void

    public init(diffFile: DiffFile, sideBySide: Bool, onSelectFinding: @escaping (String) -> Void) {
        self.diffFile = diffFile
        self.sideBySide = sideBySide
        self.onSelectFinding = onSelectFinding
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onSelectFinding: onSelectFinding)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let table = DiffCopyableTableView()
        table.headerView = nil
        table.usesAlternatingRowBackgroundColors = false
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.selectionHighlightStyle = .regular
        table.allowsMultipleSelection = true
        table.backgroundColor = .textBackgroundColor
        table.copyProvider = { [weak coordinator = context.coordinator] indexes in
            coordinator?.cleanCopyString(for: indexes) ?? ""
        }

        let columns: [(String, CGFloat, CGFloat)] = [
            ("oldGutter", 44, 44),
            ("oldCode", 420, 1200),
            ("newGutter", 44, 44),
            ("newCode", 420, 1200),
        ]
        for (id, minW, maxW) in columns {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.minWidth = minW
            col.maxWidth = maxW
            col.width = id.contains("Gutter") ? minW : 460
            col.resizingMask = id.contains("Gutter") ? [] : .autoresizingMask
            table.addTableColumn(col)
        }

        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        scrollView.documentView = table
        context.coordinator.tableView = table
        context.coordinator.update(file: diffFile, sideBySide: sideBySide)
        return scrollView
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.onSelectFinding = onSelectFinding
        context.coordinator.update(file: diffFile, sideBySide: sideBySide)
    }

    public final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        weak var tableView: NSTableView?
        var onSelectFinding: (String) -> Void
        private var rows: [PairedDiffRow] = []
        private var sideBySide: Bool = true
        private var currentFilePath: String = ""

        init(onSelectFinding: @escaping (String) -> Void) {
            self.onSelectFinding = onSelectFinding
        }

        @MainActor
        func update(file: DiffFile, sideBySide: Bool) {
            let changed = (currentFilePath != file.path) || (self.sideBySide != sideBySide) || (rows.count != file.pairedRows.count)
            self.currentFilePath = file.path
            self.sideBySide = sideBySide
            self.rows = sideBySide ? file.pairedRows : Self.flattenToUnified(file.pairedRows)

            if let table = tableView {
                table.tableColumns[0].isHidden = false
                table.tableColumns[1].isHidden = !sideBySide
                table.tableColumns[2].isHidden = !sideBySide
                if changed {
                    table.reloadData()
                }
            }
        }

        func cleanCopyString(for indexes: IndexSet) -> String {
            indexes.compactMap { idx -> String? in
                guard idx >= 0 && idx < rows.count else { return nil }
                let row = rows[idx]
                if row.newKind == .findingBadge || row.newKind == .hunkHeader { return nil }
                if !row.newText.isEmpty { return row.newText }
                if !row.oldText.isEmpty { return row.oldText }
                return nil
            }.joined(separator: "\n")
        }

        private static func flattenToUnified(_ paired: [PairedDiffRow]) -> [PairedDiffRow] {
            var unified: [PairedDiffRow] = []
            var id = 0
            for row in paired {
                if row.newKind == .hunkHeader || row.newKind == .findingBadge {
                    var copy = row
                    copy.id = id
                    unified.append(copy)
                    id += 1
                    continue
                }
                if row.oldKind == .deletion {
                    unified.append(
                        PairedDiffRow(
                            id: id,
                            oldLineNumber: row.oldLineNumber,
                            newLineNumber: nil,
                            newText: "- " + row.oldText,
                            newKind: .deletion,
                            newTokens: row.oldTokens.map { SyntaxToken(location: $0.location + 2, length: $0.length, kind: $0.kind) },
                            hasBiDiEscape: row.hasBiDiEscape
                        )
                    )
                    id += 1
                }
                if row.newKind == .addition {
                    unified.append(
                        PairedDiffRow(
                            id: id,
                            oldLineNumber: nil,
                            newLineNumber: row.newLineNumber,
                            newText: "+ " + row.newText,
                            newKind: .addition,
                            newTokens: row.newTokens.map { SyntaxToken(location: $0.location + 2, length: $0.length, kind: $0.kind) },
                            hasBiDiEscape: row.hasBiDiEscape
                        )
                    )
                    id += 1
                } else if row.newKind == .context || row.newKind == .minifiedNotice {
                    unified.append(
                        PairedDiffRow(
                            id: id,
                            oldLineNumber: row.oldLineNumber,
                            newLineNumber: row.newLineNumber,
                            newText: "  " + row.newText,
                            newKind: row.newKind,
                            newTokens: row.newTokens.map { SyntaxToken(location: $0.location + 2, length: $0.length, kind: $0.kind) },
                            hasBiDiEscape: row.hasBiDiEscape
                        )
                    )
                    id += 1
                }
            }
            return unified
        }

        public func numberOfRows(in tableView: NSTableView) -> Int {
            rows.count
        }

        public func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            let item = rows[row]
            if item.newKind == .hunkHeader { return 24 }
            if item.newKind == .findingBadge { return 26 }
            return 20
        }

        public func tableViewSelectionDidChange(_ notification: Notification) {
            guard let table = notification.object as? NSTableView else { return }
            let rowIdx = table.selectedRow
            if rowIdx >= 0 && rowIdx < rows.count, let findingID = rows[rowIdx].findingID {
                onSelectFinding(findingID)
            }
        }

        public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let colID = tableColumn?.identifier.rawValue else { return nil }
            let item = rows[row]
            let cellID = NSUserInterfaceItemIdentifier("diffCell_\(colID)")
            let cell: NSTextField
            if let reused = tableView.makeView(withIdentifier: cellID, owner: self) as? NSTextField {
                cell = reused
            } else {
                cell = NSTextField(labelWithString: "")
                cell.identifier = cellID
                cell.lineBreakMode = .byTruncatingTail
                cell.drawsBackground = true
                cell.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
            }

            let isGutter = colID.contains("Gutter")
            let isOld = colID.hasPrefix("old")

            if item.newKind == .hunkHeader {
                cell.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08)
                cell.textColor = .secondaryLabelColor
                cell.stringValue = (colID == "newCode" || (sideBySide && colID == "oldCode")) ? item.newText : ""
                return cell
            }

            if item.newKind == .findingBadge {
                let color: NSColor
                switch item.findingSeverity {
                case .critical: color = .systemRed
                case .high: color = .systemOrange
                case .medium: color = .systemYellow
                default: color = .systemBlue
                }
                cell.backgroundColor = color.withAlphaComponent(0.14)
                cell.textColor = color
                cell.stringValue = (colID == "newCode") ? "  ▸ \(item.findingTitle ?? "")  (Click to inspect)" : ""
                return cell
            }

            if isGutter {
                cell.alignment = .right
                cell.textColor = .tertiaryLabelColor
                cell.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.6)
                if isOld {
                    cell.stringValue = item.oldLineNumber.map { "\($0) " } ?? ""
                } else {
                    cell.stringValue = item.newLineNumber.map { "\($0) " } ?? ""
                }
                return cell
            }

            let kind = isOld ? item.oldKind : item.newKind
            let text = isOld ? item.oldText : item.newText
            let tokens = isOld ? item.oldTokens : item.newTokens

            cell.alignment = .left
            switch kind {
            case .addition:
                cell.backgroundColor = NSColor.systemGreen.withAlphaComponent(0.14)
            case .deletion:
                cell.backgroundColor = NSColor.systemRed.withAlphaComponent(0.14)
            case .minifiedNotice:
                cell.backgroundColor = NSColor.systemYellow.withAlphaComponent(0.12)
            case .spacer:
                cell.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.07)
            default:
                cell.backgroundColor = .textBackgroundColor
            }

            cell.attributedStringValue = Self.renderAttributed(text: text, tokens: tokens, kind: kind)
            return cell
        }

        private static func renderAttributed(text: String, tokens: [SyntaxToken], kind: DiffLineKind) -> NSAttributedString {
            let font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
            let baseColor: NSColor = (kind == .minifiedNotice) ? .secondaryLabelColor : .labelColor
            let attr = NSMutableAttributedString(
                string: text,
                attributes: [.font: font, .foregroundColor: baseColor]
            )
            let maxLen = attr.length
            for token in tokens {
                guard token.location >= 0, token.location + token.length <= maxLen else { continue }
                let range = NSRange(location: token.location, length: token.length)
                let color: NSColor
                switch token.kind {
                case .keyword: color = .systemPink
                case .string: color = .systemRed
                case .comment: color = .secondaryLabelColor
                case .number: color = .systemPurple
                case .type: color = .systemTeal
                case .attribute: color = .systemOrange
                case .warningBiDi:
                    attr.addAttribute(.backgroundColor, value: NSColor.systemRed.withAlphaComponent(0.35), range: range)
                    color = .white
                case .plain: color = baseColor
                }
                attr.addAttribute(.foregroundColor, value: color, range: range)
            }
            return attr
        }
    }
}

final class DiffCopyableTableView: NSTableView {
    var copyProvider: ((IndexSet) -> String)?

    @objc func copy(_ sender: Any?) {
        guard !selectedRowIndexes.isEmpty, let text = copyProvider?(selectedRowIndexes), !text.isEmpty else {
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) {
            return !selectedRowIndexes.isEmpty
        }
        return super.validateUserInterfaceItem(item)
    }
}
