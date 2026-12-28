import AppKit
import FXCore

/// The folder as pictures.
///
/// The list's own table keeps the rows and the selection, also while it is hidden, and this shows them. So everything
/// that works on the selected files works here too, and there is one truth about what is selected.
final class IconGrid: NSCollectionView, RowsView {
    static let thumbnails = Thumbnails()

    let scroll = QuietScrollView()
    private let table: FileTableView
    private let tiles = TileLayout()
    private let source = GridSource()
    /// The end that moves with Shift and an arrow, and the end that stays.
    private var lead = 0, anchor = 0
    private var isMirroring = false
    private var slowClick: Task<Void, Never>?
    private var typed = "", lastTyped = ContinuousClock.now

    var decoration: ((FileItem) -> NameCell.Decoration)?
    var quietText: (() -> (text: String, names: String, isExpanded: Bool))?
    var onQuiet: (() -> Void)?
    var validate: ((any NSDraggingInfo, Int?) -> NSDragOperation)?
    var accept: ((any NSDraggingInfo, Int?) -> Bool)?

    init(for table: FileTableView) {
        self.table = table
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        collectionViewLayout = tiles
        isSelectable = true
        allowsMultipleSelection = true
        backgroundColors = [Theme.page]
        dataSource = source
        delegate = source
        source.grid = self
        register(IconTile.self, forItemWithIdentifier: IconTile.id)
        registerForDraggedTypes([.fileURL])
        setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        setDraggingSourceOperationMask([.copy, .move, .link, .generic], forLocal: false)
        scroll.documentView = self
        scroll.drawsBackground = true
        scroll.backgroundColor = Theme.page
        resize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    fileprivate var rows: [ListRow] { table.pane?.rows ?? [] }

    // MARK: Size

    /// Takes the size from the settings.
    func resize() {
        tiles.tile = IconTile.size(for: Settings.iconSize)
        tiles.invalidateLayout()
        for item in visibleTiles { item.tile.side = Settings.iconSize }
    }

    var visibleTiles: [IconTile] { visibleItems().compactMap { $0 as? IconTile } }

    func tile(at row: Int) -> IconTile? {
        layoutSubtreeIfNeeded()
        return item(at: IndexPath(item: row, section: 0)) as? IconTile
    }

    var keyboardView: NSView { self }
    func renaming(ofRow row: Int) -> (any Renaming)? { tile(at: row)?.tile }
    func rect(ofRow row: Int) -> NSRect { layout.frame(row) }
    private var layout: IconLayout { tiles.made(count: rows.count) }

    /// The first whole row of tiles below `y`.
    func row(below y: CGFloat) -> Int { layout.indexes(in: CGRect(x: 0, y: y, width: 1, height: 1)).first ?? -1 }

    // MARK: Following the table

    func follow(selection: IndexSet) {
        guard !isMirroring else { return }
        let paths = Set(selection.map { IndexPath(item: $0, section: 0) })
        if paths != selectionIndexPaths { selectionIndexPaths = paths }
        if let first = selection.first, !selection.contains(lead) { lead = first; anchor = first }
        showSelection()
    }

    func show(row: Int) {
        guard rows.indices.contains(row) else { return }
        layoutSubtreeIfNeeded()
        // With the space around it, and at the very top with all of it.
        scrollToVisible(layout.frame(row).insetBy(dx: 0, dy: row < layout.perRow ? -14 : -8))
    }

    /// Marks, sizes and what was cut may have changed.
    func refresh() {
        for item in visibleTiles { if let row = indexPath(for: item)?.item, rows.indices.contains(row) { fill(item, row) } }
    }

    private func select(_ rows: IndexSet) { table.selectRowIndexes(rows, byExtendingSelection: false) }

    fileprivate func selectionChanged() {
        isMirroring = true
        table.selectRowIndexes(IndexSet(selectionIndexPaths.map(\.item)), byExtendingSelection: false)
        isMirroring = false
        showSelection()
    }

    private func showSelection() {
        let isInUse = window?.firstResponder === self && window?.isKeyWindow == true
        for item in visibleTiles { item.tile.isInUse = isInUse; item.tile.isChosen = item.isSelected }
    }

    fileprivate func didSelect(_ paths: Set<IndexPath>) {
        if paths.count == 1, let path = paths.first {
            lead = path.item
            if NSApp.currentEvent?.modifierFlags.contains(.shift) != true { anchor = lead }
        }
        selectionChanged()
    }

    // MARK: Tiles

    fileprivate func makeTile(at path: IndexPath) -> NSCollectionViewItem {
        let item = makeItem(withIdentifier: IconTile.id, for: path)
        if let item = item as? IconTile, rows.indices.contains(path.item) { fill(item, path.item) }
        return item
    }

    private func fill(_ item: IconTile, _ row: Int) {
        Repainting.returning(item.tile)
        item.tile.side = Settings.iconSize
        item.tile.isInUse = window?.firstResponder === self && window?.isKeyWindow == true
        switch rows[row] {
        case .item(let file): item.tile.show(file, decoration?(file) ?? .init())
        case .quiet: if let quiet = quietText?() { item.tile.showQuiet(quiet.text.replacing(" · ", with: "\n"), names: quiet.names, isExpanded: quiet.isExpanded) }
        case .heading: break
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        slowClick?.cancel()
        let point = convert(event.locationInWindow, from: nil)
        let path = indexPathForItem(at: point), row = path?.item
        let isPlain = event.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control])
        let tile = path.flatMap { item(at: $0) as? IconTile }?.tile
        let isCandidate = event.clickCount == 1 && isPlain && row != nil && table.selectedRowIndexes == [row!]
            && window?.firstResponder === self && tile.map { $0.isOnName($0.convert(point, from: self)) } == true
        let before = NSEvent.mouseLocation
        super.mouseDown(with: event) // Returns when the button is up, or a drag has begun.
        let after = NSEvent.mouseLocation
        guard let row, rows.indices.contains(row), NSEvent.pressedMouseButtons & 1 == 0, hypot(after.x - before.x, after.y - before.y) < 4 else { return }
        if case .quiet = rows[row] { if event.clickCount == 1, isPlain { onQuiet?() }; return }
        if event.clickCount == 2, isPlain { table.onOpen?(); return }
        guard isCandidate else { return }
        slowClick = Task {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if !Task.isCancelled, table.selectedRowIndexes == [row] { table.onRename?() }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        if let row = indexPathForItem(at: convert(event.locationInWindow, from: nil))?.item {
            if !table.selectedRowIndexes.contains(row) { select([row]) }
        } else {
            select([])
        }
        return table.menu
    }

    // MARK: Keyboard

    override func becomeFirstResponder() -> Bool {
        defer { Task { showSelection() } }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { Task { showSelection() } }
        return super.resignFirstResponder()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.removeObserver(self, name: name, object: nil)
            if let window { NotificationCenter.default.addObserver(self, selector: #selector(keyWindowDidChange), name: name, object: window) }
        }
    }

    @objc private func keyWindowDidChange() { showSelection() }

    override func keyDown(with event: NSEvent) {
        slowClick?.cancel()
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let isTyping = !typed.isEmpty && ContinuousClock.now - lastTyped < .seconds(1)
        // A space belongs to the name while one is being typed.
        if !(isTyping && event.characters == " "), table.handle(event) { return }
        let isExtending = modifiers == .shift
        if modifiers.isEmpty || isExtending {
            switch event.keyCode {
            case 123: return move(-1, isExtending)
            case 124: return move(1, isExtending)
            case 125: return move(layout.perRow, isExtending)
            case 126: return move(-layout.perRow, isExtending)
            default: break
            }
            if let text = event.characters, let first = text.unicodeScalars.first, first.value > 31, first.value != 127, !(0xF700...0xF8FF).contains(first.value) {
                return type(text, isTyping: isTyping)
            }
        }
        super.keyDown(with: event)
    }

    private func move(_ step: Int, _ isExtending: Bool) {
        let count = rows.count
        guard count > 0 else { return }
        guard !table.selectedRowIndexes.isEmpty, rows.indices.contains(lead) else {
            lead = step < 0 ? count - 1 : 0
            anchor = lead
            select([lead])
            return show(row: lead)
        }
        var next = lead + step
        // From above a gap in the last row, down leads to the last one.
        if step > 1, next >= count, lead / step < (count - 1) / step { next = count - 1 }
        guard rows.indices.contains(next) else { return }
        lead = next
        if isExtending { select(IndexSet(min(lead, anchor)...max(lead, anchor))) } else { anchor = lead; select([lead]) }
        show(row: lead)
    }

    /// Typing the beginning of a name goes there.
    private func type(_ text: String, isTyping: Bool) {
        typed = (isTyping ? typed : "") + text
        lastTyped = .now
        let options: String.CompareOptions = [.anchored, .caseInsensitive, .diacriticInsensitive]
        guard let row = rows.firstIndex(where: { $0.item?.name.range(of: typed, options: options) != nil }) else { return }
        lead = row
        anchor = row
        select([row])
        show(row: row)
    }

    override func selectAll(_ sender: Any?) { select(IndexSet(rows.indices.filter { rows[$0].item != nil })) }

    // MARK: Drag and drop

    fileprivate func writer(at path: IndexPath) -> (any NSPasteboardWriting)? {
        guard rows.indices.contains(path.item) else { return nil }
        return rows[path.item].item.flatMap { $0.isDeleted ? nil : $0.url as NSURL }
    }

    fileprivate func folderRow(_ info: any NSDraggingInfo) -> Int? {
        guard let row = indexPathForItem(at: convert(info.draggingLocation, from: nil))?.item, rows.indices.contains(row), rows[row].item?.isFolder == true else { return nil }
        return row
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        table.onDragEnd?()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        super.draggingEnded(sender)
        table.onDragEnd?()
    }
}

/// What the collection asks for. It can't be its own delegate: AppKit would hand its questions back to itself for ever.
private final class GridSource: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate {
    weak var grid: IconGrid?

    func collectionView(_ view: NSCollectionView, numberOfItemsInSection section: Int) -> Int { grid?.rows.count ?? 0 }
    func collectionView(_ view: NSCollectionView, itemForRepresentedObjectAt path: IndexPath) -> NSCollectionViewItem { grid?.makeTile(at: path) ?? NSCollectionViewItem() }
    func collectionView(_ view: NSCollectionView, didSelectItemsAt paths: Set<IndexPath>) { grid?.didSelect(paths) }
    func collectionView(_ view: NSCollectionView, didDeselectItemsAt paths: Set<IndexPath>) { grid?.selectionChanged() }
    func collectionView(_ view: NSCollectionView, pasteboardWriterForItemAt path: IndexPath) -> (any NSPasteboardWriting)? { grid?.writer(at: path) }

    func collectionView(_ view: NSCollectionView, validateDrop info: any NSDraggingInfo, proposedIndexPath path: AutoreleasingUnsafeMutablePointer<NSIndexPath>, dropOperation: UnsafeMutablePointer<NSCollectionView.DropOperation>) -> NSDragOperation {
        guard let grid else { return [] }
        // Only a folder takes files. Anywhere else they are for the folder on show.
        let row = grid.folderRow(info)
        path.pointee = NSIndexPath(forItem: row ?? grid.rows.count, inSection: 0)
        dropOperation.pointee = row == nil ? .before : .on
        return grid.validate?(info, row) ?? []
    }

    func collectionView(_ view: NSCollectionView, acceptDrop info: any NSDraggingInfo, indexPath: IndexPath, dropOperation: NSCollectionView.DropOperation) -> Bool {
        grid?.accept?(info, dropOperation == .on ? indexPath.item : nil) ?? false
    }
}

/// All tiles are alike, so where each goes is only arithmetic, also with many thousands.
private final class TileLayout: NSCollectionViewLayout {
    var tile = CGSize(width: 100, height: 100)
    private var current: IconLayout?

    /// The same width for everybody who asks, or each would find the other's out of date.
    func made(count: Int) -> IconLayout {
        let width = width
        if let current, current.count == count, current.tile == tile, madeFor == width { return current }
        let new = IconLayout(count: count, tile: tile, width: width)
        current = new
        madeFor = width
        return new
    }

    private var madeFor: CGFloat = -1
    private var preparedFor: CGFloat = -1
    private var width: CGFloat { collectionView?.enclosingScrollView?.contentView.bounds.width ?? collectionView?.bounds.width ?? 0 }
    private var now: IconLayout { made(count: collectionView.map { $0.numberOfSections > 0 ? $0.numberOfItems(inSection: 0) : 0 } ?? 0) }

    override func prepare() {
        super.prepare()
        preparedFor = width
    }

    override var collectionViewContentSize: NSSize { NSSize(width: width, height: now.height) }
    override func shouldInvalidateLayout(forBoundsChange new: NSRect) -> Bool { width != preparedFor }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        now.indexes(in: rect).compactMap { layoutAttributesForItem(at: IndexPath(item: $0, section: 0)) }
    }

    override func layoutAttributesForItem(at path: IndexPath) -> NSCollectionViewLayoutAttributes? {
        let made = NSCollectionViewLayoutAttributes(forItemWith: path)
        made.frame = now.frame(path.item)
        return made
    }
}

final class IconTile: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("tile")
    let tile = TileView()

