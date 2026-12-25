import AppKit
import FXCore

/// Tells when files held over it have left.
final class PlacesTableView: NSTableView {
    var onDragEnd: (() -> Void)?

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        onDragEnd?()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        super.draggingEnded(sender)
        onDragEnd?()
    }
}

final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate {
    enum Row: Equatable {
        case header(String)
        case place(name: String, symbol: String, path: String)
    }

    var onPick: ((String) -> Void)?
    /// Replaced by the snapshot tool, so pictures show no personal names.
    static var fixedRows: [Row]?

    /// The rows have moved, or there are others.
    var onLayout: (() -> Void)?

    var onDrop: ((Request, _ place: String) -> Void)?

    let table = PlacesTableView()
    private let drops = DropHandler()
    private(set) var rows: [Row] = []
    private var currentPath = ""

    static let favourites: [(name: String, symbol: String, path: String)] = {
        let home = NSHomeDirectory()
        return [
            ("Home", Theme.Icon.home, home),
            ("Desktop", Theme.Icon.desktop, home + "/Desktop"),
            ("Documents", Theme.Icon.document, home + "/Documents"),
            ("Downloads", Theme.Icon.downloads, home + "/Downloads"),
            ("dev", Theme.Icon.development, home + "/dev"),
            ("Applications", Theme.Icon.applications, "/Applications"),
        ]
    }()

    override func loadView() {
        // Not `.sourceList`, which brings a surface of its own. The sky is behind it.
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = 28
        table.headerView = nil
        table.floatsGroupRows = false
        table.rowSizeStyle = .default
        table.addTableColumn(NSTableColumn(identifier: .init("place")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Places")
        table.registerForDraggedTypes([.fileURL])
        table.draggingDestinationFeedbackStyle = .sourceList
        table.onDragEnd = { [weak self] in self?.drops.end() }
        drops.onSpring = { [weak self] in self?.onPick?($0) }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view = NSView(frame: NSRect(x: 0, y: 0, width: 190, height: 600))
        view.addSubview(scroll)
        // Below the toolbar, so that places never pass under its buttons.
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        onLayout?()
    }

    /// Where the last place on show ends, from the top of `other`.
    func textEnd(in other: NSView) -> CGFloat {
        guard !rows.isEmpty, let clip = table.enclosingScrollView?.contentView else { return 0 }
        let end = table.convert(table.rect(ofRow: rows.count - 1), to: other).maxY
        return min(end, clip.convert(clip.bounds, to: other).maxY)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self, selector: #selector(reload), name: name, object: nil)
        }
        reload()
    }

    @objc func reload() {
        if let fixed = Self.fixedRows { return show(fixed) }
        let favourites = Self.favourites
        Task {
            // A disconnected server can make these calls hang, so not on the main thread.
            let found = await Task.detached { () -> [Row] in
                var rows: [Row] = [.header("Favourites")]
                for place in favourites where PathTools.isFolder(place.path) {
                    rows.append(.place(name: place.name, symbol: place.symbol, path: place.path))
                }
                rows.append(.header("Volumes"))
                let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsInternalKey]
                for url in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? [] {
                    let values = try? url.resourceValues(forKeys: Set(keys))
                    let path = PathTools.normalize(url.path(percentEncoded: false))
                    rows.append(.place(name: values?.volumeName ?? PathTools.name(of: path),
                                       symbol: values?.volumeIsInternal == true ? Theme.Icon.internalDisk : Theme.Icon.externalDisk, path: path))
                }
                return rows
            }.value
            show(found)
        }
    }

    private func show(_ new: [Row]) {
        rows = new
        table.reloadData()
        highlight(currentPath)
        onLayout?()
    }

    func highlight(_ path: String) {
        currentPath = path
        let match = rows.firstIndex { if case .place(_, _, path) = $0 { true } else { false } }
        table.selectRowIndexes(match.map { [$0] } ?? [], byExtendingSelection: false)
    }

    @objc private func clicked() { pick(table.clickedRow) }

    private func pick(_ row: Int) {
        if rows.indices.contains(row), case .place(_, _, let path) = rows[row] { onPick?(path) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    private func isHeader(_ row: Int) -> Bool { if case .header = rows[row] { true } else { false } }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { PlaceRowView() }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        !isHeader(row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        // Arrow keys move through places too; clicks are handled by `clicked`.
        let row = table.selectedRow
        guard NSApp.currentEvent?.type == .keyDown, view.window?.firstResponder === table,
              rows.indices.contains(row), case .place(_, _, let path) = rows[row], path != currentPath else { return }
        onPick?(path)
    }

    // MARK: Drops

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        // Near the edge of a row AppKit offers the gap between two. Places have no order to change, so take the row itself.
        let row = operation == .on ? row : table.row(at: table.convert(info.draggingLocation, from: nil))
        guard rows.indices.contains(row), case .place(_, _, let path) = rows[row] else { drops.end(); return [] }
        table.setDropRow(row, dropOperation: .on)
        return drops.validate(info, onto: path, springs: path != currentPath)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        guard rows.indices.contains(row), case .place(let name, _, let path) = rows[row],
              let request = drops.accept(info, onto: path) else { return false }
        onDrop?(request, name)
        return true
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        var leading = label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2)
        switch rows[row] {
        case .header(let title):
            // Not the cell's `textField`: AppKit would restyle it, too faint to read in dark mode.
            label.stringValue = title
            label.font = Theme.font(11, .semibold)
            label.textColor = Theme.onSkySecondary
        case .place(let name, let symbol, let path):
            label.stringValue = name
            label.textColor = Theme.onSky
            label.setAccessibilityLabel(name)
            cell.toolTip = path
            let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
            icon.setAccessibilityElement(false)
            icon.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(icon)
            icon.contentTintColor = Theme.onSky
            icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
            leading = label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 28)
            NSLayoutConstraint.activate([
                icon.centerXAnchor.constraint(equalTo: cell.leadingAnchor, constant: 12),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            leading,
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
