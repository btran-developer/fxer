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

    /// How tables look: a grid that copes with any README, or lines between rows with columns as wide as they need.
    enum Look { case document, manual }

    /// - Parameter follows: which links can be clicked. Unless told otherwise, only those to the web: others would open files or apps, or lead nowhere.
    static func render(_ source: AttributedString, look: Look = .document, follows: (URL) -> Bool = { ["http", "https"].contains($0.scheme?.lowercased()) }) -> NSAttributedString {
        let result = NSMutableAttributedString()
        var lastBlock: Int?, lastItem: Int?, tables: [Int: NSTextTable] = [:], wasTable = false, followsTable = false, wasList = false, followsList = false
        var lastCell: (table: Int, row: Int, column: Int)?
        let widths = look == .manual ? columnWidths(source) : [:]
        for run in source.runs {
            let parts = run.presentationIntent?.components ?? []
            let block = Block(parts)
            let isNew = lastBlock != block.id
            if isNew, result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            let isNextCell = block.table != nil && lastCell?.table == block.table?.id
            // Empty cells have no text and so no run. Without them the others would move over.
            if isNew, let table = block.table, let cell = block.cell {
                let isSame = lastCell?.table == table.id
                var next = isSame ? lastCell!.row * table.columns + lastCell!.column + 1 : 0
                while next < cell.row * table.columns + cell.column {
                    var empty = block
                    empty.cell = (next / table.columns, next % table.columns)
                    empty.isTableHeader = next < table.columns
                    result.append(NSAttributedString(string: "\u{00a0}\n", attributes: [.paragraphStyle: paragraph(empty, look, widths[table.id], tables: &tables), .font: font(empty, [])]))
                    next += 1
                }
                lastCell = (table.id, cell.row, cell.column)
            }
            var text = String(source[run.range].characters)
            if run.imageURL != nil { text = "🖼 " + (text.isEmpty ? "picture" : text) }
            if block.isRule { text = "\u{00a0}" }
            if block.isCode, text.hasSuffix("\n") { text.removeLast() }

            let style = paragraph(block, look, block.table.flatMap { widths[$0.id] }, tables: &tables)
            // Tables have no room below them of their own.
            if isNew { followsTable = wasTable && block.table == nil; wasTable = block.table != nil }
            if followsTable { style.paragraphSpacingBefore = 14 }
            // Items of a list stand close together, and what follows does not.
            // The headings of a table all move down together, or the first would stand lower than the others. The first can be an empty one, which never comes here.
            let isNextHeading = block.isTableHeader && isNextCell
            if isNew, !isNextHeading { followsList = wasList && block.marker == nil; wasList = block.marker != nil }
            if followsList { style.paragraphSpacingBefore += 6 }
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: style, .foregroundColor: (look == .manual ? block.isTableHeader : block.isQuote) ? Theme.secondary : Theme.text]
            let intent = run.inlinePresentationIntent ?? []
            attributes[.font] = font(block, intent)
            if intent.contains(.code), !block.isCode { attributes[.backgroundColor] = Theme.code }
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
                // Numbers look alike, also where a step begins with something bold.
                if look == .manual { plain[.font] = font(block, []) }
                // A second paragraph of the same item has no marker of its own.
                result.append(NSAttributedString(string: "\t" + (lastItem == block.item ? "" : marker) + "\t", attributes: plain))
                lastItem = block.item
            }
            result.append(NSAttributedString(string: text, attributes: attributes))
            lastBlock = block.id
        }
        return result
    }

    /// The share of each column in percent, by table: as much as its text asks for, but never less than its longest word in a narrow window.
    private static func columnWidths(_ source: AttributedString) -> [Int: [CGFloat]] {
        var cells: [Int: [[Int: NSMutableAttributedString]]] = [:]
        for run in source.runs {
            let block = Block(run.presentationIntent?.components ?? [])
            guard let table = block.table, let cell = block.cell else { continue }
            var columns = cells[table.id] ?? Array(repeating: [:], count: table.columns)
            guard columns.indices.contains(cell.column) else { continue }
            let intent = run.inlinePresentationIntent ?? [], written = String(source[run.range].characters)
            // Code should stay on one line.
            let text = NSAttributedString(string: intent.contains(.code) ? written.replacing(" ", with: "\u{00a0}") : written, attributes: [.font: font(block, intent)])
            if columns[cell.column][cell.row] == nil { columns[cell.column][cell.row] = NSMutableAttributedString() }
            columns[cell.column][cell.row]?.append(text)
            cells[table.id] = columns
        }
        return cells.mapValues { columns in
            let whole = columns.map { max(40, $0.values.map { $0.size().width }.max() ?? 0) + 16 }, sum = whole.reduce(0, +)
            let least = columns.map { column in
                (column.values.flatMap { cell in cell.string.split(separator: " ").map { ($0 as NSString).size(withAttributes: [.font: Theme.font(13.5)]).width } }.max() ?? 0) + 22
            }
            let shares = zip(whole, least).map { max($0 / sum, min(0.5, $1 / 326)) }, all = shares.reduce(0, +)
            return shares.map { $0 / all * 100 }
        }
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
        if block.isCode || intent.contains(.code) { return Theme.code(block.isCode ? 12 : size - 1.5, block.heading > 0 ? .semibold : .regular) }
        if block.heading > 0 { return Theme.title(size) }
        let base = Theme.font(size, block.heading > 0 || block.isTableHeader || intent.contains(.stronglyEmphasized) ? .semibold : .regular)
        return intent.contains(.emphasized) ? NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask) : base
    }

    private static func paragraph(_ block: Block, _ look: Look, _ widths: [CGFloat]?, tables: inout [Int: NSTextTable]) -> NSMutableParagraphStyle {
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
            style.textBlocks = [box(Theme.code, padding: 10)]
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
            // In the manual it is what nobody should miss.
            quote.setBorderColor(look == .manual ? Theme.orange : Theme.line)
            style.paragraphSpacing = 0
            style.textBlocks = [quote]
        } else if let place = block.table, let cell = block.cell {
            let table = tables[place.id] ?? {
                let made = NSTextTable()
                made.numberOfColumns = place.columns
                made.collapsesBorders = true
                if look == .manual { made.setContentWidth(100, type: .percentageValueType) }
                tables[place.id] = made
                return made
            }()
            let box = NSTextTableBlock(table: table, startingRow: cell.row, rowSpan: 1, startingColumn: cell.column, columnSpan: 1)
            box.setBorderColor(Theme.line)
            if look == .manual {
                box.setWidth(1, type: .absoluteValueType, for: .border, edge: .maxY)
                box.setWidth(7, type: .absoluteValueType, for: .padding, edge: .minY)
                box.setWidth(6, type: .absoluteValueType, for: .padding, edge: .maxY)
                // The text of the first column stands below that of the page.
                if cell.column > 0 { box.setWidth(16, type: .absoluteValueType, for: .padding, edge: .minX) }
                if let widths, widths.indices.contains(cell.column) { box.setContentWidth(widths[cell.column], type: .percentageValueType) }
            } else {
                box.setWidth(6, type: .absoluteValueType, for: .padding)
                box.setWidth(1, type: .absoluteValueType, for: .border)
                if block.isTableHeader { box.backgroundColor = Theme.code }
            }
            style.textBlocks = [box]
            style.paragraphSpacing = 0
        }
        return style
    }
}
