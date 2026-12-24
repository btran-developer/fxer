import AppKit
import FXCore
import SwiftUI

/// The rows of one folder, the messages shown when there are none, and the path bar.
final class FileListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, BrowserModelDelegate {
    let model: BrowserModel
    let table = FileTableView()
    let pathBar = PathBar()
    private let progress = ProgressStrip()
    var onLocationChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onShowHidden: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    var onRenamed: ((FileItem, String) -> Void)?
    /// For the developer tools: called once rows are on screen.
    var onArrival: (() -> Void)?

    private let scroll = NSScrollView()
    private var stateView: NSView?
    /// Rows as the table last saw them, which is what names an anchor after a change.
    private var rows: [FileItem] = []
    private var isRestoringSelection = false
    private var renaming: NameCell?
    private var hasDeferredUpdate = false
    private var renameWhenShown: String?
    private var disks: [String: Int32] = [:]
    private var spring: (path: String, task: Task<Void, Never>)?

    private static let dates: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    init(model: BrowserModel) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        model.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var selectedItems: [FileItem] { table.selectedRowIndexes.filter { $0 < rows.count }.map { rows[$0] } }

    // MARK: Views

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))

        table.style = .inset
        table.rowHeight = 26
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        table.isOnName = { [weak self] point, row in
            guard let self, let cell = nameCell(row) else { return false }
            return cell.isOnName(cell.convert(point, from: table))
        }
        table.onDragEnd = { [weak self] in self?.endSpring() }
        NotificationCenter.default.addObserver(self, selector: #selector(cutDidChange), name: FileClipboard.didChange, object: nil)
        addColumn(.name, "Name", width: 330, min: 160)
        addColumn(.modified, "Date Modified", width: 170, min: 90)
        addColumn(.size, "Size", width: 80, min: 60)
        addColumn(.kind, "Kind", width: 150, min: 80)
        table.sortDescriptors = [NSSortDescriptor(key: model.order.column.rawValue, ascending: model.order.ascending)]
        if !Settings.isEphemeral {
            table.autosaveName = "files"
            table.autosaveTableColumns = true
        }

        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        for child in [scroll, progress, pathBar] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: progress.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.bottomAnchor.constraint(equalTo: pathBar.topAnchor),
            pathBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pathBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pathBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func addColumn(_ column: ItemOrder.Column, _ title: String, width: CGFloat, min: CGFloat) {
        let new = NSTableColumn(identifier: .init(column.rawValue))
        new.title = title
        new.width = width
        new.minWidth = min
        // Newest and largest first is what people want from those two.
        new.sortDescriptorPrototype = NSSortDescriptor(key: column.rawValue, ascending: column == .name || column == .kind)
        if column == .size { new.headerCell.alignment = .right }
        table.addTableColumn(new)
    }

    // MARK: Model changes

    func currentViewState() -> NavigationHistory.ViewState {
        .init(selection: Set(selectedItems.map(\.name)), scrollOffset: scroll.contentView.bounds.minY)
    }

    func locationDidChange() {
        pathBar.show(path: model.path)
        table.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
        onLocationChange?()
    }

    func contentDidChange(_ change: BrowserModel.Change) {
        if renaming != nil {
            // Live updates wait until the name is typed. Going elsewhere abandons it.
            if case .updated = change { hasDeferredUpdate = true; return }
            renaming?.endEditing(nil)
        }
        switch change {
        case .slow:
            replaceRows([], selecting: [])
            show(.loading)
            pathBar.show(counts: "")
            return
        case .arrived(let state):
            replaceRows(model.items, selecting: state.selection)
            table.layoutSubtreeIfNeeded()
            if let offset = state.scrollOffset {
                scrollTo(offset)
            } else {
                scrollTo(topOffset)
                if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
            }
        case .updated(let wanted):
            let anchor = scrollAnchor()
            replaceRows(model.items, selecting: wanted ?? Set(selectedItems.map(\.name)))
            restore(anchor)
            if wanted != nil, let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        }
        showStateIfNeeded()
        updateCounts()
        onSelectionChange?()
        if case .arrived = change { onArrival?() }
        if let name = renameWhenShown, selectedItems.map(\.name) == [name] {
            renameWhenShown = nil
            beginRename()
        }
    }

    private func replaceRows(_ new: [FileItem], selecting names: Set<String>) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        rows = new
        table.reloadData()
        let selection = names.isEmpty ? IndexSet() : IndexSet(new.indices.filter { names.contains(new[$0].name) })
        table.selectRowIndexes(selection, byExtendingSelection: false)
    }

    // MARK: Renaming

    private func nameCell(_ row: Int) -> NameCell? {
        guard rows.indices.contains(row) else { return nil }
        return table.view(atColumn: table.column(withIdentifier: .init(ItemOrder.Column.name.rawValue)), row: row, makeIfNecessary: true) as? NameCell
    }

    func beginRename() {
        guard renaming == nil, selectedItems.count == 1, let item = selectedItems.first else { return }
        table.scrollRowToVisible(table.selectedRow)
        guard let cell = nameCell(table.selectedRow) else { return }
        renaming = cell
        let base = FileNames.split(item.name, isFolder: item.isFolder).base
        cell.edit(selecting: (base as NSString).length) { [weak self] name in
            guard let self else { return }
            renaming = nil
            if hasDeferredUpdate {
                hasDeferredUpdate = false
                contentDidChange(.updated(selecting: nil))
            }
            if let name, name != item.name { onRenamed?(item, name) }
        }
    }

    /// For a new folder, which is there a moment before its row is.
    func renameOnceShown(_ name: String) { renameWhenShown = name }

    @objc private func cutDidChange() {
        table.enumerateAvailableRowViews { _, row in
            if rows.indices.contains(row) { (nameCell(row))?.show(rows[row]) }
        }
    }

    // MARK: Keeping the scroll position

    /// The rows from the top of the visible part down, and how far into the first one the view starts.
    private func scrollAnchor() -> (names: [String], inset: CGFloat)? {
        let top = scroll.contentView.bounds.minY
        // At the very top, stay there, so new files above the first row are seen.
        guard top > topOffset + 1 else { return nil }
        let first = table.row(at: NSPoint(x: 10, y: max(0, top)))
        guard first >= 0, first < rows.count else { return nil }
        return (rows[first...].prefix(200).map(\.name), top - table.rect(ofRow: first).minY)
    }

    private func restore(_ anchor: (names: [String], inset: CGFloat)?) {
        guard let anchor else { return }
        let wanted = Set(anchor.names)
        var positions: [String: Int] = [:]
        for (index, item) in rows.enumerated() where wanted.contains(item.name) { positions[item.name] = index }
        guard let row = anchor.names.lazy.compactMap({ positions[$0] }).first else { return }
        scrollTo(table.rect(ofRow: row).minY + anchor.inset)
    }

    /// Where the first row sits just below the toolbar and header, both of which cover the scroll view.
    private var topOffset: CGFloat {
        let clip = scroll.contentView
        return clip.constrainBoundsRect(NSRect(origin: NSPoint(x: 0, y: -10_000), size: clip.bounds.size)).minY
    }

    private func scrollTo(_ y: CGFloat) {
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y = y
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scroll.reflectScrolledClipView(clip)
    }

    // MARK: Messages and counts

    private func showStateIfNeeded() {
        switch model.phase {
        case .failed(let error): show(.failed(error))
        case .ready where rows.isEmpty: show(model.hiddenCount > 0 ? .onlyHidden(model.hiddenCount) : .empty)
        default: show(nil)
        }
    }

    private func show(_ state: FolderState?) {
        stateView?.removeFromSuperview()
        stateView = nil
        table.headerView?.isHidden = state != nil
        guard let state else { return }
        let hosted = NSHostingView(rootView: FolderStateView(
            state: state,
            folderName: PathTools.name(of: model.path),
            showHidden: { [weak self] in self?.onShowHidden?() },
            goToNearest: { [weak self] in
                guard let model = self?.model else { return }
                model.open(PathTools.nearestExistingFolder(to: model.path))
            },
            retry: { [weak self] in self?.model.refresh() }
        ))
        hosted.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosted)
        NSLayoutConstraint.activate([
            hosted.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            hosted.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosted.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosted.bottomAnchor.constraint(equalTo: pathBar.topAnchor),
        ])
        stateView = hosted
    }

    private func updateCounts() {
        guard model.phase == .ready else { return pathBar.show(counts: "") }
        let selected = table.selectedRowIndexes.count
        let total = rows.count
        if selected > 0 {
            let size = selectedItems.compactMap(\.size).reduce(0, +)
            let suffix = size > 0 ? " · " + size.formatted(.byteCount(style: .file)) : ""
            pathBar.show(counts: "\(selected.formatted()) of \(total.formatted()) selected" + suffix)
        } else {
            pathBar.show(counts: total == 1 ? "1 item" : "\(total.formatted()) items")
        }
    }

    // MARK: Table

    @objc private func doubleClicked() {
        if table.clickedRow >= 0 { table.onOpen?() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, let kind = ItemOrder.Column(rawValue: column.identifier.rawValue) else { return nil }
        let item = rows[row]
        if kind == .name {
            let cell = tableView.makeView(withIdentifier: NameCell.id, owner: nil) as? NameCell ?? NameCell()
            cell.show(item)
            return cell
        }
        let id = NSUserInterfaceItemIdentifier("cell." + column.identifier.rawValue)
        let cell = tableView.makeView(withIdentifier: id, owner: nil) as? DetailCell
            ?? DetailCell(id: id, alignment: kind == .size ? .right : .left)
        let text = switch kind {
        case .modified: Self.dates.string(from: item.modified)
        case .size: item.size?.formatted(.byteCount(style: .file)) ?? "--"
        default: item.kind
        }
        cell.show(text)
        return cell
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        column?.identifier.rawValue == ItemOrder.Column.name.rawValue ? rows[row].name : nil
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard let first = table.sortDescriptors.first, let key = first.key,
              let column = ItemOrder.Column(rawValue: key) else { return }
        model.setOrder(ItemOrder(column, ascending: first.ascending))
    }

    func sort(by column: ItemOrder.Column) {
        guard let prototype = table.tableColumn(withIdentifier: .init(column.rawValue))?.sortDescriptorPrototype else { return }
        // Choosing the current column again flips it, as clicking its header does.
        let isCurrent = model.order.column == column
        table.sortDescriptors = [NSSortDescriptor(key: column.rawValue, ascending: isCurrent ? !model.order.ascending : prototype.ascending)]
    }

    // MARK: Drag and drop

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        rows[row].url as NSURL
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        let folder = dropFolder(row, operation)
        if folder == model.path { table.setDropRow(-1, dropOperation: .on) }
        guard let action = dropAction(info, onto: folder) else { endSpring(); return [] }
        if folder == model.path { endSpring() } else { startSpring(folder) }
        return action == .move ? .move : .copy
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        endSpring()
        let folder = dropFolder(row, operation), paths = Self.paths(in: info)
        guard let action = dropAction(info, onto: folder) else { return false }
        disks = [:]
        onDrop?(action == .move ? .move(paths, to: folder) : .copy(paths, to: folder))
        return true
    }

    /// The folder under the pointer, or else the one on show.
    private func dropFolder(_ row: Int, _ operation: NSTableView.DropOperation) -> String {
        operation == .on && rows.indices.contains(row) && rows[row].isFolder ? rows[row].path : model.path
    }

    private static func paths(in info: any NSDraggingInfo) -> [String] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return (urls ?? []).map(\.standardizedPath)
    }

    private func dropAction(_ info: any NSDraggingInfo, onto folder: String) -> DropRule.Action? {
        guard model.phase == .ready else { return nil }
        let paths = Self.paths(in: info), mask = info.draggingSourceOperationMask
        let target = disk(of: folder), sources = paths.map(disk(of:))
        let isKnown = target != nil && !sources.contains(nil)
        return DropRule.action(
            for: paths, onto: folder, canCopy: mask.contains(.copy),
            canMove: mask.contains(.move) || (mask.contains(.generic) && !mask.contains(.copy)),
            sameDisk: isKnown ? sources.allSatisfy { $0 == target } : nil
        )
    }

    /// Nil at first: the answer is fetched off the main thread and is there for the next mouse move.
    private func disk(of path: String) -> Int32? {
        if let known = disks[path] { return known }
        Task {
            let found = await Task.detached { PathTools.disk(of: path) }.value
            if let found { disks[path] = found }
        }
        return nil
    }

    /// Holding files over a folder opens it.
    private func startSpring(_ path: String) {
        guard spring?.path != path else { return }
        spring?.task.cancel()
        spring = (path, Task {
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            spring = nil
            model.open(path)
        })
    }

    private func endSpring() {
        spring?.task.cancel()
        spring = nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRestoringSelection else { return }
        updateCounts()
        onSelectionChange?()
    }
}
