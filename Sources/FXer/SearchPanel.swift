import AppKit
import FXCore

/// A list over the window that is searched by typing. It looks and works like ⌘K. Each kind of it says what its rows are and what choosing one does.
class SearchPanel: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private final class Panel: NSPanel {
        var onKey: ((NSEvent) -> Bool)?
        override var canBecomeKey: Bool { true }
        /// Before the menu bar takes it.
        override func performKeyEquivalent(with event: NSEvent) -> Bool { onKey?(event) == true || super.performKeyEquivalent(with: event) }
    }
    private let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
    let field = NSTextField(), table = NSTableView()
    let status = NSTextField(labelWithString: ""), hints = NSTextField(labelWithString: "")
    private let scroll = QuietScrollView()

    /// Not asked of the panel: a check never has it on the screen.
    private(set) var isVisible = false
    var contentView: NSView { panel.contentView! }

    /// - Parameters:
    ///   - name: of the list, for VoiceOver.
    ///   - placeholder: what to type.
    init(_ name: String, placeholder: String, hints words: String) {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.setAccessibilityTitle(name)
        panel.onKey = { [weak self] in self?.takesKey($0) == true }

        let back = PaletteBackground()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.font(18)
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        ask(placeholder)
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.rowHeight = 32
        table.addTableColumn(NSTableColumn(identifier: .init("row")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel(name)
        scroll.fadeColour = Theme.palette
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        hints.stringValue = words
        for label in [status, hints] {
            label.font = Theme.font(11)
            label.textColor = Theme.secondary
        }
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        let top = LineView(), bottom = LineView()
        for view in [field, top, scroll, bottom, status, hints] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18), field.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18),
            field.topAnchor.constraint(equalTo: back.topAnchor, constant: 14), top.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 13),
            top.leadingAnchor.constraint(equalTo: back.leadingAnchor), top.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: top.bottomAnchor), scroll.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: back.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            bottom.leadingAnchor.constraint(equalTo: back.leadingAnchor), bottom.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -30),
            status.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18), status.centerYAnchor.constraint(equalTo: back.bottomAnchor, constant: -15),
            hints.leadingAnchor.constraint(greaterThanOrEqualTo: status.trailingAnchor, constant: 12),
            hints.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18), hints.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])
        panel.contentView = back
        panel.initialFirstResponder = field
        NotificationCenter.default.addObserver(self, selector: #selector(lostKeyboard), name: NSWindow.didResignKeyNotification, object: panel)
    }

    func ask(_ placeholder: String) {
        field.placeholderString = placeholder
        field.setAccessibilityLabel(placeholder)
    }

    // MARK: What each kind says

    var rowCount: Int { 0 }
    func isSelectable(_ row: Int) -> Bool { true }
    func height(ofRow row: Int) -> CGFloat { 32 }
    func view(ofRow row: Int) -> NSView? { nil }
    /// The text changed. Whoever answers calls `reload`.
    func search() {}
    /// Other rows are in view.
    func rowsShown(_ rows: Range<Int>) {}
    /// Return, or a click.
    func choose(_ row: Int) {}
    func takesKey(_ event: NSEvent) -> Bool { false }

    /// - Parameter first: the row to begin with.
    func reload(selecting first: Int?) {
        table.reloadData()
        if let first { select(first) }
        table.layoutSubtreeIfNeeded()
        scrolled()
    }

    func select(_ row: Int) {
        table.selectRowIndexes([row], byExtendingSelection: false)
        // With the heading above it.
        if row == 1, !isSelectable(0) { table.scrollRowToVisible(0) } else { table.scrollRowToVisible(row) }
    }

    /// A cell for one line of the list, used again.
    var cell: PaletteCell { table.makeView(withIdentifier: PaletteCell.id, owner: nil) as? PaletteCell ?? PaletteCell() }

    // MARK: Opening and closing

    func show(over window: NSWindow) {
        let frame = window.frame, width = min(640, frame.width - 48), height = min(420, frame.height - 90)
        isVisible = true
        panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.maxY - 64 - height, width: width, height: height), display: false)
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        panel.layoutIfNeeded()
        scrolled()
    }

    func close() {
        guard isVisible else { return }
        isVisible = false
        let parent = panel.parent
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        parent?.makeKey()
    }

    /// Clicking another FXer window closes it. Switching to another app and back does not.
    @objc private func lostKeyboard() {
        Task {
            guard NSApp.isActive, panel.isVisible, !panel.isKeyWindow else { return }
            let next = NSApp.keyWindow
            close()
            if let next, next !== panel { next.makeKey() }
        }
    }

    // MARK: Keys and clicks

    func controlTextDidChange(_ notification: Notification) { search() }

    @objc private func scrolled() {
        let shown = table.rows(in: table.visibleRect)
        if shown.length > 0 { rowsShown((shown.location..<shown.location + shown.length).clamped(to: 0..<rowCount)) }
    }

    func submit() { if table.selectedRow >= 0, table.selectedRow < rowCount { choose(table.selectedRow) } else { NSSound.beep() } }

    @objc private func clicked() { if table.clickedRow >= 0, isSelectable(table.clickedRow) { choose(table.clickedRow) } }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        let row = table.selectedRow
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.moveUp(_:)): if let next = (0..<max(0, row)).last(where: isSelectable) { select(next) }
        case #selector(NSResponder.moveDown(_:)): if let next = (row + 1..<max(row + 1, rowCount)).first(where: isSelectable) { select(next) }
        default: return false
        }
        return true
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { rowCount }
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { height(ofRow: row) }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { isSelectable(row) }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let made = SelectedRowView()
        made.isAlwaysEmphasized = true
        return made
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { view(ofRow: row) }
}
