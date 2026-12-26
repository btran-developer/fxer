import AppKit
import FXCore
import SwiftUI

/// The rows of one folder, the messages shown when there are none, and the path bar.
final class FileListViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, BrowserModelDelegate {
    let model: BrowserModel
    /// The whole list, for when there are no columns.
    let whole: Pane
    let columns = ColumnsView()
    /// Where the work happens: the whole list, or one of the columns.
    private(set) var active: Pane
    var table: FileTableView { active.table }
    private var scroll: NSScrollView { isGridShown ? grid.scroll : active.scroll }
    /// The same rows as pictures, made when somebody first wants them.
    private(set) lazy var grid = makeGrid()
    private(set) var isGridShown = false
    /// What has the keyboard when the files have it.
    var keyboardView: NSView { isGridShown ? grid : table }
    private var rows: [ListRow] { get { active.rows } set { active.rows = newValue } }
    /// Chosen for this tab.
    private(set) var style: FolderStyle
    /// What changed and finds from subfolders come from many places, so those are always a list.
    private var isAlwaysList: Bool { model.changes != nil || model.search != nil }
    var showsColumns: Bool { style == .columns && !isAlwaysList }
    var showsIcons: Bool { style == .icons && !isAlwaysList }
    /// Where the columns began when a list last took their place.
    private var firstColumn: String?
    let columnPreview = PreviewView(isColumn: true)
    private var nextTask: Task<Void, Never>?
    /// The keys and clicks of every table lead to the same actions.
    var configure: ((FileTableView) -> Void)? { didSet { configure?(whole.table) } }
    /// Whether a file is already shown beside the list.
    var isPreviewed: (() -> Bool)?
    let pathBar = PathBar()
    let projectBar = ProjectBar()
    let changesBar = ChangesBar()
    let filterBar = FilterBar()
    private let bars = NSStackView()
    private let progress = ProgressStrip()
    var onLocationChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// What git says has changed.
    var onWeather: ((Weather) -> Void)?
    private var calming: Task<Void, Never>?
    var onShowHidden: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    var onRenamed: ((FileItem, String) -> Void)?
    /// For the developer tools: called once rows are on screen.
    var onArrival: (() -> Void)?
    /// A folder was read, or could not be.
    var onSettled: (() -> Void)?
    var onTrashQuiet: (() -> Void)?
    var onEmptyTrash: (() -> Void)?

    private var stateView: NSView?
    private(set) var shownState: FolderState?
    private var topWithoutBars: NSLayoutConstraint!
    private var topWithBars: NSLayoutConstraint!
    private var isRestoringSelection = false
    private var renaming: (any Renaming)?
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

