import AppKit
import FXCore
import SwiftUI

/// The rows of one folder, the messages shown when there are none, and the path bar.
final class FileListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, BrowserModelDelegate {
    let model: BrowserModel
    let table = FileTableView()
    let pathBar = PathBar()
    let projectBar = ProjectBar()
    let changesBar = ChangesBar()
    let filterBar = FilterBar()
    private let bars = NSStackView()
    private let progress = ProgressStrip()
    var onLocationChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onShowHidden: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    var onRenamed: ((FileItem, String) -> Void)?
    /// For the developer tools: called once rows are on screen.
    var onArrival: (() -> Void)?
    /// A folder was read, or could not be.
    var onSettled: (() -> Void)?
    var onTrashQuiet: (() -> Void)?

    private let scroll = NSScrollView()
    private var stateView: NSView?
    private var shownState: FolderState?
    private var topWithoutBars: NSLayoutConstraint!
    private var topWithBars: NSLayoutConstraint!
    /// Rows as the table last saw them, which is what names an anchor after a change.
    private var rows: [ListRow] = []
    private var isQuietExpanded = false
    private var isRestoringSelection = false
    private var renaming: NameCell?
    private var hasDeferredUpdate = false
    private var renameWhenShown: String?
    private let drops = DropHandler()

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

    var selectedItems: [FileItem] { table.selectedRowIndexes.filter { $0 < rows.count }.compactMap { rows[$0].item } }

