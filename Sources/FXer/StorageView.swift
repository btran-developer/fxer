import AppKit
import FXCore
import SwiftUI
import UniformTypeIdentifiers

/// What takes up the space, and where: a number, one bar, the kinds on the left and the largest places on the right.
///
/// It shows a `StorageCount` and says what somebody does with it. It counts nothing, changes no file, and knows neither the window nor the list.
final class StorageView: NSView, NSTableViewDataSource, NSTableViewDelegate {
    /// Double-click or Return on what is chosen.
    var onOpen: (() -> Void)?
    /// Other rows are chosen, or none.
    var onSelect: (() -> Void)?
    /// The button beside Made by tools, with the full paths of the chosen rows.
    var onTrash: (([String]) -> Void)?
    /// Other words for the bar at the bottom.
    var onFooter: ((String) -> Void)?
    /// Escape, before anything here is let go of. False when it meant nothing.
    var onEscape: (() -> Bool)?
    var onRetry: (() -> Void)?
    /// Count what macOS asks about, too.
    var onCountAsked: (() -> Void)? { get { notice.onCount } set { notice.onCount = newValue } }
    var onGoToNearest: (() -> Void)?

    private(set) var count: StorageCount?
    private(set) var kind: StorageKind?
    private(set) var problem: FolderState?
    private(set) var arrangement = StorageLayout(width: 0, height: 0, kinds: 0, row: 0, kindName: 0, rowName: 0, size: 0)
    private var countedAt: Date?
    private var home: String

