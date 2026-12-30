import AppKit
import FXCore

/// Answers what the tables ask, the whole list and every column alike: what is in a row, how it sorts, and where dragged files go.
/// It knows nothing of icons or of how columns follow each other.
final class TableRows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private let model: BrowserModel
    private let whole: Pane
    let drops = DropHandler()
    var onSelect: ((Pane) -> Void)?
    var onSort: ((ItemOrder) -> Void)?
    var onToggleQuiet: (() -> Void)?
    var onTrashQuiet: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    private let quietCells = NSMapTable<NSTableView, QuietCell>.weakToWeakObjects()

    private static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    /// - Parameters:
    ///   - model: the tab's own, which says whether files may come now.
    ///   - whole: the list, for when there are no columns.
    init(_ model: BrowserModel, whole: Pane) {
        self.model = model
        self.whole = whole
        super.init()
        drops.onSpring = { [weak self] in self?.model.open($0) }
    }

    private func pane(of table: Any?) -> Pane { (table as? FileTableView)?.pane ?? whole }

    // MARK: Setting up

    func setUp(_ pane: Pane) {
        let table = pane.table
        table.floatsGroupRows = false
        table.style = .inset
        table.rowHeight = Theme.rowHeight
        table.backgroundColor = Theme.page
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        table.isOnName = { [weak pane] point, row in
            guard let pane, let cell = pane.nameCell(row) else { return false }
            return cell.isOnName(cell.convert(point, from: pane.table))
        }
        table.onDragEnd = { [weak self] in self?.drops.end() }
        pane.strip.onDragEnd = { [weak self] in self?.drops.end() }
        pane.strip.validate = { [weak self, weak pane] info in
            guard let self, let pane, model.phase == .ready else { return [] }
            return drops.validate(info, onto: pane.path, springs: true)
        }
        pane.strip.accept = { [weak self, weak pane] info in
            guard let self, let pane, let request = drops.accept(info, onto: pane.path) else { return false }
            onDrop?(request)
            return true
        }
        guard pane.isColumn else { return }
        table.headerView = nil
        table.backgroundColor = .clear
        table.setAccessibilityLabel("Files in \(PathTools.name(of: pane.path))")
        table.addTableColumn(NSTableColumn(identifier: .init(ItemOrder.Column.name.rawValue)))
    }

    /// Name, date, size and kind, which only the whole list has.
    func addColumns() {
        addColumn(.name, "Name", width: 290, min: 160)
        addColumn(.modified, "Date Modified", width: 170, min: 90)
        addColumn(.size, "Size", width: 80, min: 60)
        addColumn(.kind, "Kind", width: 150, min: 80)
        whole.table.addTableColumn(LinesCell.column())
        whole.table.sortDescriptors = [NSSortDescriptor(key: model.order.column.rawValue, ascending: model.order.ascending)]
        if !Settings.isEphemeral {
            whole.table.autosaveName = "files"
            whole.table.autosaveTableColumns = true
        }
    }

    private func addColumn(_ column: ItemOrder.Column, _ title: String, width: CGFloat, min: CGFloat) {
        let new = NSTableColumn(identifier: .init(column.rawValue))
        new.title = title
        new.width = width
        new.minWidth = min
        // Newest and largest first is what people want from those two.
        new.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: column == .name || column == .kind)
        if column == .size { new.headerCell.alignment = .right }
        whole.table.addTableColumn(new)
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { pane(of: tableView).rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let pane = pane(of: tableView)
        if column?.identifier == LinesCell.columnID {
            let cell = tableView.makeView(withIdentifier: LinesCell.id, owner: nil) as? LinesCell ?? LinesCell()
            cell.show(pane.rows[row].item?.change?.branch)
            return cell
        }
        guard let column, let kind = ItemOrder.Column(rawValue: column.identifier.rawValue) else { return wideCell(row, pane) }
        guard let item = pane.rows[row].item else { return nil }
        if kind == .name {
            let cell = tableView.makeView(withIdentifier: NameCell.id, owner: nil) as? NameCell ?? NameCell()
            cell.show(item, pane.decoration(for: item))
            return cell
        }
        let id = NSUserInterfaceItemIdentifier("cell." + column.identifier.rawValue)
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? DetailCell
            ?? DetailCell(id: id, alignment: kind == .size ? .right : .left)
        let text = switch kind {
        case .modified: item.isDeleted ? "--" : Self.dates.string(from: item.modified)
        case .size: sizeText(item)
        default: item.kind
        }
        cell.show(text)
        return cell
    }

    /// For rows that are not files.
    private func wideCell(_ row: Int, _ pane: Pane) -> NSView? {
        let table = pane.table
        switch pane.rows[row] {
        case .item: return nil
        case .heading(let title, let count):
            let cell = table.makeView(withIdentifier: HeadingCell.id, owner: nil) as? HeadingCell ?? HeadingCell()
            cell.show(title, count: count)
            return cell
        case .quiet:
            let cell = table.makeView(withIdentifier: QuietCell.id, owner: nil) as? QuietCell ?? QuietCell()
            cell.onToggle = { [weak self] in self?.onToggleQuiet?() }
            cell.onTrash = { [weak self] in self?.onTrashQuiet?() }
            quietCells.setObject(cell, forKey: table)
            fill(cell, pane)
            return cell
        }
    }

    private func fill(_ cell: QuietCell, _ pane: Pane) {
        cell.show(pane.quietText(isShort: pane.isColumn), names: pane.quietNames, isExpanded: pane.isQuietExpanded, isNarrow: pane.isColumn)
    }

    private func sizeText(_ item: FileItem) -> String {
        if let size = item.size { return size.formatted(.byteCount(style: .file)) }
        if item.isFolder, let known = QuietSizes.shared.size(of: item.path), known.isFinal { return known.bytes.formatted(.byteCount(style: .file)) }
        return "--"
    }

    /// Those of the generated folders, which come in later.
    func showSizes(in pane: Pane) {
        let table = pane.table
        for (row, entry) in pane.rows.enumerated().suffix(pane.quiet.count + 1) {
            if case .quiet = entry { (table.view(atColumn: -1, row: row, makeIfNecessary: false) as? QuietCell ?? quietCells.object(forKey: table)).map { fill($0, pane) } }
            else if !pane.isColumn, let item = entry.item, let cell = table.view(atColumn: table.column(withIdentifier: .init("size")), row: row, makeIfNecessary: false) as? DetailCell { cell.show(sizeText(item)) }
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if let known = tableView.makeView(withIdentifier: SelectedRowView.id, owner: nil) as? SelectedRowView { return known }
        let made = SelectedRowView()
        made.identifier = SelectedRowView.id
        return made
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        let rows = pane(of: tableView).rows
        return rows.indices.contains(row) && rows[row].item == nil
    }

    // MARK: Selecting and sorting

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .heading = pane(of: tableView).rows[row] { false } else { true }
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        column?.identifier.rawValue == ItemOrder.Column.name.rawValue ? pane(of: tableView).rows[row].item?.name : nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        let pane = pane(of: notification.object)
        if !pane.isRestoringSelection { onSelect?(pane) }
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard tableView === whole.table, let first = tableView.sortDescriptors.first, let key = first.key,
              let column = ItemOrder.Column(rawValue: key) else { return }
        onSort?(ItemOrder(column, ascending: first.ascending, foldersAlwaysFirst: model.order.foldersAlwaysFirst))
    }

    func sort(by column: ItemOrder.Column) {
        let table = whole.table
        guard let prototype = table.tableColumn(withIdentifier: .init(column.rawValue))?.sortDescriptorPrototype else { return }
        // Choosing the current column again flips it, as clicking its header does.
        let isCurrent = model.order.column == column
        table.sortDescriptors = [NSSortDescriptor(key: column.rawValue, ascending: isCurrent ? !model.order.ascending : prototype.ascending)]
    }

    // MARK: Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        pane(of: tableView).rows[row].item.flatMap { $0.isDeleted || $0.isAway ? nil : $0.url as NSURL }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard model.phase == .ready, model.changes == nil else { return [] }
        let pane = pane(of: tableView), folder = dropFolder(row, operation, in: pane)
        if folder == pane.path { tableView.setDropRow(-1, dropOperation: .on) }
        return drops.validate(info, onto: folder, springs: folder != pane.path)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        guard model.phase == .ready, let request = drops.accept(info, onto: dropFolder(row, operation, in: pane(of: tableView))) else { return false }
        onDrop?(request)
        return true
    }

    /// The folder under the pointer, or else the one on show.
    private func dropFolder(_ row: Int, _ operation: NSTableView.DropOperation, in pane: Pane) -> String {
        if operation == .on, pane.rows.indices.contains(row), let item = pane.rows[row].item, item.isFolder { item.path } else { pane.path }
    }
}