    // MARK: Views

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))

        table.floatsGroupRows = false
        table.style = .inset
        table.rowHeight = 26
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.action = #selector(clicked)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
        table.draggingDestinationFeedbackStyle = .regular
        table.isOnName = { [weak self] point, row in
            guard let self, let cell = nameCell(row) else { return false }
            return cell.isOnName(cell.convert(point, from: table))
        }
        table.onDragEnd = { [weak self] in self?.drops.end() }
        drops.onSpring = { [weak self] in self?.model.open($0) }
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
        for bar in [projectBar, changesBar, filterBar] {
            bar.isHidden = true
            bars.addArrangedSubview(bar)
            bar.widthAnchor.constraint(equalTo: bars.widthAnchor).isActive = true
        }
        bars.orientation = .vertical
        bars.spacing = 0
        bars.setHuggingPriority(.required, for: .vertical)
        changesBar.onClose = { [weak self] in _ = self?.endFilter() }
        changesBar.onScope = { [weak self] in self?.model.showChanges($0) }
        table.onFold = { [weak self] in self?.setQuietExpanded($0) ?? false }
        NotificationCenter.default.addObserver(self, selector: #selector(sizesDidChange), name: QuietSizes.didChange, object: nil)
        filterBar.onChange = { [weak self] in self?.model.setFilter($0, subfolders: $1) }
        filterBar.onClose = { [weak self] in _ = self?.endFilter() }
        filterBar.onOpen = { [weak self] in self?.table.onOpen?() }
        filterBar.onMoveDown = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(table)
            if table.selectedRow < 0 { selectFirst() }
        }
        topWithoutBars = scroll.topAnchor.constraint(equalTo: view.topAnchor)
        topWithBars = scroll.topAnchor.constraint(equalTo: bars.bottomAnchor)
        for child in [scroll, bars, progress, pathBar] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            topWithoutBars,
            bars.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bars.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bars.trailingAnchor.constraint(equalTo: view.trailingAnchor),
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
        .init(selection: Set(selectedItems.map(\.key)), scrollOffset: scroll.contentView.bounds.minY)
    }

    // MARK: Filtering

    func beginFilter() {
        if filterBar.isHidden { showFilterBar(true) }
        view.window?.makeFirstResponder(filterBar.field)
    }

    /// Returns false when there was no filter to end.
    func endFilter() -> Bool {
        if filterBar.isHidden {
            guard model.changes != nil else { return false }
            model.endChanges()
            view.window?.makeFirstResponder(table)
            return true
        }
        model.setFilter("", subfolders: false)
        showFilterBar(false)
        // What was found stays selected, now among its neighbours.
        if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        return true
    }

    private func showFilterBar(_ isShown: Bool) {
        let hadFocus = filterBar.field.currentEditor() != nil
        filterBar.reset()
        filterBar.isHidden = !isShown
        filterBar.subfolders.isHidden = model.changes != nil
        layoutBars()
        if hadFocus, !isShown { view.window?.makeFirstResponder(table) }
        updateFilterStatus()
    }

    private func layoutBars() {
        let hasBars = [projectBar, changesBar, filterBar].contains { !$0.isHidden }
        guard hasBars != topWithBars.isActive || view.needsLayout else { return view.layoutSubtreeIfNeeded() }
        (hasBars ? topWithoutBars : topWithBars).isActive = false
        (hasBars ? topWithBars : topWithoutBars).isActive = true
        view.layoutSubtreeIfNeeded()
        view.window?.recalculateKeyViewLoop()
    }

    private func showKind(_ shows: Bool) {
        guard let kind = table.tableColumn(withIdentifier: .init(ItemOrder.Column.kind.rawValue)), kind.isHidden == shows,
              let name = table.tableColumn(withIdentifier: .init(ItemOrder.Column.name.rawValue)) else { return }
        // The table fits the names again when the column returns. When it goes, that isn't enough if
        // the columns were wider than the list, as they are beside the preview.
        let before = name.width
        kind.isHidden = !shows
        guard !shows else { return }
        let columns = table.tableColumns.filter { !$0.isHidden }
        let others = columns.map { $0.width + table.intercellSpacing.width }.reduce(0, +) - name.width
        name.width = max(before, (table.enclosingScrollView?.contentSize.width ?? 0) - others - 20)
    }

    private func updateBars() {
        projectBar.isHidden = model.project == nil
        changesBar.isHidden = model.changes == nil
        // Where each file is says more there, and needs the room.
        showKind(model.changes == nil)
        if let project = model.project { projectBar.show(project, status: model.status, showsChanges: model.changes != nil) }
        if let changes = model.changes {
            let count = Set(changes.items.map(\.path)).count
            changesBar.show(changes.scope, status: changes.isRunning ? "Looking…" : count == 0 ? "" : model.status?.isTruncated == true ? "Too many to list all" : count == 1 ? "1 file" : "\(count.formatted()) files")
        }
        layoutBars()
    }

    private func updateFilterStatus() {
        guard !filterBar.isHidden, model.isFiltering, model.phase == .ready else { return filterBar.show("", isBusy: false) }
        let matches = model.items.count, count = matches.formatted()
        guard let search = model.search else { return filterBar.show("\(count) of \(model.unfilteredCount.formatted())", isBusy: false) }
        var text = matches == 1 ? "1 match" : "\(count) matches"
        if search.isRunning { text = "Searching…" }
        if search.isTruncated { text = "The first \(count) matches" }
        if !search.skipped.isEmpty {
            // Two by name, so the line stays short; the rest is in the tool tip.
            let more = search.skipped.count - 2
            text += " · Skipped " + search.skipped.prefix(2).joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
        }
        filterBar.show(text, isBusy: search.isRunning)
        if !search.skipped.isEmpty { filterBar.status.toolTip = "Not searched: " + search.skipped.joined(separator: ", ") }
    }

    func locationDidChange() {
        if !filterBar.isHidden { showFilterBar(false) }
        isQuietExpanded = false
        pathBar.show(path: model.path)
        table.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
        onLocationChange?()
    }

    func contentDidChange(_ change: BrowserModel.Change) {
        if renaming != nil {
            // Live updates wait until the name is typed. Going elsewhere abandons it.
            switch change {
            case .updated, .filtered: hasDeferredUpdate = true; return
            default: break
            }
            renaming?.endEditing(nil)
        }
        switch change {
        case .slow:
            replaceRows([], selecting: [])
            updateBars()
            show(.loading)
            pathBar.show(counts: "")
            return
        case .arrived(let state):
            // Coming up out of a generated folder, it should be there to see.
            if model.quiet.contains(where: { state.selection.contains($0.key) }) { isQuietExpanded = true }
            updateBars()
            replaceRows(makeRows(), selecting: state.selection)
            table.layoutSubtreeIfNeeded()
            if let offset = state.scrollOffset {
                scrollTo(offset)
            } else {
                scrollTo(topOffset)
                if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
            }
        case .filtered:
            if model.changes != nil, model.filterText.isEmpty, !filterBar.isHidden { showFilterBar(false) }
            updateBars()
            replaceRows(makeRows(), selecting: selectedKeys)
            if table.selectedRow < 0, model.isFiltering || model.changes != nil { selectFirst() }
            scrollTo(topOffset)
        case .updated(let wanted):
            let anchor = scrollAnchor()
            updateBars()
            if let wanted, model.quiet.contains(where: { wanted.contains($0.key) }) { isQuietExpanded = true }
            replaceRows(makeRows(), selecting: wanted ?? selectedKeys)
            restore(anchor)
            if wanted != nil, let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        }
        showStateIfNeeded()
        updateCounts()
        updateFilterStatus()
        onSelectionChange?()
        if case .arrived = change { onSettled?(); onArrival?() }
        if let name = renameWhenShown, selectedItems.map(\.name) == [name] {
            renameWhenShown = nil
            beginRename()
        }
    }

    private var selectedKeys: Set<String> { Set(table.selectedRowIndexes.filter { $0 < rows.count }.map { rows[$0].key }) }

    private func selectFirst() {
        if let row = rows.firstIndex(where: { $0.item != nil }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }

    #if DEBUG || FXER_TOOLS
    func selectForTest(_ key: String) {
        if let row = rows.firstIndex(where: { $0.key == key }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }
    var rowKeys: [String] { rows.map(\.key) }
    #endif

    private func makeRows() -> [ListRow] {
        guard model.changes != nil else {
            QuietSizes.shared.measure(model.quiet.map(\.path))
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

    private func replaceRows(_ new: [ListRow], selecting names: Set<String>) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        rows = new
        table.reloadData()
        let selection = names.isEmpty ? IndexSet() : IndexSet(new.indices.filter { names.contains(new[$0].key) })
        table.selectRowIndexes(selection, byExtendingSelection: false)
    }

    // MARK: Projects

    func projectDidChange() {
        updateBars()
        showDecorations()
    }

    private func showDecorations() {
        table.enumerateAvailableRowViews { _, row in
            if rows.indices.contains(row), let item = rows[row].item { nameCell(row)?.show(item, decoration(for: item)) }
        }
    }

    private func decoration(for item: FileItem) -> NameCell.Decoration {
        let git = model.gitMark(for: item)
        let isQuiet = model.quiet.contains { $0.key == item.key }
        return .init(change: git.kind, hasChangesInside: git.hasChangesInside, isIgnored: git.isIgnored || isQuiet, mayHaveStack: !isQuiet && item.change == nil)
    }

    private var isQuietSelected: Bool {
        table.selectedRow >= 0 && table.selectedRow < rows.count && rows[table.selectedRow].key == ListRow.quiet.key && table.selectedRowIndexes.count == 1
    }

    /// Right and left arrow, as in an outline. False when another row is selected.
    private func setQuietExpanded(_ isExpanded: Bool) -> Bool {
        guard isQuietSelected else { return false }
        if isExpanded != isQuietExpanded { toggleQuiet() }
        return true
    }

    func toggleQuietIfSelected() -> Bool {
        guard isQuietSelected else { return false }
        toggleQuiet()
        return true
    }

    func toggleQuiet() {
        isQuietExpanded.toggle()
        replaceRows(makeRows(), selecting: selectedKeys)
        if isQuietExpanded, let row = rows.firstIndex(where: { $0.key == ListRow.quiet.key }) {
            table.scrollRowToVisible(min(rows.count - 1, row + 4))
        }
        updateCounts()
    }

    private func quietText() -> String {
        let folders = model.quiet, sizes = folders.map { QuietSizes.shared.size(of: $0.path) }
        let total = sizes.compactMap { $0?.bytes }.reduce(0, +), isFinal = sizes.allSatisfy { $0?.isFinal == true }
        let name = folders.count == 1 ? "1 generated folder" : "\(folders.count) generated folders"
        return name + (isFinal ? " · " : " · measuring… ") + (isFinal || total > 0 ? total.formatted(.byteCount(style: .file)) : "")
    }

    @objc private func sizesDidChange() {
        guard !model.quiet.isEmpty else { return }
        for (row, entry) in rows.enumerated().suffix(model.quiet.count + 1) {
            if case .quiet = entry { (table.view(atColumn: -1, row: row, makeIfNecessary: false) as? QuietCell ?? quietCells.object(forKey: table)).map(fill) }
            else if let item = entry.item, let cell = table.view(atColumn: table.column(withIdentifier: .init("size")), row: row, makeIfNecessary: false) as? DetailCell { cell.show(sizeText(item)) }
        }
    }

    private let quietCells = NSMapTable<NSTableView, QuietCell>.weakToWeakObjects()

    private func fill(_ cell: QuietCell) {
        cell.show(quietText(), names: model.quiet.map(\.name).joined(separator: ", "), isExpanded: isQuietExpanded)
    }

    private func sizeText(_ item: FileItem) -> String {
        if let size = item.size { return size.formatted(.byteCount(style: .file)) }
        if item.isFolder, let known = QuietSizes.shared.size(of: item.path), known.isFinal { return known.bytes.formatted(.byteCount(style: .file)) }
        return "--"
    }

    // MARK: Renaming

    private func nameCell(_ row: Int) -> NameCell? {
        guard rows.indices.contains(row), rows[row].item != nil else { return nil }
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
            if rows.indices.contains(row), let item = rows[row].item { nameCell(row)?.show(item, decoration(for: item)) }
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
        return (rows[first...].prefix(200).map(\.key), top - table.rect(ofRow: first).minY)
    }

    private func restore(_ anchor: (names: [String], inset: CGFloat)?) {
        guard let anchor else { return }
        let wanted = Set(anchor.names)
        var positions: [String: Int] = [:]
        for (index, item) in rows.enumerated() where wanted.contains(item.key) { positions[item.key] = index }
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
        case .ready where rows.isEmpty && (model.search?.isRunning == true || model.changes?.isRunning == true): show(nil)
        case .ready where rows.isEmpty && model.changes != nil && !model.isFiltering:
            show(model.changes?.scope != .sinceCommit ? .nothingRecent : model.status?.commit == nil ? .noCommits : .clean)
        case .ready where rows.isEmpty && model.isFiltering: show(.noMatches(model.filterText, canWiden: !model.includesSubfolders))
        case .ready where rows.isEmpty: show(model.hiddenCount > 0 ? .onlyHidden(model.hiddenCount) : .empty)
        default: show(nil)
        }
    }

    private func show(_ state: FolderState?) {
        // Drawn afresh on every keystroke it would flicker.
        if case .noMatches = state, state == shownState, stateView != nil { return }
        shownState = state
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
            retry: { [weak self] in self?.model.refresh() },
            widen: { [weak self] in
                guard let self else { return }
                filterBar.subfolders.state = .on
                model.setFilter(filterBar.field.stringValue, subfolders: true)
            }
        ))
        hosted.safeAreaRegions = [] // The bars above are already kept clear of.
        hosted.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosted)
        NSLayoutConstraint.activate([
            hosted.topAnchor.constraint(equalTo: topWithBars.isActive ? bars.bottomAnchor : view.safeAreaLayoutGuide.topAnchor),
            hosted.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosted.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hosted.bottomAnchor.constraint(equalTo: pathBar.topAnchor),
        ])
        stateView = hosted
    }

    private func updateCounts() {
        guard model.phase == .ready else { return pathBar.show(counts: "") }
        let selected = selectedItems.count
        let total = model.changes == nil ? model.items.count + model.quiet.count : Set(model.items.map(\.path)).count
        if selected > 0 {
            let size = selectedItems.compactMap(\.size).reduce(0, +)
            let suffix = size > 0 ? " · " + size.formatted(.byteCount(style: .file)) : ""
            pathBar.show(counts: "\(selected.formatted()) of \(total.formatted()) selected" + suffix)
        } else {
            pathBar.show(counts: total == 1 ? "1 item" : "\(total.formatted()) items")
        }
    }

    // MARK: Table

    /// The folded row opens with a single click, anywhere on it.
    @objc private func clicked() {
        guard table.clickedRow >= 0, table.clickedRow < rows.count, case .quiet = rows[table.clickedRow] else { return }
        toggleQuiet()
    }

    @objc private func doubleClicked() {
        if table.clickedRow >= 0, rows[table.clickedRow].item != nil { table.onOpen?() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard let column, let kind = ItemOrder.Column(rawValue: column.identifier.rawValue) else { return wideCell(row) }
        guard let item = rows[row].item else { return nil }
        if kind == .name {
            let cell = tableView.makeView(withIdentifier: NameCell.id, owner: nil) as? NameCell ?? NameCell()
            cell.show(item, decoration(for: item))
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
    private func wideCell(_ row: Int) -> NSView? {
        switch rows[row] {
        case .item: return nil
        case .heading(let title, let count):
            let cell = table.makeView(withIdentifier: HeadingCell.id, owner: nil) as? HeadingCell ?? HeadingCell()
            cell.show(title, count: count)
            return cell
        case .quiet:
            let cell = table.makeView(withIdentifier: QuietCell.id, owner: nil) as? QuietCell ?? QuietCell()
            cell.onToggle = { [weak self] in self?.toggleQuiet() }
            cell.onTrash = { [weak self] in self?.onTrashQuiet?() }
            quietCells.setObject(cell, forKey: table)
            fill(cell)
            return cell
        }
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { rows.indices.contains(row) && rows[row].item == nil }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .heading = rows[row] { false } else { true }
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        column?.identifier.rawValue == ItemOrder.Column.name.rawValue ? rows[row].item?.name : nil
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
        rows[row].item.flatMap { $0.isDeleted ? nil : $0.url as NSURL }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard model.phase == .ready, model.changes == nil else { return [] }
        let folder = dropFolder(row, operation)
        if folder == model.path { table.setDropRow(-1, dropOperation: .on) }
        return drops.validate(info, onto: folder, springs: folder != model.path)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        guard model.phase == .ready, let request = drops.accept(info, onto: dropFolder(row, operation)) else { return false }
        onDrop?(request)
        return true
    }

    /// The folder under the pointer, or else the one on show.
    private func dropFolder(_ row: Int, _ operation: NSTableView.DropOperation) -> String {
        if operation == .on, rows.indices.contains(row), let item = rows[row].item, item.isFolder { item.path } else { model.path }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRestoringSelection else { return }
        updateCounts()
        onSelectionChange?()
    }
}
