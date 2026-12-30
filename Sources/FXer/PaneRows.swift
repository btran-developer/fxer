import AppKit
import FXCore

/// The rows of a pane: made from its model, put into its table, and marked.
extension Pane: RowsView {
    var keyboardView: NSView { table }
    func rect(ofRow row: Int) -> NSRect { table.rect(ofRow: row) }
    func row(below y: CGFloat) -> Int { table.row(at: NSPoint(x: 10, y: y)) }
    func renaming(ofRow row: Int) -> (any Renaming)? { nameCell(row) }

    func makeRows() -> [ListRow] {
        quiet = model.quiet
        guard model.changes != nil else {
            guard !model.quiet.isEmpty else { return model.items.map(ListRow.item) }
            return model.items.map(ListRow.item) + [.quiet] + (isQuietExpanded ? model.quiet.map(ListRow.item) : [])
        }
        var made: [ListRow] = []
        for section in ChangeSection.allCases {
            let items = model.items.filter { $0.change?.section == section }
            // One group needs no telling apart, unless its name is news.
            if !items.isEmpty { made += (section == .recent ? [] : [.heading(section.title, count: items.count)]) + items.map(ListRow.item) }
        }
        return made
    }

    func show(_ new: [ListRow], selecting names: Set<String>) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        rows = new
        table.reloadData()
        let selection = names.isEmpty ? IndexSet() : IndexSet(new.indices.filter { names.contains(new[$0].key) })
        table.selectRowIndexes(selection, byExtendingSelection: false)
    }

    func restore(selection names: Set<String>) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        let found = IndexSet(rows.indices.filter { names.contains(rows[$0].key) })
        if found != table.selectedRowIndexes { table.selectRowIndexes(found, byExtendingSelection: false) }
        if let row = found.first { table.scrollRowToVisible(row) }
    }

    /// What is selected, in rows that take the place of these. In a list of changes a file can get into another group, such as from changed to deleted and back while
    /// discarding or Undo puts another one in its place, and has another key there. A comment is only ever itself.
    func selectedKeys(in new: [ListRow]) -> Set<String> {
        let known = Set(new.map(\.key))
        return Set(table.selectedRowIndexes.filter { $0 < rows.count }.map { index in
            let row = rows[index]
            guard !known.contains(row.key), let item = row.item, item.change != nil, item.change?.answer == nil else { return row.key }
            return new.first { $0.item?.path == item.path && $0.item?.change?.answer == nil }?.key ?? row.key
        })
    }

    func selectFirst() {
        if let row = rows.firstIndex(where: { $0.item != nil }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }

    func scrollToSelection() {
        if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
    }

    // MARK: Marks

    func nameCell(_ row: Int) -> NameCell? {
        guard rows.indices.contains(row), rows[row].item != nil else { return nil }
        return table.view(atColumn: table.column(withIdentifier: .init(ItemOrder.Column.name.rawValue)), row: row, makeIfNecessary: true) as? NameCell
    }

    func refresh() {
        table.enumerateAvailableRowViews { _, row in
            if rows.indices.contains(row), let item = rows[row].item { nameCell(row)?.show(item, decoration(for: item)) }
        }
    }

    func decoration(for item: FileItem) -> NameCell.Decoration {
        let git = model.gitMark(for: item)
        let isQuiet = quiet.contains { $0.key == item.key }
        return .init(change: git.kind, hasChangesInside: git.hasChangesInside, isIgnored: git.isIgnored || isQuiet, mayHaveStack: !isQuiet && item.change == nil,
                     leadsOn: isColumn && item.isFolder)
    }

    // MARK: Generated folders

    var isQuietSelected: Bool {
        table.selectedRow >= 0 && table.selectedRow < rows.count && rows[table.selectedRow].key == ListRow.quiet.key && table.selectedRowIndexes.count == 1
    }

    var quietNames: String { quiet.map(\.name).joined(separator: ", ") }

    func quietText(isShort: Bool) -> String {
        let sizes = quiet.map { QuietSizes.shared.size(of: $0.path) }
        let total = sizes.compactMap { $0?.bytes }.reduce(0, +), isFinal = sizes.allSatisfy { $0?.isFinal == true }
        let name = isShort ? "\(quiet.count) generated" : quiet.count == 1 ? "1 generated folder" : "\(quiet.count) generated folders"
        return name + (isFinal ? " · " : isShort ? " · … " : " · measuring… ") + (isFinal || total > 0 ? total.formatted(.byteCount(style: .file)) : "")
    }
}
