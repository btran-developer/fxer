import AppKit
import FXCore

/// The rows of one folder, the messages shown when there are none, and the path bar.
///
/// It puts the parts together and says when each has its turn. The parts don't know it, and hardly each other:
/// `TableRows` answers the tables, `IconsPlace` has the icons, `ColumnBrowser` the columns, `FolderBars` what is above and `FolderMessage` what stands in for the rows.
/// Another way to show the same rows is a `RowsView` that `seen` names, with a part of its own that puts it in its place.
final class FileListViewController: NSViewController, BrowserModelDelegate, ColumnsHost {
    let model: BrowserModel
    /// The whole list, for when there are no columns.
    let whole: Pane
    /// Where the work happens: the whole list, or one of the columns.
    var active: Pane
    var table: FileTableView { active.table }
    let tables: TableRows
    private let icons: IconsPlace
    let storage: StoragePlace
    private lazy var browser = ColumnBrowser(model, in: self)
    private let bars = FolderBars()
    private let message = FolderMessage()
    /// Whatever shows the rows now.
    private var seen: any RowsView { icons.isShown ? icons.grid : active }
    /// What has the keyboard when the files have it.
    var keyboardView: NSView { storage.isShown ? storage.view.keyboardView : seen.keyboardView }
    private var rows: [ListRow] { active.rows }

    var grid: IconGrid { icons.grid }
    var isGridShown: Bool { icons.isShown }
    /// Nil while it doesn't show.
    var storageView: StorageView? { storage.isShown ? storage.view : nil }
    var columns: ColumnsView { browser.view }
    var columnPreview: PreviewView { browser.preview }
    var projectBar: ProjectBar { bars.project }
    var changesBar: ChangesBar { bars.changes }
    var filterBar: FilterBar { bars.filter }
    var shownState: FolderState? { message.state }

    /// Chosen for this tab.
    private(set) var style: FolderStyle
    /// What changed and finds from subfolders come from many places, so those are always a list.
    private var isAlwaysList: Bool { model.changes != nil || model.search != nil }
    var showsColumns: Bool { style == .columns && !isAlwaysList }
    var showsIcons: Bool { style == .icons && !isAlwaysList }
    var showsStorage: Bool { style == .storage && !isAlwaysList }
    /// What takes up the space, made when somebody first asks for it.
    var onStorage: ((StorageView) -> Void)?
    /// The keys and clicks of every table lead to the same actions.
    var configure: ((FileTableView) -> Void)? { didSet { configure?(whole.table) } }
    /// Whether a file is already shown beside the list.
    var isPreviewed: (() -> Bool)?
    private(set) lazy var pathBar = PathBar(bars.changes.foot)
    private lazy var listColumns = ListColumns(whole.table, in: whole.scroll)
    private let progress = ProgressStrip()
    var onLocationChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    /// What git says has changed.
    var onWeather: ((Weather) -> Void)?
    var onShowHidden: (() -> Void)?
    var onDrop: ((Request) -> Void)?
    var onRenamed: ((FileItem, String) -> Void)?
    /// For the developer tools: called once rows are on screen.
    var onArrival: (() -> Void)?
    /// A folder was read, or could not be.
    var onSettled: (() -> Void)?
    /// What is known about the project changed.
    var onProject: (() -> Void)?
    var onTrashQuiet: (() -> Void)?
    var onEmptyTrash: (() -> Void)?

    private var topWithoutBars: NSLayoutConstraint!
    private var topWithBars: NSLayoutConstraint!
    private var renaming: (any Renaming)?
    private var hasDeferredUpdate = false
    private var renameWhenShown: String?