    static func size(for side: Double) -> CGSize { CGSize(width: max(side + 28, 108), height: side + TileView.padding * 2 + TileView.nameGap + TileView.nameHeight) }

    override func loadView() { view = tile }
    override var isSelected: Bool { didSet { tile.isChosen = isSelected } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { tile.isDropTarget = highlightState == .asDropTarget; tile.isAboutToBe = highlightState == .forSelection } }

    override func prepareForReuse() {
        super.prepareForReuse()
        tile.stop()
    }
}

/// A picture, the name below it, and the marks the list has as well.
final class TileView: NSView, Renaming, Repaintable {
    static let padding: CGFloat = 6, nameGap: CGFloat = 5, nameHeight: CGFloat = 34
    private static let font = Theme.font(12)

    private let back = NSView(), pill = NSView()
    private let picture = NSImageView()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let mark = MarkBadge()
    private lazy var stack: StackPill = {
        let made = StackPill()
        made.translatesAutoresizingMaskIntoConstraints = false
        addSubview(made)
        NSLayoutConstraint.activate([made.heightAnchor.constraint(equalToConstant: 14), made.trailingAnchor.constraint(equalTo: picture.trailingAnchor, constant: 2), made.bottomAnchor.constraint(equalTo: picture.bottomAnchor, constant: 1)])
        hasStack = true
        return made
    }()
    private var hasStack = false
    private var name = "", shownPath = ""
    private var isPhoto = false
    private var isFaint = false
    private var work: Task<Void, Never>?
    private var editor: NameEditor?

