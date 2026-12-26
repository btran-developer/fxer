import AppKit
import FXCore

/// Every worktree of a project, the ones used last first, to search by typing. It looks and works like ⌘K.
final class WorktreeList: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    var onPick: ((Worktree) -> Void)?

    private final class Panel: NSPanel { override var canBecomeKey: Bool { true } }
    private let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
    let field = NSTextField(), table = NSTableView()
    private let scroll = QuietScrollView()
    private let status = NSTextField(labelWithString: "")
    private var all: [Worktree] = [], used: [String: Date] = [:], labels: [String: String] = [:]
    /// What the text leaves.
    private(set) var rows: [Worktree] = []
    private(set) var counts = WorktreeCounts()

    var isVisible: Bool { panel.isVisible }
    var contentView: NSView { panel.contentView! }

    override init() {
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.setAccessibilityTitle("Worktrees")

        let back = PaletteBackground()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.font(18)
        field.placeholderString = "Branch or folder of a worktree"
        field.setAccessibilityLabel("Branch or folder of a worktree")
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.refusesFirstResponder = true
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.rowHeight = 32
        table.addTableColumn(NSTableColumn(identifier: .init("worktree")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Worktrees")
        scroll.fadeColour = Theme.palette
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(countShown), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        let hints = NSTextField(labelWithString: "↩ Go There    esc Close")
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

    // MARK: Opening and closing

    func show(_ trees: [Worktree], used: [String: Date], over window: NSWindow) {
        fill(trees, used: used)
        let frame = window.frame, width = min(640, frame.width - 48), height = min(420, frame.height - 90)
        panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.maxY - 64 - height, width: width, height: height), display: false)
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        panel.layoutIfNeeded()
        countShown()
    }

    /// Without the window, which a test doesn't show.
    func fill(_ trees: [Worktree], used: [String: Date]) {
        counts.stop()
        counts = WorktreeCounts()
        counts.onCount = { [weak self] path, _ in self?.redraw(path) }
        all = WorktreeChoice.byUse(trees, used: used)
        self.used = used
        labels = WorktreeChoice.labels(all, most: 48)
        field.stringValue = ""
        search()
    }

    func close() {
        counts.stop()
        guard panel.isVisible else { return }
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

    // MARK: Searching

    func controlTextDidChange(_ notification: Notification) { search() }

    /// Every word somewhere in the branch or the place, in any order.
    private func search() {
        let words = field.stringValue.split(separator: " ")
        rows = all.filter { tree in
            let text = tree.checkedOut + " " + tree.path
            return words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
        status.stringValue = rows.count == all.count ? "\(all.count.formatted()) worktrees, the ones used last first" : rows.isEmpty ? "No worktree is called that" : "\(rows.count.formatted()) of \(all.count.formatted()) worktrees"
        table.reloadData()
        // Return goes somewhere else, so the one somebody is in isn't the first choice.
        if let first = rows.firstIndex(where: { !$0.isCurrent }) ?? rows.indices.first { select(first) }
        table.layoutSubtreeIfNeeded()
        countShown()
    }

    private func select(_ row: Int) {
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func countShown() {
        let shown = table.rows(in: table.visibleRect)
        guard shown.length > 0 else { return }
        counts.want((shown.location..<shown.location + shown.length).filter(rows.indices.contains).map { rows[$0].path })
    }

    private func redraw(_ path: String) {
        guard let row = rows.firstIndex(where: { $0.path == path }), let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? PaletteCell else { return }
        write(rows[row], on: cell)
    }

    // MARK: Choosing

    private func submit() {
        guard rows.indices.contains(table.selectedRow) else { return NSSound.beep() }
        let tree = rows[table.selectedRow]
        close()
        onPick?(tree)
    }

    @objc private func clicked() { if table.clickedRow >= 0 { submit() } }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit()
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.moveUp(_:)): if table.selectedRow > 0 { select(table.selectedRow - 1) }
        case #selector(NSResponder.moveDown(_:)): if table.selectedRow + 1 < rows.count { select(table.selectedRow + 1) }
        default: return false
        }
        return true
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let made = SelectedRowView()
        made.isAlwaysEmphasized = true
        return made
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: PaletteCell.id, owner: nil) as? PaletteCell ?? PaletteCell()
        write(rows[row], on: cell)
        return cell
    }

    private func write(_ tree: Worktree, on cell: PaletteCell) {
        let when = used[tree.path].map { $0.formatted(.relative(presentation: .named)) }
        cell.show(labels[tree.path] ?? tree.name, detail: SmallFile.displayable(tree.location), trailing: [counts.known[tree.path] ?? "…", when].compactMap(\.self).joined(separator: "  ·  "),
                  isTicked: tree.isCurrent, help: tree.explained(used[tree.path]))
    }
}
