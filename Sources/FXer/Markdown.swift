import AppKit

/// Rendered Markdown as plain attributed text. No web view: nothing is loaded and nothing runs.
enum Markdown {
    /// Longer ones are shown as source.
    nonisolated static let limit = 300_000

    nonisolated static func parse(_ source: String) -> AttributedString? {
        guard source.utf8.count <= limit else { return nil }
        // Front matter, which many site generators use, is not for reading.
        var body = source
        if source.hasPrefix("---\n"), let end = source.range(of: "\n---\n", range: source.index(source.startIndex, offsetBy: 3)..<source.endIndex) { body = String(source[end.upperBound...]) }
        return try? AttributedString(markdown: body, options: .init(allowsExtendedAttributes: false, interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible))
    }

    /// - Parameter follows: which links can be clicked. Unless told otherwise, only those to the web: others would open files or apps, or lead nowhere.
    static func render(_ source: AttributedString, follows: (URL) -> Bool = { ["http", "https"].contains($0.scheme?.lowercased()) }) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var lastBlock: Int?, lastItem: Int?, tables: [Int: NSTextTable] = [:], wasTable = false, followsTable = false
        for run in source.runs {
            let parts = run.presentationIntent?.components ?? []
            let block = Block(parts)
            let isNew = lastBlock != block.id
            if isNew, result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            var text = String(source[run.range].characters)
            if run.imageURL != nil { text = "🖼 " + (text.isEmpty ? "picture" : text) }
            if block.isRule { text = "\u{00a0}" }
            if block.isCode, text.hasSuffix("\n") { text.removeLast() }

            let style = paragraph(block, tables: &tables)
            // Tables have no room below them of their own.
            if isNew { followsTable = wasTable && block.table == nil; wasTable = block.table != nil }
            if followsTable { style.paragraphSpacingBefore = 14 }
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: style, .foregroundColor: block.isQuote ? Theme.secondary : Theme.text]
            let intent = run.inlinePresentationIntent ?? []
            attributes[.font] = font(block, intent)
            if intent.contains(.code), !block.isCode { attributes[.backgroundColor] = Theme.text.withAlphaComponent(0.07) }
            if intent.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let link = run.link {
                attributes[.foregroundColor] = Theme.blue
                if follows(link) { attributes[.link] = link; attributes[.toolTip] = link.absoluteString }
            }
            if isNew, var marker = block.marker {
                for (written, box) in [("[ ] ", "☐"), ("[x] ", "☑"), ("[X] ", "☑")] where text.hasPrefix(written) {
                    marker = box
                    text = String(text.dropFirst(written.count))
                }
                var plain = attributes
                plain[.link] = nil
                plain[.backgroundColor] = nil
                plain[.foregroundColor] = Theme.secondary
                // A second paragraph of the same item has no marker of its own.
                result.append(NSAttributedString(string: "\t" + (lastItem == block.item ? "" : marker) + "\t", attributes: plain))
                lastItem = block.item
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
            lastBlock = block.id
        }
        return result
    }

    private struct Block {
        var id: Int?
        var heading = 0
        var isCode = false, isQuote = false, isRule = false, isTableHeader = false
        var depth = 0
        var marker: String?
        var item: Int?
        var table: (id: Int, columns: Int)?
        var cell: (row: Int, column: Int)?

        /// The innermost comes first.
        init(_ parts: [PresentationIntent.IntentType]) {
            id = parts.first?.identity
            for (index, part) in parts.enumerated() {
                switch part.kind {
                case .header(let level): heading = level
                case .codeBlock: isCode = true
                case .blockQuote: isQuote = true
                case .thematicBreak: isRule = true
                case .listItem(let ordinal):
                    depth += 1
                    if marker == nil {
                        item = part.identity
                        let isOrdered = parts[index...].dropFirst().first.map { if case .orderedList = $0.kind { true } else { false } } ?? false
                        marker = isOrdered ? "\(ordinal)." : "•"
                    }
                case .table(let columns): table = (part.identity, columns.count)
                case .tableHeaderRow: isTableHeader = true; cell = (0, cell?.column ?? 0)
                case .tableRow(let row): cell = (row, cell?.column ?? 0)
                case .tableCell(let column): cell = (cell?.row ?? 0, column)
                default: break
                }
            }
        }
    }

    private static func font(_ block: Block, _ intent: InlinePresentationIntent) -> NSFont {
        let sizes: [CGFloat] = [13.5, 24, 19, 16, 14.5, 13.5, 13.5]
        let size = sizes[min(block.heading, 6)]
        if block.isCode || intent.contains(.code) { return .monospacedSystemFont(ofSize: block.isCode ? 12 : size - 1.5, weight: block.heading > 0 ? .semibold : .regular) }
        let base = Theme.font(size, block.heading > 0 || block.isTableHeader || intent.contains(.stronglyEmphasized) ? .semibold : .regular)
        return intent.contains(.emphasized) ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
    }

    private static func paragraph(_ block: Block, tables: inout [Int: NSTextTable]) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.paragraphSpacing = block.heading > 0 ? 6 : 10
        if block.heading > 0 { style.paragraphSpacingBefore = block.heading < 3 ? 14 : 10 }
        if block.marker != nil {
            let left = CGFloat(block.depth) * 22
            style.tabStops = [NSTextTab(textAlignment: .right, location: left - 7), NSTextTab(textAlignment: .left, location: left)]
            style.headIndent = left
            style.paragraphSpacing = 4
        }
        func box(_ colour: NSColor?, padding: CGFloat) -> NSTextBlock {
            let made = NSTextBlock()
            made.backgroundColor = colour
            made.setWidth(padding, type: .absoluteValueType, for: .padding)
            made.setContentWidth(100, type: .percentageValueType)
            made.setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
            made.setWidth(12, type: .absoluteValueType, for: .margin, edge: .maxY)
            return made
        }
        if block.isCode {
            style.textBlocks = [box(Theme.text.withAlphaComponent(0.05), padding: 10)]
            style.lineSpacing = 2
            style.paragraphSpacing = 0
        } else if block.isRule {
            let rule = NSTextBlock()
            rule.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
            rule.setBorderColor(Theme.line)
            rule.setContentWidth(100, type: .percentageValueType)
            style.textBlocks = [rule]
        } else if block.isQuote {
            let quote = box(nil, padding: 0)
            quote.setWidth(12, type: .absoluteValueType, for: .padding, edge: .minX)
            quote.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
            quote.setBorderColor(Theme.line)
            style.paragraphSpacing = 0
            style.textBlocks = [quote]
        } else if let place = block.table, let cell = block.cell {
            let table = tables[place.id] ?? {
                let made = NSTextTable()
                made.numberOfColumns = place.columns
                made.collapsesBorders = true
                tables[place.id] = made
                return made
            }()
            let box = NSTextTableBlock(table: table, startingRow: cell.row, rowSpan: 1, startingColumn: cell.column, columnSpan: 1)
            box.setWidth(6, type: .absoluteValueType, for: .padding)
            box.setWidth(1, type: .absoluteValueType, for: .border)
            box.setBorderColor(Theme.line)
            if block.isTableHeader { box.backgroundColor = Theme.text.withAlphaComponent(0.05) }
            style.textBlocks = [box]
            style.paragraphSpacing = 0
        }
        return style
    }
}