    var side = IconLayout.usual { didSet { if side != oldValue { needsLayout = true; if let shown { loadThumbnail(shown) } } } }
    private var shown: FileItem?
    var isChosen = false { didSet { if isChosen != oldValue { showColours() } } }
    /// Under a selection that is being drawn.
    var isAboutToBe = false { didSet { if isAboutToBe != oldValue { showColours() } } }
    var isInUse = false { didSet { if isInUse != oldValue { showColours() } } }
    var isDropTarget = false { didSet { if isDropTarget != oldValue { showColours() } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for view in [back, pill] { view.wantsLayer = true; addSubview(view) }
        back.layer?.cornerRadius = Theme.tileCorner
        pill.layer?.cornerRadius = Theme.pillCorner
        picture.imageScaling = .scaleProportionallyUpOrDown
        picture.wantsLayer = true
        picture.setAccessibilityElement(false)
        // The table and the collection take the drags.
        picture.unregisterDraggedTypes()
        title.font = Self.font
        title.alignment = .center
        title.maximumNumberOfLines = 2
        title.isSelectable = false
        for view in [picture, title, mark] as [NSView] { addSubview(view) }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func stop() {
        work?.cancel()
        shown = nil
        editor?.end(nil)
    }

    func show(_ item: FileItem, _ decoration: NameCell.Decoration) {
        let isSame = shown?.path == item.path && shown?.modified == item.modified
        shownPath = item.path
        name = item.name
        toolTip = item.name
        isFaint = item.isBrokenLink || decoration.isIgnored
        mark.show(decoration.change, hasChangesInside: decoration.hasChangesInside)
        if hasStack { stack.isHidden = true }
        if decoration.mayHaveStack {
            showStack(StackMarks.shared.stacks(of: item) { [weak self] in if self?.shownPath == item.path { self?.showStack($0) } })
        }
        alphaValue = FileClipboard.shared.isCut(item.path) ? 0.45 : 1
        picture.alphaValue = item.isBrokenLink ? 0.4 : decoration.isIgnored || (item.isHidden && !QuietFolders.isUsefulHidden(item.name)) ? 0.55 : 1
        if !isSame {
            isPhoto = false
            shown = item
            picture.contentTintColor = nil
            picture.image = IconProvider.shared.icon(for: item) { [weak self] in
                guard let self, shownPath == item.path, !isPhoto else { return }
                picture.image = $0
            }
            loadThumbnail(item)
        }
        var spoken = item.name
        if item.isFolder { spoken += ", folder" }
        if let target = item.linkTarget { spoken += item.isBrokenLink ? ", broken link to \(target)" : ", link to \(target)" }
        if item.isHidden { spoken += ", hidden" }
        if FileClipboard.shared.isCut(item.path) { spoken += ", cut" }
        if let change = decoration.change { spoken += ", " + change.word }
        if decoration.hasChangesInside { spoken += ", something inside has changed" }
        if decoration.isIgnored { spoken += ", ignored by git" }
        setAccessibilityLabel(spoken)
        showColours()
        needsLayout = true
    }

    /// The generated folders, folded into one tile.
    func showQuiet(_ text: String, names: String, isExpanded: Bool) {
        work?.cancel()
        shown = nil
        shownPath = "/quiet"
        isPhoto = false
        isFaint = true
        name = text
        toolTip = names
        alphaValue = 1
        picture.alphaValue = 1
        picture.image = NSImage(systemSymbolName: isExpanded ? Theme.Icon.quietOpen : Theme.Icon.quiet, accessibilityDescription: nil)
        picture.contentTintColor = Theme.secondary
        mark.show(nil, hasChangesInside: false)
        if hasStack { stack.isHidden = true }
        setAccessibilityLabel("\(text), \(isExpanded ? "unfolded" : "folded"): \(names)")
        showColours()
        needsLayout = true
    }

    private func loadThumbnail(_ item: FileItem) {
        work?.cancel()
        guard !item.isDeleted, !item.isBrokenLink, Thumbnails.canShow(item.name) else { return }
        // A few sizes only, so that dragging the slider makes few pictures.
        let points = IconLayout.sizes.upperBound < side ? side : [64.0, 128, 256].first { $0 >= side } ?? 256
        let pixels = Int(points * (window?.backingScaleFactor ?? 2)), path = item.path
        work = Task { [weak self] in
            guard let image = try? await IconGrid.thumbnails.image(for: path, side: pixels), let self, !Task.isCancelled, shownPath == path else { return }
            isPhoto = true
            picture.image = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            needsLayout = true
            showColours()
        }
    }

    private func showStack(_ stacks: [Stack]) {
        let languages = stacks.filter { $0.mark != nil }
        guard let first = languages.first else { if hasStack { stack.isHidden = true }; return }
        stack.isHidden = false
        stack.show(first.mark!, Theme.colour(of: first.family), others: languages.count - 1)
        stack.toolTip = stacks.map(\.title).joined(separator: ", ")
        stack.setAccessibilityElement(false)
    }

    // MARK: Looks

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); showColours() }

