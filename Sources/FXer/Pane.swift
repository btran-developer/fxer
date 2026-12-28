import AppKit
import FXCore

/// One table of files: the whole list, or a single column.
final class Pane: NSView, BrowserModelDelegate {
    let table = FileTableView()
    let scroll = QuietScrollView()
    let isColumn: Bool
    /// Where the rows come from. The pane being worked in shows the tab's own model; every other column has a small one.
    private(set) var model: BrowserModel
    /// Rows as the table last saw them, which is what names an anchor after a change.
    var rows: [ListRow] = [] { didSet { measured = nil } }
    var quiet: [FileItem] = []
    var isQuietExpanded = false
    /// What gets selected meanwhile is nobody's choice.
    var isRestoringSelection = false
    /// The rows were there before the folder was opened, so whatever is selected by now counts.
    var isAhead = false
    /// Once the rows are there, the first is selected.
    var selectsFirst = false
    /// Right arrows pressed before the rows were there. They count once they are.
    var stepsRight = 0
    /// The folder in here that the next column shows.
    var leadsTo: String?
    var path: String
    /// A width somebody chose. Otherwise the names decide.
    var chosenWidth: CGFloat?
    private var onChange: ((Pane) -> Void)?
    private let note = NSTextField(labelWithString: "")
    let divider = ColumnDivider()
    /// Stands in for the column where there is no room for it.
    let strip = ColumnStrip()
    private var measured: CGFloat?

    init(_ model: BrowserModel, isColumn: Bool) {
        self.model = model
        self.isColumn = isColumn
        path = model.path
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 400))
        table.pane = self
        scroll.documentView = table
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        // The divider has a strip of its own, where no scroll bar can cover it.
        if isColumn {
            scroll.automaticallyAdjustsContentInsets = false
            scroll.drawsBackground = false
            divider.translatesAutoresizingMaskIntoConstraints = false
            addSubview(divider)
            note.textColor = Theme.secondary
            note.font = Theme.font(12)
            note.isHidden = true
            note.translatesAutoresizingMaskIntoConstraints = false
            addSubview(note)
            strip.isHidden = true
            strip.show(path)
            strip.translatesAutoresizingMaskIntoConstraints = false
            addSubview(strip)
            NSLayoutConstraint.activate([
                strip.leadingAnchor.constraint(equalTo: leadingAnchor), strip.trailingAnchor.constraint(equalTo: trailingAnchor),
                strip.topAnchor.constraint(equalTo: topAnchor), strip.bottomAnchor.constraint(equalTo: bottomAnchor),
                divider.trailingAnchor.constraint(equalTo: trailingAnchor), divider.widthAnchor.constraint(equalToConstant: ColumnDivider.width),
                divider.topAnchor.constraint(equalTo: topAnchor), divider.bottomAnchor.constraint(equalTo: bottomAnchor),
                note.centerXAnchor.constraint(equalTo: scroll.centerXAnchor), note.topAnchor.constraint(equalTo: topAnchor, constant: 28),
            ])
        }
        scroll.contentView.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(viewDidMove), name: name, object: scroll.contentView)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
        // A strip is narrower than what it stands for needs.
        let end = scroll.trailingAnchor.constraint(equalTo: isColumn ? divider.leadingAnchor : trailingAnchor)
        end.priority = .init(999)
        end.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var rightEdge: CGFloat = 0
    /// Chosen rows end where the list does.
    @objc private func viewDidMove() {
        let edge = scroll.contentView.bounds.maxX
        guard edge != rightEdge else { return }
        rightEdge = edge
        guard table.selectedRow >= 0 else { return }
        table.enumerateAvailableRowViews { row, _ in if row.isSelected { row.needsDisplay = true } }
    }

    var isStrip: Bool { !strip.isHidden }

    func setStrip(_ wanted: Bool) {
        guard wanted != isStrip else { return }
        strip.isHidden = !wanted
        scroll.isHidden = wanted
        divider.isHidden = wanted
        note.alphaValue = wanted ? 0 : 1
    }

    // MARK: Models

    /// The tab's model takes over: this is where the work happens now.
    func activate(with shared: BrowserModel) {
        guard model !== shared else { return }
        model.stop()
        model = shared
        onChange = nil
    }

    /// Keeps itself up to date from here on.
    func runAlone(onChange: @escaping (Pane) -> Void) {
        model = BrowserModel(path: path)
        self.onChange = onChange
        model.delegate = self
        model.start()
    }

    func stop(sparing shared: BrowserModel) { if model !== shared { model.stop() } }

    func currentViewState() -> NavigationHistory.ViewState { .init() }
    func locationDidChange() {}
    func contentDidChange(_ change: BrowserModel.Change) { if case .slow = change { return }; onChange?(self) }
    func projectDidChange() { onChange?(self) }

    // MARK: Rows

    var selectedKeys: Set<String> { Set(table.selectedRowIndexes.filter { $0 < rows.count }.map { rows[$0].key }) }
    var selectedItems: [FileItem] { table.selectedRowIndexes.filter { $0 < rows.count }.compactMap { rows[$0].item } }

    /// A word where there are no rows.
    func sayWhy() {
        let text = switch model.phase {
        case .loading: ""
        case .failed(.notFound): "No longer there"
        case .failed: "Can’t be read"
        case .ready: !rows.isEmpty ? "" : model.isFiltering ? "" : model.hiddenCount > 0 ? "Only hidden items" : "Nothing here yet"
        }
        note.stringValue = text
        note.isHidden = text.isEmpty
    }

    /// Wide enough for the names, within limits. Measuring the longest few is enough, and quick in a folder of thousands.
    var fittingWidth: CGFloat {
        if let measured { return measured }
        let longest = rows.compactMap(\.item).sorted { $0.name.utf16.count > $1.name.utf16.count }.prefix(20)
        let font = Theme.font(13)
        // Folders of projects have a mark after their name.
        let mark: CGFloat = model.project == nil ? StackPill.widest + Theme.rowGap : 0
        let widest = longest.map { ($0.name as NSString).size(withAttributes: [.font: font]).width + ($0.isFolder ? mark : 0) }.max() ?? 120
        // Icon, gaps, the mark, the arrow and the table's own margins.
        let width = min(max(widest.rounded(.up) + 98 + ColumnDivider.width, Theme.columnWidths.lowerBound), Theme.columnWidths.upperBound)
        measured = width
        return width
    }
}

