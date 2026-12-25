import AppKit
import FXCore

/// One table of files: the whole list, or a single column.
final class Pane: NSView, BrowserModelDelegate {
    let table = FileTableView()
    let scroll = NSScrollView()
    let isColumn: Bool
    /// Where the rows come from. The pane being worked in shows the tab's own model; every other column has a small one.
    private(set) var model: BrowserModel
    /// Rows as the table last saw them, which is what names an anchor after a change.
    var rows: [ListRow] = []
    var quiet: [FileItem] = []
    var isQuietExpanded = false
    /// The rows were there before the folder was opened, so whatever is selected by now counts.
    var isAhead = false
    /// Once the rows are there, the first is selected.
    var selectsFirst = false
    /// The folder in here that the next column shows.
    var leadsTo: String?
    var path: String
    /// A width somebody chose. Otherwise the names decide.
    var chosenWidth: CGFloat?
    private var onChange: ((Pane) -> Void)?
    private let note = NSTextField(labelWithString: "")
    let divider = ColumnDivider()

    init(_ model: BrowserModel, isColumn: Bool) {
        self.model = model
        self.isColumn = isColumn
        path = model.path
        super.init(frame: NSRect(x: 0, y: 0, width: 220, height: 400))
        table.pane = self
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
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
            NSLayoutConstraint.activate([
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
            scroll.trailingAnchor.constraint(equalTo: isColumn ? divider.leadingAnchor : trailingAnchor),
        ])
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
        let longest = rows.compactMap(\.item).sorted { $0.name.utf16.count > $1.name.utf16.count }.prefix(20)
        let font = Theme.font(13)
        // Folders of projects have a mark after their name.
        let mark: CGFloat = model.project == nil ? 22 + Theme.rowGap : 0
        let widest = longest.map { ($0.name as NSString).size(withAttributes: [.font: font]).width + ($0.isFolder ? mark : 0) }.max() ?? 120
        // Icon, gaps, the mark, the arrow and the table's own margins.
        return min(max(widest.rounded(.up) + 98 + ColumnDivider.width, Theme.columnWidths.lowerBound), Theme.columnWidths.upperBound)
    }
}

/// Between two columns. Drag it, or double-click it to fit the names.
final class ColumnDivider: NSView {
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

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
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

/// Columns side by side, and the preview of a file at the end. Lays them out; what is in them is decided elsewhere.
final class ColumnsView: NSScrollView {
    final class Strip: NSView { override var isFlipped: Bool { true } }
    private let strip = Strip()
    private(set) var panes: [Pane] = []
    private(set) var preview: NSView?
    /// Remembered while the tab is open.
    private var chosen: [String: CGFloat] = [:]

    init() {
        super.init(frame: .zero)
        automaticallyAdjustsContentInsets = false
        documentView = strip
        backgroundColor = Theme.page
        hasHorizontalScroller = true
        autohidesScrollers = true
        horizontalScrollElasticity = .allowed
        verticalScrollElasticity = .none
        setAccessibilityLabel("Columns")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ new: [Pane], preview: NSView?) {
        for pane in panes where !new.contains(where: { $0 === pane }) { pane.removeFromSuperview() }
        if self.preview !== preview { self.preview?.removeFromSuperview() }
        panes = new
        self.preview = preview
        for pane in new where pane.superview !== strip {
            pane.chosenWidth = chosen[pane.path]
            pane.divider.onDrag = { [weak self, weak pane] moved in
                guard let self, let pane else { return }
                set(pane, to: max(110, pane.frame.width + moved))
            }
            pane.divider.onFit = { [weak self, weak pane] in
                guard let self, let pane else { return }
                chosen[pane.path] = nil
                pane.chosenWidth = nil
                arrange()
            }
            strip.addSubview(pane)
        }
        if let preview, preview.superview !== strip { strip.addSubview(preview) }
        arrange()
    }

    private func set(_ pane: Pane, to width: CGFloat) {
        chosen[pane.path] = width
        pane.chosenWidth = width
        arrange()
    }

    override func tile() {
        super.tile()
        arrange()
    }

    func arrange() {
        let height = contentSize.height
        var x: CGFloat = 0
        for pane in panes {
            let width = pane.chosenWidth ?? pane.fittingWidth
            let frame = NSRect(x: x, y: 0, width: width, height: height)
            if pane.frame != frame { pane.frame = frame }
            x += width
        }
        if let preview {
            // The rest of the window, or enough to read in.
            let width = max(280, contentSize.width - x)
            let frame = NSRect(x: x, y: 0, width: width, height: height)
            if preview.frame != frame { preview.frame = frame }
            x += width
        }
        let size = NSSize(width: max(x, contentSize.width), height: height)
        if strip.frame.size != size { strip.setFrameSize(size) }
    }

    /// Keeps the column in use in view, and what comes after it if there is room.
    func reveal(_ pane: Pane) {
        let after = panes.firstIndex { $0 === pane }.map { $0 + 1 < panes.count ? panes[$0 + 1] : preview } ?? nil
        if let after { strip.scrollToVisible(after.frame) }
        strip.scrollToVisible(pane.frame)
    }
}