    init(model: BrowserModel, style: FolderStyle = Settings.style) {
        self.model = model
        self.style = style
        whole = Pane(model, isColumn: false)
        active = whole
        tables = TableRows(model, whole: whole)
        icons = IconsPlace(model, over: whole, drops: tables.drops)
        storage = StoragePlace(model)
        super.init(nibName: nil, bundle: nil)
        model.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// What every action works on. With the storage view there are no rows behind it, so that nothing hidden can be meant.
    var selectedItems: [FileItem] { storage.isShown ? storage.selectedItems : active.selectedItems }
    private var panes: [Pane] { [whole] + browser.panes }

    // MARK: Views

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 760, height: 520))
        connect()
        setUp(whole)
        tables.addColumns()
        NotificationCenter.default.addObserver(self, selector: #selector(cutDidChange), name: FileClipboard.didChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(sizesDidChange), name: QuietSizes.didChange, object: nil)

        // Rows pass below the glass of the toolbar, unless there are bars in between.
        topWithoutBars = whole.topAnchor.constraint(equalTo: view.topAnchor)
        topWithBars = whole.topAnchor.constraint(equalTo: bars.view.bottomAnchor)
        let noBars = bars.view.heightAnchor.constraint(equalToConstant: 0)
        noBars.priority = .init(1)
        columns.isHidden = true
        for child in [whole, columns, bars.view, progress, pathBar] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        NSLayoutConstraint.activate([
            topWithoutBars,
            bars.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            bars.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bars.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            whole.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            whole.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            whole.bottomAnchor.constraint(equalTo: progress.topAnchor),
            columns.topAnchor.constraint(equalTo: bars.view.bottomAnchor), noBars,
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

    /// What each part leads to.
    private func connect() {
        tables.onSelect = { [weak self] in self?.selected(in: $0) }
        tables.onSort = { [weak self] order in self?.allModels.forEach { $0.setOrder(order) } }
        tables.onToggleQuiet = { [weak self] in self?.toggleQuiet() }
        tables.onTrashQuiet = { [weak self] in self?.onTrashQuiet?() }
        tables.onDrop = { [weak self] in self?.onDrop?($0) }
        icons.onToggleQuiet = { [weak self] in self?.toggleQuiet() }
        icons.onDrop = { [weak self] in self?.onDrop?($0) }

        bars.onProject = { [weak self] in self?.onProject?() }
        bars.onWeather = { [weak self] in self?.onWeather?($0) }
        changesBar.onClose = { [weak self] in _ = self?.endFilter() }
        changesBar.onScope = { [weak self] in self?.model.showChanges($0) }
        filterBar.onChange = { [weak self] in self?.model.setFilter($0, subfolders: $1) }
        filterBar.onClose = { [weak self] in _ = self?.endFilter() }
        filterBar.onOpen = { [weak self] in self?.table.onOpen?() }
        filterBar.onMoveDown = { [weak self] in
            guard let self else { return }
            view.window?.makeFirstResponder(keyboardView)
            if table.selectedRow < 0 { active.selectFirst() }
        }

        storage.onMake = { [weak self] in self?.setUp($0) }
        storage.onSelect = { [weak self] in self?.storageSelected() }
        message.onShowHidden = { [weak self] in self?.onShowHidden?() }
        message.onGoToNearest = { [weak self] in self?.goToNearest() }
        message.onRetry = { [weak self] in self?.model.refresh() }
        message.onWiden = { [weak self] in
            guard let self else { return }
            filterBar.subfolders.state = .on
            model.setFilter(filterBar.field.stringValue, subfolders: true)
        }
        message.onEmptyTrash = { [weak self] in self?.onEmptyTrash?() }
    }

    func setUp(_ pane: Pane) {
        tables.setUp(pane)
        let table = pane.table
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.action = #selector(clicked)
        table.onFold = { [weak self] in self?.fold($0) ?? false }
        pane.strip.onOpen = { [weak self, weak pane] in if let pane { self?.browser.enter(pane) } }
        guard pane.isColumn else { return }
        table.onFocus = { [weak self, weak pane] in if let pane { self?.browser.enter(pane) } }
        configure?(table)
    }

    private func goToNearest() { model.open(PathTools.nearestExistingFolder(to: model.path)) }

    /// Where the columns are, and never both.
    private func setUp(_ made: StorageView) {
        made.onFooter = { [weak self] _ in self?.updateCounts() }
        made.onRetry = { [weak self] in self?.countAgain(); self?.model.refresh() }
        made.onGoToNearest = { [weak self] in self?.goToNearest() }
        onStorage?(made)
        made.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(made, positioned: .above, relativeTo: columns)
        NSLayoutConstraint.activate([
            made.topAnchor.constraint(equalTo: bars.view.bottomAnchor), made.bottomAnchor.constraint(equalTo: progress.topAnchor),
            made.leadingAnchor.constraint(equalTo: view.leadingAnchor), made.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        view.layoutSubtreeIfNeeded()
    }

    private func storageSelected() {
        // Rows come from anywhere below, so the way to the one that is chosen is worth saying.
        let one = selectedItems.count == 1 ? selectedItems[0] : nil
        pathBar.show(path: one.flatMap { $0.isFolder ? $0.path : PathTools.parent(of: $0.path) } ?? model.path)
        updateCounts()
        selectionChanged()
    }

    /// Only somebody who asks gets a new count.
    func countAgain() { storage.countAgain() }
    var isCounting: Bool { storage.isCounting }

    /// The folded row opens with a single click, anywhere on it.
    @objc private func clicked() {
        guard table.clickedRow >= 0, table.clickedRow < rows.count, case .quiet = rows[table.clickedRow] else { return }
        toggleQuiet()
    }

    @objc private func doubleClicked() {
        if table.clickedRow >= 0, table.clickedRow < rows.count, rows[table.clickedRow].item != nil { table.onOpen?() }
    }

    /// The tab is closing.
    func stop() {
        bars.stop()
        browser.stop()
        storage.stop()
    }

    // MARK: Filtering

    func beginFilter() {
        guard !storage.isShown else { return }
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
        active.scrollToSelection()
        return true
    }

    private func showFilterBar(_ isShown: Bool) {
        let hadFocus = filterBar.field.currentEditor() != nil
        filterBar.reset()
        filterBar.isHidden = !isShown
        filterBar.subfolders.isHidden = model.changes != nil
        layoutBars()
        if hadFocus, !isShown { view.window?.makeFirstResponder(keyboardView) }
        bars.updateMatches(model)
    }

    private func layoutBars() {
        let hasBars = bars.hasAny
        guard hasBars != topWithBars.isActive || view.needsLayout else { return view.layoutSubtreeIfNeeded() }
        (hasBars ? topWithoutBars : topWithBars).isActive = false
        (hasBars ? topWithBars : topWithoutBars).isActive = true
        view.layoutSubtreeIfNeeded()
        view.window?.recalculateKeyViewLoop()
    }

    /// Beside the code in the focused layout: names, folders and letters, and only the bars that a review needs.
    var isNarrow = false {
        didSet {
            guard isNarrow != oldValue else { return }
            let name = whole.table.tableColumns.first
            if isNarrow {
                // Also not when somebody quits in it.
                whole.table.autosaveTableColumns = false
                usual = (whole.table.headerView, name?.width ?? 0)
                whole.table.headerView = nil
            } else {
                whole.table.headerView = usual?.header
                whole.table.headerView?.isHidden = shownState != nil
            }
            listColumns.isFilled = isNarrow
            bars.isNarrow = isNarrow
            pathBar.isNarrow = isNarrow
            updateBars()
        }
    }
    private var usual: (header: NSTableHeaderView?, name: CGFloat)?
    /// How far the rows are scrolled, for somebody who comes back to them.
    var scrolled: CGFloat { whole.scroll.contentView.bounds.minY }

    /// Once the list has its width again: the names as wide as somebody made them, the same rows on show, and the selected one among them.
    func restore(scrolled offset: CGFloat) {
        if !isNarrow, let name = whole.table.tableColumns.first, let usual {
            let width = min(usual.name, name.width)
            // This reads what macOS noted last, which can be older widths.
            if whole.table.autosaveName != nil { whole.table.autosaveTableColumns = true }
            name.width = width
        }
        whole.scrollTo(offset)
        whole.scrollToSelection()
    }

    func updateBars() {
        // Where each file is says more there, and needs the room. So do the words of a comment and what became of it.
        listColumns.unwanted = isNarrow ? [.kind, .size, .modified] : model.changes == nil ? [] : model.changes?.scope == .answers || model.changes?.scope == .branch ? [.kind, .size, .modified] : [.kind]
        listColumns.hasLines = !isNarrow && model.changes?.scope == .branch
        // Back at once after the focused layout, or the list, and with it what makes room in a narrow window, would have another least width than before.
        filterBar.subfolders.isHidden = isNarrow || (model.changes != nil && !filterBar.isHidden)
        bars.update(model)
        layoutBars()
        bars.updateWeather(model)
    }

    // MARK: Model changes

    func currentViewState() -> NavigationHistory.ViewState {
        if storage.isShown { return .init(selection: storage.names) }
        return         .init(selection: Set(selectedItems.map(\.key)), scrollOffset: seen.scroll.contentView.bounds.minY)
    }

    func locationDidChange() {
        if !filterBar.isHidden { showFilterBar(false) }
        whole.isQuietExpanded = false
        whole.path = model.path
        if showsColumns { browser.arrange() } else { showWhole() }
        storage.arrive()
        pathBar.show(path: model.path)
        keyboardView.setAccessibilityLabel("Files in \(PathTools.name(of: model.path))")
        onLocationChange?()
    }

    func contentDidChange(_ change: BrowserModel.Change) {
        if case .arrived = change, model.phase == .ready { StoragePlace.wasRead(model.path) }
        if renaming != nil {
            // Live updates wait until the name is typed. Going elsewhere abandons it.
            switch change {
            case .updated, .filtered: hasDeferredUpdate = true; return
            default: break
            }
            renaming?.endEditing(nil)
        }
        if isOtherView { switchView() }
        if storage.isShown { return contentDidChangeBehindStorage(change) }
        let isAhead = active.isAhead
        switch change {
        case .slow:
            if isAhead { return }
            active.show([], selecting: [])
            updateBars()
            show(.loading)
            pathBar.show(counts: "")
            return
        case .arrived(let state):
            // Coming up out of a generated folder, it should be there to see.
            if model.quiet.contains(where: { state.selection.contains($0.key) }) { active.isQuietExpanded = true }
            updateBars()
            active.isAhead = false
            let selection = isAhead ? active.selectedKeys : state.selection, anchor = isAhead ? seen.scrollAnchor(in: rows) : nil
            active.show(makeRows(active), selecting: selection)
            if active.selectsFirst {
                active.selectsFirst = false
                // While steps wait, nothing is selected: Cmd-Delete typed behind them is not meant for what they only pass.
                if table.selectedRow < 0, active.stepsRight == 0 { active.selectFirst() }
            }
            keyboardView.layoutSubtreeIfNeeded()
            if isAhead {
                seen.restore(anchor, in: rows)
            } else if let offset = state.scrollOffset {
                seen.scrollTo(offset)
            } else {
                seen.scrollTo(seen.topOffset)
                active.scrollToSelection()
            }
        case .filtered:
            if model.changes != nil, model.filterText.isEmpty, !filterBar.isHidden { showFilterBar(false) }
            updateBars()
            active.show(makeRows(active), selecting: active.selectedKeys)
            if table.selectedRow < 0, model.isFiltering || model.changes != nil { active.selectFirst() }
            seen.scrollTo(seen.topOffset)
        case .updated(let wanted):
            let anchor = seen.scrollAnchor(in: rows)
            updateBars()
            if let wanted, model.quiet.contains(where: { wanted.contains($0.key) }) { active.isQuietExpanded = true }
            // Finds that are still coming in would only flicker, and so would a folder that changes all the time.
            let change = { [self] in
                let new = makeRows(active)
                active.show(new, selecting: wanted ?? active.selectedKeys(in: new))
                seen.restore(anchor, in: rows)
            }
            if model.search == nil, !model.isBusy { glide(change) } else { change() }
            if wanted != nil { active.scrollToSelection() }
        }
        showMessage()
        updateCounts()
        bars.updateMatches(model)
        if active.isColumn { columns.arrange() }
        selectionChanged()
        if case .arrived = change {
            onSettled?()
            onArrival?()
            // Not from in here, where the model is still telling what it found.
            if active.stepsRight > 0 { Task { [weak self, pane = active] in self?.browser.catchUp(pane) } }
        }
        if let name = renameWhenShown, selectedItems.map(\.name) == [name] {
            renameWhenShown = nil
            beginRename()
        }
    }

    /// The list has no rows then, or a hidden one could be what an action finds selected.
    private func contentDidChangeBehindStorage(_ change: BrowserModel.Change) {
        active.show([], selecting: [])
        // Whoever ended a list of changes ended its filter, too.
        if !filterBar.isHidden { showFilterBar(false) }
        updateBars()
        clearMessage()
        if case .slow = change { return }
        storage.folderWasRead()
        updateCounts()
        guard case .arrived = change else { return }
        selectionChanged()
        onSettled?()
        onArrival?()
    }

    #if DEBUG || FXER_TOOLS
    func selectForTest(_ key: String) {
        if let row = rows.firstIndex(where: { $0.key == key }) { table.selectRowIndexes([row], byExtendingSelection: false) }
    }
    func enterForTest() { browser.goRight() }
    var rowKeys: [String] { rows.map(\.key) }
    #endif

    /// Those of a pane, and the generated folders in view are measured.
    func makeRows(_ pane: Pane) -> [ListRow] {
        let made = pane.makeRows()
        if pane.model.changes == nil { QuietSizes.shared.measure((showsColumns ? browser.panes : [whole]).flatMap { $0.quiet.map(\.path) }) }
        return made
    }

    private func glide(_ change: () -> Void) {
        if icons.isShown { return change() }
        let pane = active
        Motion.glide(pane.table, key: { pane.rows.indices.contains($0) ? pane.rows[$0].key : nil }, change)
    }

    // MARK: Marks and generated folders

    func projectDidChange() {
        updateBars()
        refresh()
    }

    private func refresh() { if storage.isShown { return }; showsColumns ? browser.panes.forEach { $0.refresh() } : icons.isShown ? icons.grid.refresh() : whole.refresh() }

    @objc private func cutDidChange() { refresh() }

    @objc private func sizesDidChange() {
        for pane in panes where !pane.quiet.isEmpty && !storage.isShown {
            if pane === whole, icons.isShown { icons.grid.refresh() } else { tables.showSizes(in: pane) }
        }
    }

    /// Right and left arrow, as in an outline. False when they mean nothing here.
    private func fold(_ isRight: Bool) -> Bool {
        if active.isQuietSelected, isRight || active.isQuietExpanded {
            if isRight != active.isQuietExpanded { toggleQuiet() }
            return true
        }
        return browser.step(right: isRight)
    }

    func toggleQuietIfSelected() -> Bool {
        guard active.isQuietSelected else { return false }
        toggleQuiet()
        return true
    }

    func toggleQuiet() {
        active.isQuietExpanded.toggle()
        glide { active.show(makeRows(active), selecting: active.selectedKeys) }
        if active.isColumn { columns.arrange() }
        if active.isQuietExpanded, let row = rows.firstIndex(where: { $0.key == ListRow.quiet.key }) {
            table.scrollRowToVisible(min(rows.count - 1, row + 4))
        }
        updateCounts()
    }

    // MARK: Renaming

    func beginRename() {
        guard renaming == nil, !storage.isShown, selectedItems.count == 1, let item = selectedItems.first else { return }
        table.scrollRowToVisible(table.selectedRow)
        guard let cell = seen.renaming(ofRow: table.selectedRow) else { return }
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

    // MARK: Messages and counts

    private func showMessage() { show(FolderState(model, hasRows: !rows.isEmpty, isColumn: active.isColumn)) }
    func clearMessage() { show(nil) }

    private func show(_ state: FolderState?) {
        table.headerView?.isHidden = state != nil
        message.show(state, folder: PathTools.name(of: model.path)) { hosted in
            if active.isColumn {
                active.addSubview(hosted)
                return [
                    hosted.topAnchor.constraint(equalTo: active.topAnchor), hosted.bottomAnchor.constraint(equalTo: active.bottomAnchor),
                    hosted.leadingAnchor.constraint(equalTo: active.scroll.leadingAnchor), hosted.trailingAnchor.constraint(equalTo: active.scroll.trailingAnchor),
                ]
            }
            view.addSubview(hosted)
            return [
                hosted.topAnchor.constraint(equalTo: topWithBars.isActive ? bars.view.bottomAnchor : view.safeAreaLayoutGuide.topAnchor),
                hosted.leadingAnchor.constraint(equalTo: view.leadingAnchor), hosted.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                hosted.bottomAnchor.constraint(equalTo: pathBar.topAnchor),
            ]
        }
    }

    private func updateCounts() {
        if storage.isShown { return pathBar.show(counts: storage.view.footer) }
        guard model.phase == .ready else { return pathBar.show(counts: "") }
        // Files, not rows: one that is staged and changed again has two. In Check the Answers each comment is a row of its own, and those are what
        // somebody selects there.
        let files = model.changes == nil ? selectedItems : selectedItems.eachOnce, isAnswers = model.changes?.scope == .answers
        let selected = isAnswers ? selectedItems.count : files.count
        let total = model.changes == nil ? model.items.count + model.quiet.count : isAnswers && selected > 0 ? model.items.count : model.items.eachOnce.count
        if selected > 0 {
            let size = files.compactMap(\.size).reduce(0, +)
            let suffix = size > 0 ? " · " + size.formatted(.byteCount(style: .file)) : ""
            let short = "\(selected.formatted()) of \(total.formatted())"
            pathBar.show(counts: short + " selected" + suffix, short: short)
        } else {
            pathBar.show(counts: total == 1 ? "1 item" : "\(total.formatted()) items")
        }
    }

    // MARK: Selecting and sorting

    private func selected(in pane: Pane) {
        // A click in another column goes there first.
        if pane !== active { browser.enter(pane) }
        guard pane === active else { return }
        updateCounts()
        selectionChanged()
    }

    private func selectionChanged() {
        if active.isColumn { browser.showNext() }
        onSelectionChange?()
    }

    /// The tab's own model, and those of the columns beside the one in use.
    var allModels: [BrowserModel] { [model] + browser.panes.map(\.model).filter { $0 !== model } }

    func setFoldersFirst(_ wanted: Bool) {
        var order = model.order
        order.foldersAlwaysFirst = wanted
        allModels.forEach { $0.setOrder(order) }
    }

    func sort(by column: ItemOrder.Column) { tables.sort(by: column) }

    // MARK: List, columns, icons or storage

    private var isOtherView: Bool { showsColumns != active.isColumn || showsIcons != icons.isShown || showsStorage != storage.isShown }

    func setStyle(_ wanted: FolderStyle) {
        guard wanted != style || wanted == .storage && !showsStorage else { return }
        let selection = storage.isShown ? storage.names : active.selectedKeys
        style = wanted
        // New windows begin with rows, and never with a count.
        if wanted != .storage { Settings.style = wanted }
        // What is found or changed is a list, and whoever asks for this one wants to see it.
        if wanted == .storage {
            storage.forgetOld()
            while endFilter() {}
        }
        pathBar.showsSize = showsIcons
        guard isOtherView, model.phase != .loading else { return }
        switchView()
        if storage.isShown {
            active.show([], selecting: [])
            storage.choose(selection)
            updateCounts()
            return selectionChanged()
        }
        pathBar.show(path: model.path)
        if model.quiet.contains(where: { selection.contains($0.key) }) { active.isQuietExpanded = true }
        active.show(makeRows(active), selecting: selection)
        active.scrollToSelection()
        showMessage()
        if active.isColumn { columns.arrange() }
        selectionChanged()
    }

    /// With the same folder and the same rows.
    private func switchView() {
        let old = active
        clearMessage()
        if showsColumns { browser.arrange() } else { showWhole() }
        if active !== old {
            active.isAhead = false
            active.show(storage.isShown ? [] : old.rows, selecting: storage.isShown ? [] : old.selectedKeys)
        }
    }

    /// The folder alone, as a list or as icons.
    private func showWhole() {
        let hadFocus = hasFocus
        columns.isHidden = true
        icons.show(showsIcons)
        storage.show(showsStorage)
        whole.isHidden = icons.isShown || storage.isShown
        pathBar.showsSize = icons.isShown
        active = whole
        whole.path = model.path
        browser.leave()
        // The columns are gone, and with them the way that Tab took through them.
        view.window?.recalculateKeyViewLoop()
        if hadFocus { view.window?.makeFirstResponder(keyboardView) }
    }

    func makeRoomForColumns() {
        columns.isHidden = false
        icons.show(false)
        storage.show(false)
        whole.isHidden = true
        pathBar.showsSize = false
    }

    var isFilePreviewed: Bool { isPreviewed?() == true }
    func endRenaming() { renaming?.endEditing(nil) }
    func showNextNow() { browser.showNextNow() }

    /// The files have the keyboard, and not the sidebar or a bar.
    var hasKeyboard: Bool { storage.isShown ? storage.view.hasKeyboard : view.window?.firstResponder === keyboardView }

    /// The same, in whichever column.
    var hasFocus: Bool {
        if storage.isShown { return storage.view.hasKeyboard }
        guard let first = view.window?.firstResponder as? NSView else { return false }
        return icons.isShown && first === icons.grid || panes.contains { first === $0.table }
    }

    /// Right arrows are waiting, so this folder is only passed through.
    var isPassing: Bool { active.stepsRight > 0 }
}