/// Between two columns. Drag it, or double-click it to fit the names.
final class ColumnDivider: NSView, Dividing {
    static let width: CGFloat = 9
    var onDrag: ((CGFloat) -> Void)?
    var onFit: (() -> Void)?
    private var isHovered = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        toolTip = "Drag to resize, double-click to fit the names"
        setAccessibilityElement(true)
        setAccessibilityRole(.splitter)
        setAccessibilityLabel("Column width")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        (isHovered ? Theme.accentLine : Theme.line).setFill()
        let thickness: CGFloat = isHovered ? 2 : 1
        NSRect(x: bounds.maxX - (isHovered ? 5.5 : 5), y: 0, width: thickness, height: bounds.height).fill()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func accessibilityPerformPress() -> Bool { onFit?(); return true }

    private var last: CGFloat = 0
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onFit?() }
        last = event.locationInWindow.x
    }

    override func mouseDragged(with event: NSEvent) {
        onDrag?(event.locationInWindow.x - last)
        last = event.locationInWindow.x
    }
}

/// A column folded to its edge: the folder's name, reading down. A click opens it again.
final class ColumnStrip: NSView {
    var onOpen: (() -> Void)?
    var validate: ((any NSDraggingInfo) -> NSDragOperation)?
    var accept: ((any NSDraggingInfo) -> Bool)?
    var onDragEnd: (() -> Void)?
    private var name = ""
    private var isHovered = false { didSet { needsDisplay = true } }
    private var isTarget = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ path: String) {
        name = path == "/" ? "Top of the Disk" : PathTools.name(of: path)
        toolTip = path
        setAccessibilityLabel("Open column \(name)")
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        (isTarget ? Theme.accent : isHovered ? Theme.chosen : Theme.wash).setFill()
        bounds.fill()
        Theme.line.setFill()
        NSRect(x: bounds.maxX - 1, y: 0, width: 1, height: bounds.height).fill()
        let colour = isTarget ? Theme.onAccent : isHovered ? Theme.text : Theme.secondary
        let icon = isTarget ? Pictures.chosenFolder : Pictures.folder, size: CGFloat = 16
        icon.draw(in: NSRect(x: (bounds.width - size) / 2, y: 9, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [.font: Theme.font(12, .medium), .foregroundColor: colour, .paragraphStyle: style]
        let height = name.size(withAttributes: attributes).height
        NSGraphicsContext.saveGraphicsState()
        let turn = NSAffineTransform()
        turn.translateX(by: (bounds.width + height) / 2, yBy: 32)
        turn.rotate(byDegrees: 90)
        turn.concat()
        name.draw(in: NSRect(x: 0, y: 0, width: max(0, bounds.height - 44), height: height), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    /// Asked for by `EdgeResizer`, when the pointer comes from the window's edge.
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { onOpen?() } }
    override func accessibilityPerformPress() -> Bool { onOpen?(); return true }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let answer = validate?(sender) ?? []
        isTarget = answer != []
        return answer
    }
    override func draggingExited(_ sender: (any NSDraggingInfo)?) { isTarget = false; onDragEnd?() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { isTarget = false; onDragEnd?() }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { accept?(sender) ?? false }
}

/// Columns side by side, and a fixed place for the preview at the end. Nothing scrolls sideways: `ColumnLayout` makes it all fit.
/// What is in them is decided elsewhere.
final class ColumnsView: NSView {
    private(set) var panes: [Pane] = []
    private(set) var preview: NSView?
    /// A file is selected. Otherwise the preview only keeps its place where there is plenty of room.
    private var needsPreview = false
    private weak var active: Pane?
    /// Remembered while the tab is open.
    private var chosen: [String: CGFloat] = [:]
    private(set) var arrangement: ColumnLayout?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Columns")
        NotificationCenter.default.addObserver(self, selector: #selector(shareDidChange), name: Settings.previewShareDidChange, object: nil)
    }

    /// Dragged here, in another tab, or beside the list.
    @objc private func shareDidChange() { needsLayout = true }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    /// A colour for its layer, which costs nothing. A drawn one would be a picture as large as the window.
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.page.cgColor }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }

    /// - Parameter active: the column in use, which keeps its room.
    func show(_ new: [Pane], active: Pane?, preview: NSView?, needsPreview: Bool) {
        for pane in panes where !new.contains(where: { $0 === pane }) { pane.removeFromSuperview() }
        if self.preview !== preview { self.preview?.removeFromSuperview() }
        panes = new
        self.active = active
        self.preview = preview
        self.needsPreview = needsPreview
        for pane in new where pane.superview !== self {
            pane.chosenWidth = chosen[pane.path]
            pane.divider.onDrag = { [weak self, weak pane] moved in if let pane { self?.drag(pane, by: moved) } }
            pane.divider.onFit = { [weak self, weak pane] in
                guard let self, let pane else { return }
                chosen[pane.path] = nil
                pane.chosenWidth = nil
                if isLast(pane) { Settings.previewShare = nil }
                arrange()
            }
            addSubview(pane)
            Repainting.returning(pane)
        }
        if let preview, preview.superview !== self { addSubview(preview); Repainting.returning(preview) }
        arrange()
    }

    var showsPreview: Bool { preview != nil && (needsPreview || bounds.width >= Theme.roomForPreview) }
    private func isLast(_ pane: Pane) -> Bool { showsPreview && pane === panes.last }

    private func drag(_ pane: Pane, by moved: CGFloat) {
        guard isLast(pane), let preview else { return set(pane, to: pane.frame.width + moved) }
        // This edge belongs to the preview too, and it follows the pointer: what one gives, the other gets.
        Settings.previewShare = PreviewShare.share(of: max(ColumnLayout.previewLimit, preview.frame.width - moved), in: bounds.width)
        set(pane, to: pane.frame.width + moved)
    }

    private func set(_ pane: Pane, to width: CGFloat) {
        let width = max(ColumnLayout.narrowest, width)
        chosen[pane.path] = width
        pane.chosenWidth = width
        arrange()
    }

    override func layout() {
        super.layout()
        arrange()
    }

    /// While it hides and shows columns, AppKit may move the keyboard. That is nobody's wish to open another folder.
    private(set) var isArranging = false

    func arrange() {
        let total = bounds.width, height = bounds.height
        guard !panes.isEmpty, total > 0 else { return }
        let wasArranging = isArranging
        isArranging = true
        defer { isArranging = wasArranging }
        let index = panes.firstIndex { $0 === active } ?? panes.count - 1
        let made = ColumnLayout(panes.map { $0.chosenWidth ?? $0.fittingWidth }, active: index,
                                preview: showsPreview ? PreviewShare.besideColumns(Settings.previewShare, in: total) : nil, total: total)
        arrangement = made
        for (pane, width) in zip(panes, made.columns) where width > ColumnLayout.strip {
            pane.isHidden = false
            pane.setStrip(false)
        }
        // AppKit gives the keyboard of a view that is hidden to its neighbour, and that would open the neighbour's folder.
        if let focused = window?.firstResponder as? NSView, let active,
           zip(panes, made.columns).contains(where: { $1 <= ColumnLayout.strip && focused.isDescendant(of: $0) }) { window?.makeFirstResponder(active.table) }
        var x: CGFloat = 0
        for (pane, width) in zip(panes, made.columns) {
            pane.isHidden = width == 0
            pane.setStrip(width == ColumnLayout.strip)
            let frame = NSRect(x: x, y: 0, width: max(width, ColumnLayout.strip), height: height)
            if pane.frame != frame { pane.frame = frame }
            x += width
        }
        guard let preview else { return }
        preview.isHidden = !showsPreview
        let frame = NSRect(x: x, y: 0, width: max(made.preview, 1), height: height)
        if showsPreview, preview.frame != frame { preview.frame = frame }
    }
}