    let bar = StorageBar()
    let kinds = StorageTable("kinds"), places = StorageTable("places")
    let number = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: "")
    let kindsTitle = NSTextField(labelWithString: "Kinds"), placesTitle = NSTextField(labelWithString: "")
    let sentence = NSTextField(wrappingLabelWithString: "")
    let trash = BarButton(), notice = StorageNotice()
    let kindsScroll = QuietScrollView(), placesScroll = QuietScrollView()
    private let line = LineView(), between = LineView()
    private var message: NSView?

    private(set) var kindRows: [(kind: StorageKind, size: Int64)] = []
    private(set) var rows: [StorageCount.Row] = [] { didSet { nameWidth = nil } }
    private(set) var smaller = StorageCount.Smaller.none
    /// The words beside the number, whole and for a narrow window.
    private var details = ("", ""), titles = (whole: "", short: "")
    /// While rows are written anew, the tables say that others are chosen. Nobody did that.
    private var isWriting = false
    private var clock: Task<Void, Never>?

    init(home: String = NSHomeDirectory()) {
        self.home = home
        super.init(frame: .zero)
        clipsToBounds = true
        number.font = Theme.digits(20, .semibold)
        number.textColor = Theme.text
        detail.font = Theme.digits(13)
        sentence.font = Theme.font(12)
        for title in [kindsTitle, placesTitle] { title.font = Theme.font(11.5, .semibold) }
        for label in [detail, kindsTitle, placesTitle, sentence] { label.textColor = Theme.secondary }
        for label in [number, detail, kindsTitle, placesTitle] {
            label.lineBreakMode = .byTruncatingTail
            label.allowsExpansionToolTips = true
        }
        trash.surface = .filled
        trash.onClick = { [weak self] in self?.trashChosen() }
        for (table, scroll) in [(kinds, kindsScroll), (places, placesScroll)] {
            table.dataSource = self
            table.delegate = self
            scroll.documentView = table
            scroll.drawsBackground = true
            scroll.backgroundColor = Theme.page
            scroll.automaticallyAdjustsContentInsets = false
        }
        kinds.setAccessibilityLabel("Kinds")
        kinds.clickLetsGo = true
        kinds.onOpen = { [weak self] in if let self { window?.makeFirstResponder(places) } }
        places.allowsMultipleSelection = true
        places.onOpen = { [weak self] in if let self, !chosen.isEmpty { onOpen?() } }
        for table in [kinds, places] { table.onCancel = { [weak self] in self?.onEscape?() == true || self?.letGo() == true } }
        bar.onPick = { [weak self] in if let self { choose($0 == kind ? nil : $0) } }
        for view in [number, detail, bar, notice, line, between, kindsTitle, placesTitle, sentence, trash, kindsScroll, placesScroll] { addSubview(view) }
        write()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        Theme.page.setFill()
        dirtyRect.fill()
    }

    // MARK: What it shows

    /// Again for every new state of the count. Chosen rows stay chosen, by their paths.
    /// - Parameter ended: when it was counted, if that isn't now.
    func show(_ new: StorageCount, at ended: Date? = nil) {
        let isElsewhere = new.root != count?.root
        // After a new count of the same place, too, the order is worked out afresh.
        let keepsOrder = !isElsewhere && (count?.isFinished == false || new.inTrash != count?.inTrash)
        // What Undo brought back belongs where it was, and not at the end.
        let isBack = count?.isFinished == true && new.inTrash < (count?.inTrash ?? 0)
        if isElsewhere { kind = nil }
        if new.isFinished, isElsewhere || count?.isFinished != true { countedAt = ended ?? .now; watchTheClock() }
        (count, problem) = (new, new.isFinished && new.counted == 0 && new.disk == nil ? .noStorage : nil)
        write(keepsOrder: keepsOrder && !isBack, isElsewhere: isElsewhere)
    }

    /// In place of everything else, when the place can't be counted.
    func show(_ problem: FolderState, at path: String) {
        (count, kind, self.problem) = (StorageCount.nothing(at: path), nil, problem)
        write(isElsewhere: true)
    }

    /// Nil lets go of the kind.
    func choose(_ new: StorageKind?) {
        guard new != kind, new == nil || kindRows.contains(where: { $0.kind == new }) else { return }
        kind = new
        write(isElsewhere: true)
    }

    // MARK: What is chosen

    private var chosen: [StorageCount.Row] { places.selectedRowIndexes.compactMap { rows.indices.contains($0) ? rows[$0] : nil } }
    /// Full paths, in the order of the rows.
    var selectedPaths: [String] { chosen.map(\.path) }
    /// The same as the app's other views have them.
    var selectedItems: [FileItem] { chosen.map(Self.item) }

    func select(_ paths: Set<String>) {
        places.selectRowIndexes(IndexSet(rows.indices.filter { paths.contains(rows[$0].path) }), byExtendingSelection: false)
        if let first = places.selectedRowIndexes.first { places.scrollRowToVisible(first) }
    }

    /// Escape: first the kind, then the rows. False when there was neither.
    @discardableResult func letGo() -> Bool {
        guard kind != nil || !chosen.isEmpty else { return false }
        if kind != nil { choose(nil) } else { places.deselectAll(nil) }
        return true
    }

    var hasKeyboard: Bool { window?.firstResponder === places || window?.firstResponder === kinds }
    /// Gets the keyboard when the view is opened.
    var keyboardView: NSView { places }

    private func trashChosen() { if !selectedPaths.isEmpty { onTrash?(selectedPaths) } }

    // MARK: Words

    static func words(_ size: Int64) -> String { size.formatted(.byteCount(style: .file)) }

    static func item(_ row: StorageCount.Row) -> FileItem {
        let isPackage = row.isFolder && UTType(filenameExtension: (row.name as NSString).pathExtension)?.conforms(to: .package) == true
        return FileItem(path: row.path, name: row.name, isFolder: row.isFolder && !isPackage, isPackage: isPackage, size: row.isFolder ? nil : row.size)
    }

    /// For the bar at the bottom.
    var footer: String {
        guard let count, problem == nil else { return "" }
        let selected = chosen
        if !selected.isEmpty { return "\(selected.count.formatted()) selected, \(Self.words(selected.reduce(0) { $0 + $1.size }))" }
        if count.inTrash > 0, bounds.width < 460 { return "\(Self.words(count.inTrash)) in the Trash" }
        if count.inTrash > 0 { return "In the Trash. Empty it to free up to \(Self.words(count.inTrash))." }
        guard count.isFinished, let countedAt else {
            // Never all of what is used: some of it can't be looked into.
            guard count.counted > 0 else { return "Counting…" }
            guard let disk = count.disk, bounds.width >= 460 else { return "Counting… \(Self.words(count.counted)) so far" }
            return "Counting… \(Self.words(count.counted)) of \(Self.words(disk.used)) so far"
        }
        return Date.now.timeIntervalSince(countedAt) < 60 ? "Counted just now" : "Counted at \(countedAt.formatted(date: .omitted, time: .shortened))"
    }

    private var saidFooter: String?
    private func sayFooter() {
        let words = footer
        guard words != saidFooter else { return }
        saidFooter = words
        onFooter?(words)
    }

    private func watchTheClock() {
        clock?.cancel()
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60.5))
            if !Task.isCancelled { self?.sayFooter() }
        }
    }

    /// The folder it is in, unless that is the place on show or the top of the disk.
    private func surroundings(of row: StorageCount.Row) -> String {
        let folder = row.folder
        return folder == count?.root || folder == "/" ? "" : folder == home ? "Home" : PathTools.name(of: folder)
    }

    // MARK: Writing it

    private func write(keepsOrder: Bool = false, isElsewhere: Bool = false) {
        let kept = isElsewhere ? [] : Set(selectedPaths), before = selectedPaths
        let count = count
        kindRows = count?.kinds(after: keepsOrder ? kindRows.map(\.kind) : []) ?? []
        if let kind, !kindRows.contains(where: { $0.kind == kind }) { self.kind = nil }
        let listing = kind.map { count?.things(of: $0) } ?? count?.places
        (rows, smaller) = listing?.largest(200, after: keepsOrder && !isElsewhere ? rows.map(\.path) : []) ?? ([], .none)

        if let disk = count?.disk {
            number.stringValue = "\(Self.words(disk.used)) used"
            details = ("\(Self.words(disk.free)) free of \(Self.words(disk.capacity))", "\(Self.words(disk.free)) free")
        } else {
            number.stringValue = Self.words(count?.counted ?? 0)
            let missing = count?.notOpenedCount ?? 0, place = count?.isFinished == false ? "in this folder so far" : "in this folder"
            details = (place + (missing == 0 ? "" : missing == 1 ? ", without 1 folder that wasn’t opened" : ", without \(missing.formatted()) folders that weren’t opened"), place)
        }
        detail.toolTip = details.0
        notice.show(count?.asks ?? [])
        titles = kind.map { ($0 == .notLookedInto ? $0.title : $0.title + ", largest first", $0.title) } ?? ("Largest places", "Largest places")
        places.setAccessibilityLabel(titles.whole)
        sentence.stringValue = kind?.explanation ?? ""

        isWriting = true
        kinds.reloadData()
        places.reloadData()
        kinds.selectRowIndexes(IndexSet(kindRows.firstIndex { $0.kind == kind }.map { [$0] } ?? []), byExtendingSelection: false)
        places.selectRowIndexes(IndexSet(rows.indices.filter { kept.contains(rows[$0].path) }), byExtendingSelection: false)
        isWriting = false
        if isElsewhere { placesScroll.contentView.scroll(to: .zero); placesScroll.reflectScrolledClipView(placesScroll.contentView) }

        let all = Double(max(1, kindRows.reduce(0) { $0 + $1.size })), shares = count?.bar(after: kindRows.map(\.kind))
        bar.show(kindRows.map { row in
            let share = shares?.parts.first { $0.kind == row.kind }?.share ?? 0
            return .init(kind: row.kind, share: share, words: "\(row.kind.title), \(Self.words(row.size)), \((Double(row.size) / all).formatted(.percent.precision(.fractionLength(0))))")
        } + (count?.disk.map { disk in [.init(kind: nil, share: shares?.free ?? 0, words: count?.isFinished == true ? "Free, \(Self.words(disk.free))" : "Free, or not counted yet")] } ?? []), chosen: kind)
        showMessage()
        showTrash()
        needsLayout = true
        if before != selectedPaths { onSelect?() }
        sayFooter()
    }

    private func showTrash() {
        trash.isHidden = kind != .madeByTools || problem != nil
        trash.isEnabled = !chosen.isEmpty
        trash.toolTip = chosen.isEmpty ? "Choose in the list what should go" : "Move what is chosen to the Trash (⌘⌫)"
    }

    private func writeTrash(_ words: String) {
        trash.image = nil
        trash.set(words, symbol: words.isEmpty ? Theme.Icon.trash : nil, colour: chosen.isEmpty ? Theme.secondary : Theme.text)
        trash.imagePosition = words.isEmpty ? .imageOnly : .imageLeading
        trash.setAccessibilityLabel("Move to Trash")
    }

    private func showMessage() {
        message?.removeFromSuperview()
        message = nil
        let isOver = problem != nil
        // The places stay, without a row: they have the keyboard, and hidden they would lose it.
        for view in [number, detail, bar, line, between, kindsTitle, placesTitle, kindsScroll] { view.isHidden = isOver }
        notice.isHidden = isOver || notice.folders.isEmpty
        guard let problem, let root = count?.root else { return }
        let hosted = NSHostingView(rootView: FolderStateView(state: problem, folderName: PathTools.name(of: root), showHidden: {}, goToNearest: { [weak self] in self?.onGoToNearest?() }, retry: { [weak self] in self?.onRetry?() }, widen: {}))
        hosted.safeAreaRegions = []
        // Its size is told, never asked for: a long name would hold the window wide.
        hosted.sizingOptions = []
        addSubview(hosted)
        message = hosted
    }

    // MARK: Where it is

    private var sizeWidth: CGFloat = 0
    /// Of the rows there are, until they change.
    private var nameWidth: CGFloat?

    override func layout() {
        super.layout()
        message?.frame = bounds
        let font = Theme.digits(12)
        func width(_ size: Int64) -> CGFloat { ceil((Self.words(size) as NSString).size(withAttributes: [.font: font]).width) + 4 }
        // The largest numbers aren't always the longest.
        sizeWidth = max(52, (kindRows.map(\.size) + rows.map(\.size) + [smaller.size]).map(width).max() ?? 0)
        let names = kindRows.map { ceil(($0.kind.title as NSString).size(withAttributes: [.font: Theme.font(13)]).width) + 5 }.max() ?? 0
        let longest = nameWidth ?? rows.map { StorageCell.nameWidth($0, in: surroundings(of: $0)) }.max() ?? 0
        nameWidth = longest
        // How high it is decides how much room the lists have, so it comes first, with margins of its own.
        let isLow = StorageLayout.isLow(bounds.height), asked = notice.isHidden ? 0 : notice.fit(max(0, bounds.width - 40), isLow: isLow)
        let made = StorageLayout(width: bounds.width, height: bounds.height, kinds: kindRows.count, row: Theme.storageRow, kindName: Theme.swatch + 9 + names, rowName: longest, size: sizeWidth, notice: asked == 0 ? 0 : asked + 6)
        let margin = made.margin
        arrangement = made

        let middle: CGFloat = made.isLow ? 21 : 30, inside = max(0, bounds.width - 2 * margin)
        let numberWidth = min(inside, number.wantedWidth), left = inside - numberWidth - 10
        number.place(x: margin, width: numberWidth, middle: middle)
        detail.stringValue = details.0
        if detail.wantedWidth > left { detail.stringValue = details.1 }
        detail.place(x: margin + numberWidth + 10, width: min(max(0, left), detail.wantedWidth), middle: middle, baseline: middle + (number.font?.capHeight ?? 0) / 2)
        bar.frame = NSRect(x: margin, y: made.isLow ? 38 : 50, width: inside, height: made.isLow ? 16 : Theme.storageBar)
        // Closer to the edges it never needs more lines.
        if !notice.isHidden, margin != 20 { _ = notice.fit(inside, isLow: isLow) }
        notice.frame = NSRect(x: margin, y: bar.frame.maxY + (made.isLow ? 8 : 12), width: inside, height: asked)
        line.frame = NSRect(x: 0, y: made.headerHeight - 1, width: bounds.width, height: 1)

        let top = made.headerHeight, head = StorageLayout.headingHeight, area = made.places
        kindsTitle.place(x: margin, width: max(0, made.kindsWidth - 2 * margin), middle: top + 23)
        kindsScroll.frame = NSRect(x: 0, y: top + head, width: made.kindsWidth, height: max(0, made.kindsHeight - head))
        between.frame = made.isStacked ? NSRect(x: 0, y: area.minY - 1, width: bounds.width, height: 1) : NSRect(x: made.kindsWidth, y: top, width: 1, height: made.kindsHeight)

        var from = area.minY + head
        // First the words beside the button get fewer, then the button is only its sign.
        let room = max(0, area.width - 2 * margin)
        var button: CGFloat = 0
        for (title, words) in trash.isHidden ? [(titles.whole, "")] : [(titles.whole, "Move to Trash"), (titles.short, "Move to Trash"), (titles.short, "")] {
            placesTitle.stringValue = title
            if !trash.isHidden {
                writeTrash(words)
                button = min(room, ceil(trash.intrinsicContentSize.width))
            }
            if placesTitle.wantedWidth <= room - button - 12 { break }
        }
        trash.frame = NSRect(x: area.maxX - margin - button, y: area.minY + 23 - Theme.buttonHeight / 2, width: button, height: Theme.buttonHeight)
        placesTitle.place(x: area.minX + margin, width: max(0, room - (button == 0 ? 0 : button + 12)), middle: area.minY + 23)
        sentence.isHidden = sentence.stringValue.isEmpty || problem != nil
        if !sentence.isHidden {
            let height = min(max(0, area.maxY - from - 2), ceil(sentence.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: room + 4, height: 1000)).height ?? 0))
            sentence.frame = sentence.frame(forAlignmentRect: NSRect(x: area.minX + margin, y: from + 2, width: room, height: height))
            from += height + 8
        }
        sayFooter()
        placesScroll.frame = NSRect(x: area.minX, y: from, width: area.width, height: max(0, area.maxY - from))
        for (table, scroll) in [(kinds, kindsScroll), (places, placesScroll)] {
            table.tableColumns[0].width = scroll.contentSize.width
            // The rows know how wide the numbers and the bars are.
            table.enumerateAvailableRowViews { row, index in if let cell = row.view(atColumn: 0) as? StorageCell { self.fill(cell, table, index) } }
        }
    }

    // MARK: The tables

    func numberOfRows(in table: NSTableView) -> Int { table === kinds ? kindRows.count : rows.count + (smaller.count > 0 && smaller.size > 0 ? 1 : 0) }

    func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: StorageCell.id, owner: nil) as? StorageCell ?? StorageCell()
        fill(cell, table, row)
        return cell
    }

    func tableView(_ table: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if let row = table.makeView(withIdentifier: SelectedRowView.id, owner: nil) as? SelectedRowView { return row }
        let made = SelectedRowView()
        made.identifier = SelectedRowView.id
        return made
    }

    private func fill(_ cell: StorageCell, _ table: NSTableView, _ row: Int) {
        (cell.margin, cell.gap) = (arrangement.margin, arrangement.gap)
        if table === kinds {
            if kindRows.indices.contains(row) { cell.show(kind: kindRows[row].kind, size: kindRows[row].size, sizeWidth: sizeWidth) }
            return
        }
        let most = Double(max(1, rows.map(\.size).max() ?? 0, smaller.size))
        if rows.indices.contains(row) { cell.show(rows[row], in: surroundings(of: rows[row]), share: Double(rows[row].size) / most, sizeWidth: sizeWidth, bar: arrangement.rowBar) }
        else { cell.show(smaller, isOfKind: kind != nil, share: Double(smaller.size) / most, sizeWidth: sizeWidth, bar: arrangement.rowBar) }
    }

    /// The last row stands for many, and nothing can be done with it.
    func tableView(_ table: NSTableView, shouldSelectRow row: Int) -> Bool { table === kinds || row < rows.count }

    func tableView(_ table: NSTableView, typeSelectStringFor column: NSTableColumn?, row: Int) -> String? {
        table === kinds ? kindRows.indices.contains(row) ? kindRows[row].kind.title : nil : rows.indices.contains(row) ? rows[row].name : nil
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isWriting else { return }
        if notification.object as? NSTableView === kinds {
            choose(kinds.selectedRow >= 0 ? kindRows[kinds.selectedRow].kind : nil)
        } else {
            showTrash()
            needsLayout = true
            onSelect?()
            sayFooter()
        }
    }
}