    func repaint() { showColours() }

    private func showColours() {
        let isOnBlue = isChosen && isInUse
        title.textColor = isOnBlue ? Theme.onAccent : isFaint ? Theme.secondary : Theme.text
        effectiveAppearance.performAsCurrentDrawingAppearance {
            back.layer?.backgroundColor = (isChosen || isAboutToBe || isDropTarget ? Theme.chosen : .clear).cgColor
            back.layer?.borderColor = Theme.accentLine.cgColor
            back.layer?.borderWidth = isDropTarget ? 2 : 0
            pill.layer?.backgroundColor = (isOnBlue ? Theme.accent : isChosen ? Theme.chosen : .clear).cgColor
            picture.layer?.borderColor = Theme.line.cgColor
            picture.layer?.borderWidth = isPhoto ? 1 : 0
            picture.layer?.cornerRadius = isPhoto ? 3 : 0
            picture.layer?.masksToBounds = isPhoto
        }
    }

    override func layout() {
        super.layout()
        let area = NSRect(x: ((bounds.width - side) / 2).rounded() - Self.padding, y: 0, width: side + 2 * Self.padding, height: side + 2 * Self.padding)
        back.frame = area
        var frame = area.insetBy(dx: Self.padding, dy: Self.padding)
        if isPhoto, let size = picture.image?.size, size.width > 0, size.height > 0 {
            // Pictures sit on the line of the names, so that wide and tall ones look even. Small ones are not blown up.
            let factor = min(side / size.width, side / size.height, 1)
            let fitted = NSSize(width: max(8, (size.width * factor).rounded()), height: max(8, (size.height * factor).rounded()))
            frame = NSRect(x: (bounds.width - fitted.width) / 2, y: area.minY + Self.padding + (side - fitted.height) / 2, width: fitted.width, height: fitted.height).integral
        } else if shownPath == "/quiet" {
            frame = frame.insetBy(dx: side * 0.24, dy: side * 0.24)
        }
        picture.frame = frame
        let width = bounds.width
        title.stringValue = shownPath == "/quiet" ? name : Self.fit(name, width: width - 8)
        let size = title.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 100)) ?? .zero
        let top = area.maxY + Self.nameGap - 2
        title.frame = NSRect(x: 0, y: top, width: width, height: min(size.height, Self.nameHeight))
        let wide = min(width, size.width) + 6
        pill.frame = NSRect(x: ((bounds.width - wide) / 2).rounded(), y: top - 1, width: wide, height: title.frame.height + 2)
        mark.frame = NSRect(x: area.maxX - 19, y: area.minY + 1, width: 18, height: 16)
    }

    private static var fitted: [String: String] = [:]

    /// Two lines at most. What is left out is in the middle of the second, because names often differ at the end.
    static func fit(_ name: String, width: CGFloat) -> String {
        let key = "\(Int(width))/\(name)"
        if let known = fitted[key] { return known }
        func fits(_ text: String) -> Bool { (text as NSString).size(withAttributes: [.font: font]).width <= width }
        /// The most letters for which it is so.
        func most(_ limit: Int, _ isSo: (Int) -> Bool) -> Int {
            var low = 1, high = max(1, limit)
            while low < high { let middle = (low + high + 1) / 2; if isSo(middle) { low = middle } else { high = middle - 1 } }
            return low
        }
        var made = name
        if name.contains("\n") || !fits(name) {
            let letters = Array(name.replacing("\n", with: "␤")), first = most(letters.count) { fits(String(letters.prefix($0))) }
            // After a space or a sign that divides, unless that leaves the first line nearly empty.
            let end = letters.prefix(first + 1).lastIndex { " -_.".contains($0) }.map { letters[$0] == "." ? $0 : $0 + 1 }
            let start = end.flatMap { $0 > first / 3 && $0 <= first + 1 ? $0 : nil } ?? first
            let rest = Array(letters[min(start, letters.count)...])
            var second = String(rest)
            if !fits(second) {
                func short(_ count: Int) -> String { String(rest.prefix(count - count / 2)) + "…" + String(rest.suffix(count / 2)) }
                second = short(most(rest.count) { fits(short($0)) })
            }
            made = String(letters[..<min(start, letters.count)]).trimmingCharacters(in: .whitespaces) + (second.isEmpty ? "" : "\n" + second)
        }
        if fitted.count > 5_000 { fitted = [:] }
        fitted[key] = made
        return made
    }

    // MARK: Renaming

    func isOnName(_ point: NSPoint) -> Bool { pill.frame.insetBy(dx: -2, dy: -2).contains(point) }

    func edit(selecting length: Int, done: @escaping (String?) -> Void) {
        editor?.end(nil)
        layoutSubtreeIfNeeded()
        let made = NameEditor(shown?.name ?? name, font: title.font) { [weak self] in
            self?.editor = nil
            self?.title.isHidden = false
            self?.pill.isHidden = false
            done($0)
        }
        editor = made
        made.field.alignment = .center
        made.field.frame = NSRect(x: 0, y: title.frame.minY - 2, width: bounds.width, height: 21)
        title.isHidden = true
        pill.isHidden = true
        addSubview(made.field)
        made.begin(selecting: length)
    }

    func endEditing(_ name: String?) { editor?.end(name) }
}

/// Git's letter, or the theme’s sign where something inside has changed, in the corner of a tile.
private final class MarkBadge: NSView {
    private var letter = "", colour = Theme.mark, isDrop = false

    func show(_ change: ChangeKind?, hasChangesInside: Bool) {
        isDrop = change == nil && hasChangesInside
        letter = change?.letter ?? ""
        colour = change.map { Theme.colour(of: $0) } ?? Theme.mark
        isHidden = letter.isEmpty && !isDrop
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: Theme.pillCorner, yRadius: Theme.pillCorner)
        Theme.page.setFill()
        shape.fill()
        colour.withAlphaComponent(Theme.badge).setFill()
        shape.fill()
        if isDrop {
            let image = Pictures.inside(colour)
            image.draw(at: NSPoint(x: (bounds.width - image.size.width) / 2, y: (bounds.height - image.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
        } else {
            let font = Theme.code(11, .bold), text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: colour])
            text.draw(with: NSRect(x: (bounds.width - text.size().width) / 2, y: (bounds.height - font.capHeight) / 2, width: 20, height: 20), options: [], context: nil)
        }
    }
}