    init(model: BrowserModel, style: FolderStyle = Settings.style) {
        self.model = model
        self.style = style
        whole = Pane(model, isColumn: false)
        active = whole
        super.init(nibName: nil, bundle: nil)
        model.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var selectedItems: [FileItem] { active.selectedItems }
    private var panes: [Pane] { [whole] + columns.panes }
    private func pane(of table: Any?) -> Pane { (table as? FileTableView)?.pane ?? whole }

    // MARK: Views

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))

        setUp(whole)
        drops.onSpring = { [weak self] in self?.model.open($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(cutDidChange), name: FileClipboard.didChange, object: nil)
        addColumn(.name, "Name", width: 290, min: 160)
        addColumn(.modified, "Date Modified", width: 170, min: 90)
        addColumn(.size, "Size", width: 80, min: 60)
        addColumn(.kind, "Kind", width: 150, min: 80)
        table.sortDescriptors = [NSSortDescriptor(key: model.order.column.rawValue, ascending: model.order.ascending)]
        if !Settings.isEphemeral {
            table.autosaveName = "files"
            table.autosaveTableColumns = true
        }

        for bar in [projectBar, changesBar, filterBar] {
            bar.isHidden = true
            bars.addArrangedSubview(bar)
            bar.widthAnchor.constraint(equalTo: bars.widthAnchor).isActive = true
        }
        bars.orientation = .vertical
        bars.spacing = 0
        bars.setHuggingPriority(.required, for: .vertical)
        changesBar.onClose = { [weak self] in _ = self?.endFilter() }
        changesBar.onSeen = { NSApp.sendAction(#selector(BrowserWindowController.markAllSeen), to: nil, from: nil) }
        changesBar.onUnsee = { NSApp.sendAction(#selector(BrowserWindowController.takeBackSeen), to: nil, from: nil) }
        changesBar.onComments = { NSApp.sendAction(#selector(BrowserWindowController.copyComments), to: nil, from: nil) }
        changesBar.onScope = { [weak self] in self?.model.showChanges($0) }
        NotificationCenter.default.addObserver(self, selector: #selector(sizesDidChange), name: QuietSizes.didChange, object: nil)
        filterBar.onChange = { [weak self] in self?.model.setFilter($0, subfolders: $1) }
        filterBar.onClose = { [weak self] in _ = self?.endFilter() }
        filterBar.onOpen = { [weak self] in self?.table.onOpen?() }
        filterBar.onMoveDown = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(keyboardView)
            if table.selectedRow < 0 { selectFirst() }
        }
        // Rows pass below the glass of the toolbar, unless there are bars in between.
        topWithoutBars = whole.topAnchor.constraint(equalTo: view.topAnchor)
        topWithBars = whole.topAnchor.constraint(equalTo: bars.bottomAnchor)
        let noBars = bars.heightAnchor.constraint(equalToConstant: 0)
        noBars.priority = .init(1)
        columns.isHidden = true
        for child in [whole, columns, bars, progress, pathBar] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            topWithoutBars,
            bars.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bars.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bars.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            whole.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            whole.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            whole.bottomAnchor.constraint(equalTo: progress.topAnchor),
            columns.topAnchor.constraint(equalTo: bars.bottomAnchor), noBars,
            columns.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            columns.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            columns.bottomAnchor.constraint(equalTo: progress.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.bottomAnchor.constraint(equalTo: pathBar.topAnchor),
            pathBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            pathBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pathBar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func setUp(_ pane: Pane) {
        let table = pane.table
        table.floatsGroupRows = false
        table.style = .inset
        table.rowHeight = Theme.rowHeight
        table.backgroundColor = Theme.page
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
        table.isOnName = { [weak self, weak pane] point, row in
            guard let self, let pane, let cell = nameCell(row, in: pane) else { return false }
            return cell.isOnName(cell.convert(point, from: pane.table))
        }
        table.onDragEnd = { [weak self] in self?.drops.end() }
        pane.strip.onOpen = { [weak self, weak pane] in if let pane { self?.enter(pane) } }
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
        table.onFold = { [weak self] in self?.fold($0) ?? false }
        guard pane.isColumn else { return }
        table.headerView = nil
        table.backgroundColor = .clear
        table.setAccessibilityLabel("Files in \(PathTools.name(of: pane.path))")
        table.addTableColumn(NSTableColumn(identifier: .init(ItemOrder.Column.name.rawValue)))
        table.onFocus = { [weak self, weak pane] in if let pane { self?.enter(pane) } }
        configure?(table)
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
            view.window?.makeFirstResponder(keyboardView)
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
        if hadFocus, !isShown { view.window?.makeFirstResponder(keyboardView) }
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

    private func hideColumns(_ hidden: Set<ItemOrder.Column>) {
        let table = whole.table
        let changing = [ItemOrder.Column.kind, .size, .modified].compactMap { column in table.tableColumn(withIdentifier: .init(column.rawValue)).map { ($0, hidden.contains(column)) } }.filter { $0.isHidden != $1 }
        guard !changing.isEmpty, let name = table.tableColumn(withIdentifier: .init(ItemOrder.Column.name.rawValue)) else { return }
        // The table fits the names again when the column returns. When it goes, that isn't enough if
        // the columns were wider than the list, as they are beside the preview.
        let before = name.width
        for (column, isHidden) in changing { column.isHidden = isHidden }
        guard changing.contains(where: \.1) else { return }
        let columns = table.tableColumns.filter { !$0.isHidden }
        let others = columns.map { $0.width + table.intercellSpacing.width }.reduce(0, +) - name.width
        name.width = max(before, (table.enclosingScrollView?.contentSize.width ?? 0) - others - 20)
    }

    func updateBars() {
        projectBar.isHidden = model.project == nil
        changesBar.isHidden = model.changes == nil
        // Where each file is says more there, and needs the room. So do the words of a comment and what became of it.
        hideColumns(model.changes == nil ? [] : model.changes?.scope == .answers ? [.kind, .size, .modified] : [.kind])
        if let project = model.project { projectBar.show(project, status: model.status, worktrees: model.repository?.worktrees.count ?? 0, looked: model.kept?.look?.changes.count, shows: model.changes?.scope) }
        if let changes = model.changes {
            let count = Set(changes.items.map(\.path)).count
            let look = changes.scope.isKept ? model.kept?.look : nil, comments = Comments.shared.of(model.lookedRoot)
            let isCut = look.map { $0.isCut || $0.changes.count > 5_000 } ?? (model.status?.isTruncated == true)
            let choices = model.changeScopes.map { scope in
                let count: Int? = switch scope {
                case .sinceCommit: model.status?.changeCount
                case .lastHour, .lastDay: nil
                case .sinceLooked: model.kept?.look?.changes.count
                case .answers: comments.asked.count
                }
                return (scope, count)
            }
            // Without a folder that is tracked, the list itself says what this would be.
            let note = changes.scope == .sinceLooked && model.kept == nil ? "" : changes.isRunning ? "Looking…" : (isCut ? "Too many to list all. " : "") + changes.scope.note
            changesBar.show(changes.scope, of: choices, note: note, count: count, marked: look?.lastMarked ?? 0, comments: comments.open.count)
        }
        layoutBars()
        updateWeather()
    }

    /// Between two projects git takes a moment to answer. The sky waits for that, and does not clear up in between.
    private func updateWeather() {
        calming?.cancel()
        calming = nil
        let new = Weather(model.status)
        guard new == .still, model.status == nil, model.project?.isRepository == true else { onWeather?(new); return }
        calming = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { onWeather?(.still) }
        }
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
        whole.isQuietExpanded = false
        whole.path = model.path
        if showsColumns { arrangeColumns() } else { layOut(columns: false) }
        pathBar.show(path: model.path)
        keyboardView.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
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
        if showsColumns != active.isColumn || showsIcons != isGridShown { switchView() }
        let isAhead = active.isAhead
        switch change {
        case .slow:
            if isAhead { return }
            replaceRows([], selecting: [])
            updateBars()
            show(.loading)
            pathBar.show(counts: "")
            return
        case .arrived(let state):
            // Coming up out of a generated folder, it should be there to see.
            if model.quiet.contains(where: { state.selection.contains($0.key) }) { active.isQuietExpanded = true }
            updateBars()
            active.isAhead = false
            let selection = isAhead ? active.selectedKeys : state.selection, anchor = isAhead ? scrollAnchor() : nil
            replaceRows(makeRows(active), selecting: selection)
            if selectsFirst {
                selectsFirst = false
                // While steps wait, nothing is selected: Cmd-Delete typed behind them is not meant for what they only pass.
                if table.selectedRow < 0, active.stepsRight == 0 { selectFirst() }
            }
            keyboardView.layoutSubtreeIfNeeded()
            if isAhead {
                restore(anchor)
            } else if let offset = state.scrollOffset {
                scrollTo(offset)
            } else {
                scrollTo(topOffset)
                if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
            }
        case .filtered:
            if model.changes != nil, model.filterText.isEmpty, !filterBar.isHidden { showFilterBar(false) }
            updateBars()
            replaceRows(makeRows(active), selecting: active.selectedKeys)
            if table.selectedRow < 0, model.isFiltering || model.changes != nil { selectFirst() }
            scrollTo(topOffset)
        case .updated(let wanted):
            let anchor = scrollAnchor()
            updateBars()
            if let wanted, model.quiet.contains(where: { wanted.contains($0.key) }) { active.isQuietExpanded = true }
            // Finds that are still coming in would only flicker, and so would a folder that changes all the time.
            let change = { [self] in
                replaceRows(makeRows(active), selecting: wanted ?? active.selectedKeys)
                restore(anchor)
            }
            if model.search == nil, !model.isBusy { glide(change) } else { change() }
            if wanted != nil, let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        }
        showStateIfNeeded()
        updateCounts()
        updateFilterStatus()
        if active.isColumn { columns.arrange() }
        selectionChanged()
        if case .arrived = change {
            onSettled?()
            onArrival?()
            // Not from in here, where the model is still telling what it found.
            if active.stepsRight > 0 { Task { [weak self, pane = active] in self?.catchUp(pane) } }
        }
        if let name = renameWhenShown, selectedItems.map(\.name) == [name] {
            renameWhenShown = nil
            beginRename()
        }
    }

    private func selectFirst() {
        if let row = rows.firstIndex(where: { $0.item != nil }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }

    #if DEBUG || FXER_TOOLS
    func selectForTest(_ key: String) {
        if let row = rows.firstIndex(where: { $0.key == key }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }
    func enterForTest() { goRight() }
    var rowKeys: [String] { rows.map(\.key) }
    #endif

    private func makeRows(_ pane: Pane) -> [ListRow] {
        let model = pane.model
        pane.quiet = model.quiet
        guard model.changes != nil else {
            QuietSizes.shared.measure((showsColumns ? columns.panes : [whole]).flatMap { $0.quiet.map(\.path) })
            guard !model.quiet.isEmpty else { return model.items.map(ListRow.item) }
            return model.items.map(ListRow.item) + [.quiet] + (pane.isQuietExpanded ? model.quiet.map(ListRow.item) : [])
        }
        var made: [ListRow] = []
        for section in ChangeSection.allCases {
            let items = model.items.filter { $0.change?.section == section }
            // One group needs no telling apart, unless its name is news.
            if !items.isEmpty { made += (section == .recent ? [] : [.heading(section.title, count: items.count)]) + items.map(ListRow.item) }
        }
        return made
    }

    private func glide(_ change: () -> Void) {
        if isGridShown { return change() }
        let pane = active
        Motion.glide(pane.table, key: { pane.rows.indices.contains($0) ? pane.rows[$0].key : nil }, change)
    }

    private func replaceRows(_ new: [ListRow], selecting names: Set<String>, in pane: Pane? = nil) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        let pane = pane ?? active, table = pane.table
        pane.rows = new
        table.reloadData()
        let selection = names.isEmpty ? IndexSet() : IndexSet(new.indices.filter { names.contains(new[$0].key) })
        table.selectRowIndexes(selection, byExtendingSelection: false)
    }

    // MARK: Projects

    func projectDidChange() {
        updateBars()
        showDecorations()
    }

    private func showDecorations() { showsColumns ? columns.panes.forEach(showDecorations) : showDecorations(in: whole) }

    private func showDecorations(in pane: Pane) {
        if pane === whole, isGridShown { return grid.refresh() }
        pane.table.enumerateAvailableRowViews { _, row in
            if pane.rows.indices.contains(row), let item = pane.rows[row].item { nameCell(row, in: pane)?.show(item, decoration(for: item, in: pane)) }
        }
    }

    private func decoration(for item: FileItem, in pane: Pane) -> NameCell.Decoration {
        let git = pane.model.gitMark(for: item)
        let isQuiet = pane.quiet.contains { $0.key == item.key }
        return .init(change: git.kind, hasChangesInside: git.hasChangesInside, isIgnored: git.isIgnored || isQuiet, mayHaveStack: !isQuiet && item.change == nil,
                     leadsOn: pane.isColumn && item.isFolder)
    }

    private var isQuietSelected: Bool {
        table.selectedRow >= 0 && table.selectedRow < rows.count && rows[table.selectedRow].key == ListRow.quiet.key && table.selectedRowIndexes.count == 1
    }

    /// Right and left arrow, as in an outline. False when another row is selected.
    private func fold(_ isRight: Bool) -> Bool {
        if isQuietSelected, isRight || active.isQuietExpanded {
            if isRight != active.isQuietExpanded { toggleQuiet() }
            return true
        }
        guard active.isColumn else { return false }
        // A folder that is still being read has nothing selected yet, and a key that came early must not be lost:
        // the next one would then act a folder higher up than it was meant.
        let isEarly = active.stepsRight > 0 || active.selectsFirst && model.phase == .loading && rows.isEmpty
        switch (isRight, isEarly) {
        case (true, true): active.stepsRight += 1
        case (true, false): goRight()
        case (false, _) where active.stepsRight > 0:
            active.stepsRight -= 1
            if active.stepsRight == 0, model.phase == .ready, table.selectedRow < 0 { selectFirst() }
        case (false, _): model.goUp()
        }
        return true
    }

    func toggleQuietIfSelected() -> Bool {
        guard isQuietSelected else { return false }
        toggleQuiet()
        return true
    }

    func toggleQuiet() {
        active.isQuietExpanded.toggle()
        glide { replaceRows(makeRows(active), selecting: active.selectedKeys) }
        if active.isColumn { columns.arrange() }
        if active.isQuietExpanded, let row = rows.firstIndex(where: { $0.key == ListRow.quiet.key }) {
            table.scrollRowToVisible(min(rows.count - 1, row + 4))
        }
        updateCounts()
    }

    private func quietText(_ folders: [FileItem], isShort: Bool) -> String {
        let sizes = folders.map { QuietSizes.shared.size(of: $0.path) }
        let total = sizes.compactMap { $0?.bytes }.reduce(0, +), isFinal = sizes.allSatisfy { $0?.isFinal == true }
        let name = isShort ? "\(folders.count) generated" : folders.count == 1 ? "1 generated folder" : "\(folders.count) generated folders"
        return name + (isFinal ? " · " : isShort ? " · … " : " · measuring… ") + (isFinal || total > 0 ? total.formatted(.byteCount(style: .file)) : "")
    }

    @objc private func sizesDidChange() {
        for pane in panes where !pane.quiet.isEmpty { showSizes(in: pane) }
    }

    private func showSizes(in pane: Pane) {
        if pane === whole, isGridShown { return grid.refresh() }
        let table = pane.table
        for (row, entry) in pane.rows.enumerated().suffix(pane.quiet.count + 1) {
            if case .quiet = entry { (table.view(atColumn: -1, row: row, makeIfNecessary: false) as? QuietCell ?? quietCells.object(forKey: table)).map { fill($0, pane) } }
            else if !pane.isColumn, let item = entry.item, let cell = table.view(atColumn: table.column(withIdentifier: .init("size")), row: row, makeIfNecessary: false) as? DetailCell { cell.show(sizeText(item)) }
        }
    }

    private let quietCells = NSMapTable<NSTableView, QuietCell>.weakToWeakObjects()

    private func fill(_ cell: QuietCell, _ pane: Pane) {
        cell.show(quietText(pane.quiet, isShort: pane.isColumn), names: pane.quiet.map(\.name).joined(separator: ", "), isExpanded: pane.isQuietExpanded, isNarrow: pane.isColumn)
    }

    private func sizeText(_ item: FileItem) -> String {
        if let size = item.size { return size.formatted(.byteCount(style: .file)) }
        if item.isFolder, let known = QuietSizes.shared.size(of: item.path), known.isFinal { return known.bytes.formatted(.byteCount(style: .file)) }
        return "--"
    }

    // MARK: Renaming

    private func nameCell(_ row: Int, in pane: Pane? = nil) -> NameCell? {
        let pane = pane ?? active, table = pane.table
        guard pane.rows.indices.contains(row), pane.rows[row].item != nil else { return nil }
        return table.view(atColumn: table.column(withIdentifier: .init(ItemOrder.Column.name.rawValue)), row: row, makeIfNecessary: true) as? NameCell
    }

    func beginRename() {
        guard renaming == nil, selectedItems.count == 1, let item = selectedItems.first else { return }
        table.scrollRowToVisible(table.selectedRow)
        guard let cell: any Renaming = isGridShown ? grid.tile(at: table.selectedRow)?.tile : nameCell(table.selectedRow) else { return }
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

    @objc private func cutDidChange() { showDecorations() }

    // MARK: Keeping the scroll position

    /// The rows from the top of the visible part down, and how far into the first one the view starts.
    private func scrollAnchor() -> (names: [String], inset: CGFloat)? {
        let top = scroll.contentView.bounds.minY
        // At the very top, stay there, so new files above the first row are seen.
        guard top > topOffset + 1 else { return nil }
        let first = isGridShown ? grid.row(below: max(0, top)) : table.row(at: NSPoint(x: 10, y: max(0, top)))
        guard first >= 0, first < rows.count else { return nil }
        return (rows[first...].prefix(200).map(\.key), top - rect(ofRow: first).minY)
    }

    private func restore(_ anchor: (names: [String], inset: CGFloat)?) {
        guard let anchor else { return }
        let wanted = Set(anchor.names)
        var positions: [String: Int] = [:]
        for (index, item) in rows.enumerated() where wanted.contains(item.key) { positions[item.key] = index }
        guard let row = anchor.names.lazy.compactMap({ positions[$0] }).first else { return }
        scrollTo(rect(ofRow: row).minY + anchor.inset)
    }

    private func rect(ofRow row: Int) -> NSRect { isGridShown ? grid.rect(ofRow: row) : table.rect(ofRow: row) }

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
        case .failed where model.path == TrashPlace.path: show(.privateTrash)
        case .ready where rows.isEmpty && model.path == TrashPlace.path && !model.isFiltering: show(.emptyTrash)
        case .failed(let error): show(.failed(error))
        case .ready where rows.isEmpty && (model.search?.isRunning == true || model.changes?.isRunning == true): show(nil)
        case .ready where rows.isEmpty && model.changes?.scope.isKept == true && !model.isFiltering:
            let name = PathTools.name(of: model.lookedRoot)
            let state: FolderState = switch model.kept?.phase {
            case nil: .notKept(name)
            case .copying(let done, let total): .copying(name, done, total)
            case .unreadable: .keptUnreadable
            case .ready: model.changes?.scope == .answers ? .noAnswers : .allSeen
            }
            show(state)
        case .ready where rows.isEmpty && model.changes != nil && !model.isFiltering:
            show(model.changes?.scope != .sinceCommit ? .nothingRecent : model.status?.commit == nil ? .noCommits : .clean)
        case .ready where rows.isEmpty && model.isFiltering: show(.noMatches(model.filterText, canWiden: !model.includesSubfolders))
        case .ready where rows.isEmpty && active.isColumn && model.hiddenCount == 0: show(nil)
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
            },
            emptyTrash: { [weak self] in self?.onEmptyTrash?() },
            keep: { NSApp.sendAction(#selector(BrowserWindowController.keepTrack), to: nil, from: nil) },
            stopKeeping: { NSApp.sendAction(#selector(BrowserWindowController.stopKeepingTrack), to: nil, from: nil) }
        ))
        hosted.safeAreaRegions = [] // The bars above are already kept clear of.
        hosted.translatesAutoresizingMaskIntoConstraints = false
        if active.isColumn {
            active.addSubview(hosted)
            NSLayoutConstraint.activate([
                hosted.topAnchor.constraint(equalTo: active.topAnchor), hosted.bottomAnchor.constraint(equalTo: active.bottomAnchor),
                hosted.leadingAnchor.constraint(equalTo: active.scroll.leadingAnchor), hosted.trailingAnchor.constraint(equalTo: active.scroll.trailingAnchor),
            ])
            stateView = hosted
            return
        }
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
        // Rows, when some are selected: a file can have several, and each can be selected.
        let total = model.changes == nil ? model.items.count + model.quiet.count : selected > 0 ? model.items.count : Set(model.items.map(\.path)).count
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
        if table.clickedRow >= 0, table.clickedRow < rows.count, rows[table.clickedRow].item != nil { table.onOpen?() }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { pane(of: tableView).rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let pane = pane(of: tableView)
        guard let column, let kind = ItemOrder.Column(rawValue: column.identifier.rawValue) else { return wideCell(row, pane) }
        guard let item = pane.rows[row].item else { return nil }
        if kind == .name {
            let cell = tableView.makeView(withIdentifier: NameCell.id, owner: nil) as? NameCell ?? NameCell()
            cell.show(item, decoration(for: item, in: pane))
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
            cell.onToggle = { [weak self] in self?.toggleQuiet() }
            cell.onTrash = { [weak self] in self?.onTrashQuiet?() }
            quietCells.setObject(cell, forKey: table)
            fill(cell, pane)
            return cell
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

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .heading = pane(of: tableView).rows[row] { false } else { true }
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        column?.identifier.rawValue == ItemOrder.Column.name.rawValue ? pane(of: tableView).rows[row].item?.name : nil
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
        guard tableView === whole.table, let first = tableView.sortDescriptors.first, let key = first.key,
              let column = ItemOrder.Column(rawValue: key) else { return }
        let order = ItemOrder(column, ascending: first.ascending, foldersAlwaysFirst: model.order.foldersAlwaysFirst)
        allModels.forEach { $0.setOrder(order) }
    }

    func setFoldersFirst(_ wanted: Bool) {
        var order = model.order
        order.foldersAlwaysFirst = wanted
        allModels.forEach { $0.setOrder(order) }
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
        pane(of: tableView).rows[row].item.flatMap { $0.isDeleted ? nil : $0.url as NSURL }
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

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isRestoringSelection else { return }
        let pane = pane(of: notification.object)
        // A click in another column goes there first.
        if pane !== active { enter(pane) }
        guard pane === active else { return }
        updateCounts()
        selectionChanged()
    }

    private func selectionChanged() {
        if active.isColumn { showNext() }
        onSelectionChange?()
    }

    // MARK: Columns

    /// The tab's own model, and those of the columns beside the one in use.
    var allModels: [BrowserModel] { [model] + columns.panes.map(\.model).filter { $0 !== model } }

    private var selectsFirst: Bool {
        get { active.selectsFirst }
        set { active.selectsFirst = newValue }
    }

    func setStyle(_ wanted: FolderStyle) {
        guard wanted != style else { return }
        style = wanted
        Settings.style = wanted
        pathBar.showsSize = showsIcons
        guard showsColumns != active.isColumn || showsIcons != isGridShown, model.phase != .loading else { return }
        let selection = active.selectedKeys
        switchView()
        if model.quiet.contains(where: { selection.contains($0.key) }) { active.isQuietExpanded = true }
        replaceRows(makeRows(active), selecting: selection)
        if let row = table.selectedRowIndexes.first { table.scrollRowToVisible(row) }
        showStateIfNeeded()
        if active.isColumn { columns.arrange() }
        selectionChanged()
    }

    /// Between the list and columns, with the same folder and the same rows.
    private func switchView() {
        let old = active
        show(nil)
        if showsColumns { arrangeColumns() } else { layOut(columns: false) }
        if active !== old {
            active.isAhead = false
            replaceRows(old.rows, selecting: old.selectedKeys)
        }
    }

    // MARK: Icons

    private func makeGrid() -> IconGrid {
        let made = IconGrid(for: whole.table)
        made.decoration = { [weak self] item in
            guard let self else { return .init() }
            return decoration(for: item, in: whole)
        }
        made.quietText = { [weak self] in
            guard let self else { return ("", "", false) }
            return (quietText(whole.quiet, isShort: true), whole.quiet.map(\.name).joined(separator: ", "), whole.isQuietExpanded)
        }
        made.onQuiet = { [weak self] in self?.toggleQuiet() }
        made.validate = { [weak self] info, row in
            guard let self, model.phase == .ready, model.changes == nil else { return [] }
            let folder = row.flatMap { self.rows[$0].item?.path } ?? whole.path
            return drops.validate(info, onto: folder, springs: folder != whole.path)
        }
        made.accept = { [weak self] info, row in
            guard let self, model.phase == .ready, let request = drops.accept(info, onto: row.flatMap { self.rows.indices.contains($0) ? self.rows[$0].item?.path : nil } ?? whole.path) else { return false }
            onDrop?(request)
            return true
        }
        let scroll = made.scroll
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll, positioned: .above, relativeTo: whole)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: whole.topAnchor), scroll.bottomAnchor.constraint(equalTo: whole.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: whole.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: whole.trailingAnchor),
        ])
        NotificationCenter.default.addObserver(self, selector: #selector(iconSizeDidChange), name: Settings.iconSizeDidChange, object: nil)
        view.layoutSubtreeIfNeeded()
        return made
    }

    /// What was at the top stays there while the pictures grow.
    @objc private func iconSizeDidChange() {
        guard isGridShown else { return grid.resize() }
        let anchor = scrollAnchor()
        grid.resize()
        grid.layoutSubtreeIfNeeded()
        restore(anchor)
    }

    private func showGrid(_ shows: Bool) {
        guard shows != isGridShown else { return }
        // Asked for before it counts as shown, or making it would ask for itself.
        let grid = shows || isGridShown ? grid : nil
        isGridShown = shows
        grid?.scroll.isHidden = !shows
        whole.table.grid = shows ? grid : nil
        whole.isHidden = shows
        if shows, let grid {
            grid.resize()
            grid.reloadData()
            grid.follow(selection: whole.table.selectedRowIndexes)
            grid.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
        } else {
            // It was hidden, and may be scrolled anywhere.
            let chosen = whole.table.selectedRowIndexes
            whole.table.reloadData()
            whole.table.selectRowIndexes(chosen, byExtendingSelection: false)
        }
        view.window?.recalculateKeyViewLoop()
    }

    private func layOut(columns shows: Bool) {
        let hadFocus = hasFocus
        columns.isHidden = !shows
        showGrid(showsIcons && !shows)
        whole.isHidden = shows || isGridShown
        pathBar.showsSize = isGridShown
        if !shows {
            nextTask?.cancel()
            active = whole
            whole.path = model.path
            if let first = columns.panes.first { firstColumn = first.path }
            columns.panes.forEach { $0.stop(sparing: model) }
            columns.show([], active: nil, preview: nil, needsPreview: false)
            columnPreview.stop()
            // The columns are gone, and with them the way that Tab took through them.
            view.window?.recalculateKeyViewLoop()
            if hadFocus { view.window?.makeFirstResponder(keyboardView) }
        }
    }

    /// The files have the keyboard, and not the sidebar or a bar.
    var hasKeyboard: Bool { view.window?.firstResponder === keyboardView }

    private var hasFocus: Bool {
        guard let first = view.window?.firstResponder as? NSView else { return false }
        return isGridShown && first === grid || panes.contains { first === $0.table }
    }

    private func newColumn(_ model: BrowserModel) -> Pane {
        let pane = Pane(model, isColumn: true)
        setUp(pane)
        return pane
    }

    private func newColumn(at path: String) -> Pane {
        let pane = newColumn(BrowserModel(path: path))
        runAlone(pane)
        return pane
    }

    private func runAlone(_ pane: Pane) { pane.runAlone { [weak self] in self?.columnDidChange($0) } }

    /// Finds the column for the folder now open, or makes one, with those before it where they are known.
    private func arrangeColumns() {
        let path = model.path, hadFocus = hasFocus
        var list = columns.panes
        nextTask?.cancel()
        list.forEach { $0.stepsRight = 0 }
        show(nil)
        if list.isEmpty, let start = firstColumn, path.hasPrefix(start == "/" ? "/" : start + "/") { list = [newColumn(at: start)] }
        firstColumn = nil
        if !list.contains(where: { $0.path == path }) {
            if let last = list.lastIndex(where: { path.hasPrefix($0.path == "/" ? "/" : $0.path + "/") }) {
                // Deeper: everything on the way there.
                list[(last + 1)...].forEach { $0.stop(sparing: model) }
                list = Array(list[...last])
                var parts = path.dropFirst(list[last].path.count).split(separator: "/").map(String.init)
                while !parts.isEmpty {
                    let before = list[list.count - 1], name = parts.removeFirst()
                    select(name, in: before)
                    list.append(newColumn(at: (before.path == "/" ? "" : before.path) + "/" + name))
                }
            } else if let first = list.first, PathTools.parent(of: first.path) == path {
                list.insert(newColumn(at: path), at: 0)
            } else {
                list.forEach { $0.stop(sparing: model) }
                list = [newColumn(at: path)]
            }
        }
        let index = list.firstIndex { $0.path == path }!
        // One more may stay, the folder just left. What followed that no longer belongs to the selection.
        if list.count > index + 2 { list[(index + 2)...].forEach { $0.stop(sparing: model) }; list = Array(list[...(index + 1)]) }
        let next = list[index], old = active
        active = next
        next.isAhead = !next.rows.isEmpty
        next.activate(with: model)
        if old !== next, old.isColumn, list.contains(where: { $0 === old }) { runAlone(old) }
        if next.isAhead {
            let wanted = model.history.current.view.selection
            if next.quiet.contains(where: { wanted.contains($0.key) }), !next.isQuietExpanded {
                next.isQuietExpanded = true
                next.rows += next.quiet.map(ListRow.item)
                next.table.reloadData()
            }
            restore(selection: wanted, in: next)
        }
        layOut(columns: true)
        // The preview keeps its place, and follows in a moment.
        columns.show(list, active: next, preview: isPreviewed?() == true ? nil : columns.preview, needsPreview: false)
        view.window?.recalculateKeyViewLoop()
        if hadFocus { view.window?.makeFirstResponder(next.table) }
    }

    private func restore(selection names: Set<String>, in pane: Pane) {
        isRestoringSelection = true
        defer { isRestoringSelection = false }
        let found = IndexSet(pane.rows.indices.filter { names.contains(pane.rows[$0].key) })
        if found != pane.table.selectedRowIndexes { pane.table.selectRowIndexes(found, byExtendingSelection: false) }
        if let row = found.first { pane.table.scrollRowToVisible(row) }
    }

    /// The step on the way to the open folder, also once the rows are there.
    private func select(_ name: String, in pane: Pane) {
        pane.leadsTo = name
        restore(selection: [name], in: pane)
    }

    /// A column beside the one in use has news.
    private func columnDidChange(_ pane: Pane) {
        guard columns.panes.contains(where: { $0 === pane }), pane !== active else { return }
        let selection = pane.selectedKeys.isEmpty ? Set([pane.leadsTo].compactMap(\.self)) : pane.selectedKeys
        if pane.model.quiet.contains(where: { selection.contains($0.key) }) { pane.isQuietExpanded = true }
        let isFirst = pane.rows.isEmpty, top = pane.scroll.contentView.bounds.origin
        let new = makeRows(pane)
        if new.map(\.key) != pane.rows.map(\.key) || new.compactMap(\.item) != pane.rows.compactMap(\.item) {
            replaceRows(new, selecting: selection, in: pane)
            columns.arrange()
            if isFirst, let row = pane.table.selectedRowIndexes.first { pane.table.scrollRowToVisible(row) } else if !isFirst { pane.scroll.contentView.scroll(to: top) }
        } else {
            showDecorations(in: pane)
        }
        pane.sayWhy()
    }

    /// After a click or Tab in another column.
    private func enter(_ pane: Pane) {
        guard pane !== active, pane.isColumn, columns.panes.contains(where: { $0 === pane }) else { return }
        renaming?.endEditing(nil)
        model.open(pane.path, selecting: pane.selectedKeys)
    }

    /// The right arrow: into the selected folder, to its first item.
    private func goRight() {
        guard let folder = selectedItems.first, selectedItems.count == 1, folder.isFolder else { return }
        let ready = columns.panes.first { $0.path == folder.path }
        if let first = ready?.rows.first(where: { $0.item != nil }), ready?.selectedKeys.isEmpty == true {
            model.open(folder.path, selecting: [first.key])
        } else if let ready, !ready.rows.isEmpty {
            model.open(folder.path, selecting: ready.selectedKeys)
        } else {
            model.open(folder.path)
            active.selectsFirst = true
        }
    }

    /// Right arrows are waiting, so this folder is only passed through.
    var isPassing: Bool { active.stepsRight > 0 }

    /// Takes the steps that were asked for while the folder was being read.
    private func catchUp(_ pane: Pane) {
        var steps = pane.stepsRight
        pane.stepsRight = 0
        // Whoever has selected something meanwhile wants to stay.
        guard steps > 0, pane === active, model.phase == .ready, table.selectedRow < 0 else { return }
        selectFirst()
        while steps > 0 {
            let before = active
            goRight()
            steps -= 1
            guard active !== before else { return } // At a file, or at the end.
            if active.selectsFirst { return active.stepsRight = steps }
        }
    }

    /// Beside the column in use: what is in the selected folder, or a preview of the selected file.
    private func showNext() {
        nextTask?.cancel()
        // Holding an arrow key down passes many folders, and needs none of them.
        nextTask = Task {
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, active.isColumn else { return }
            showNextNow()
        }
    }

    func showNextNow() {
        guard let index = columns.panes.firstIndex(where: { $0 === active }) else { return }
        let before = Array(columns.panes[...index]), after = columns.panes[(index + 1)...]
        let item = selectedItems.count == 1 ? selectedItems[0] : nil
        let folder = item.flatMap { $0.isFolder ? $0.path : nil }
        let preview: NSView? = isPreviewed?() == true ? nil : columnPreview, isFile = item != nil && folder == nil
        if preview == nil { columnPreview.stop() } else { columnPreview.show(item, in: model.project?.root, count: selectedItems.count, reviewed: model.lookedRoot) }
        if let folder, let next = after.first, next.path == folder {
            after.dropFirst().forEach { $0.stop(sparing: model) }
            columns.show(before + [next], active: active, preview: preview, needsPreview: false)
        } else {
            after.forEach { $0.stop(sparing: model) }
            columns.show(before + (folder.map { [newColumn(at: $0)] } ?? []), active: active, preview: preview, needsPreview: isFile)
        }
        view.window?.recalculateKeyViewLoop()
    }

    /// The tab is closing.
    func stop() {
        nextTask?.cancel()
        calming?.cancel()
        columns.panes.forEach { $0.stop(sparing: model) }
        columnPreview.stop()
    }
}
