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

final class SidebarViewController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    enum Row: Equatable {
        case header(String)
        case place(name: String, symbol: String, path: String)
    }

    var onPick: ((String) -> Void)?
    var onOpenTab: ((String) -> Void)?
    /// Replaced by the developer tools, so pictures show no personal names.
    static var fixedVolumes: [Row]?
    private nonisolated static let favourites = "Favourites", volumes = "Volumes"
    private static let dragged = NSPasteboard.PasteboardType("dev.btran.fxer.place")

    /// The rows have moved, or there are others.
    var onLayout: (() -> Void)?

    var onDrop: ((Request, _ place: String) -> Void)?
    var onEmptyTrash: (() -> Void)?

    let table = PlacesTableView()
    private let drops = DropHandler()
    private(set) var rows: [Row] = []
    private var currentPath = ""
    private var loading: Task<Void, Never>?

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
        table.registerForDraggedTypes([.fileURL, Self.dragged])
        table.menu = NSMenu()
        table.menu?.delegate = self
        table.draggingDestinationFeedbackStyle = .sourceList
        table.onDragEnd = { [weak self] in self?.drops.end(); self?.folders = [:] }
        drops.onSpring = { [weak self] in self?.onPick?($0) }
        let scroll = QuietScrollView()
        scroll.fadesByMask = true
        scroll.documentView = table
        scroll.drawsBackground = false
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
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: Places.didChange, object: nil)
        // What another window found last, so that a new tab doesn't open without its places.
        rows = Self.found
        table.reloadData()
        reload()
    }

    private static var found: [Row] = []

    @objc func reload() {
        let favourites = Places.all, fixed = Self.fixedVolumes
        let trash = Row.place(name: "Trash", symbol: Theme.Icon.trash, path: TrashPlace.path)
        loading?.cancel()
        loading = Task {
            // A disconnected server can make these calls hang, so not on the main thread.
            let found = await Task.detached { () -> [Row] in
                var rows: [Row] = [.header(Self.favourites)]
                for place in favourites where PathTools.isFolder(place.path) {
                    rows.append(.place(name: place.name, symbol: place.symbol, path: place.path))
                }
                if let fixed { return rows + fixed + [trash] }
                rows.append(.header(Self.volumes))
                let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsInternalKey]
                for url in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: .skipHiddenVolumes) ?? [] {
                    let values = try? url.resourceValues(forKeys: Set(keys))
                    let path = PathTools.normalize(url.path(percentEncoded: false))
                    rows.append(.place(name: values?.volumeName ?? PathTools.name(of: path),
                                       symbol: values?.volumeIsInternal == true ? Theme.Icon.internalDisk : Theme.Icon.externalDisk, path: path))
                }
                return rows + [trash]
            }.value
            if !Task.isCancelled { show(found) }
        }
    }

    private func show(_ new: [Row]) {
        Self.found = new
        guard new != rows else { return }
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

    /// The rows between the two headings.
    private var favouriteRows: Range<Int> { 1..<max(1, rows.indices.dropFirst().first { isHeader($0) } ?? rows.count) }

    private func path(at row: Int) -> String? {
        if rows.indices.contains(row), case .place(_, _, let path) = rows[row] { path } else { nil }
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard favouriteRows.contains(row), let path = path(at: row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(path, forType: Self.dragged)
        return item
    }

    /// Folders held over the gap between two favourites, or over their heading, would become favourites themselves.
    private func newFavourites(_ info: any NSDraggingInfo, _ row: Int, _ operation: NSTableView.DropOperation) -> [String] {
        guard operation == .above ? (favouriteRows.lowerBound...favouriteRows.upperBound).contains(row) : row == 0 else { return [] }
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        let paths = urls.map(\.standardizedPath)
        return paths.allSatisfy { isFolder($0) } ? paths : []
    }

    private var folders: [String: Bool] = [:]

    /// No at first: the answer is fetched off the main thread and is there for the next mouse move. Not every app marks its folders.
    private func isFolder(_ path: String) -> Bool {
        if let known = folders[path] { return known }
        folders[path] = false
        Task {
            let found = await Task.detached { PathTools.isFolder(path) }.value
            // Forgotten when the drag ends.
            folders[path] = found
        }
        return false
    }

    func tableView(_ tableView: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int, proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        if info.draggingPasteboard.string(forType: Self.dragged) != nil {
            drops.end()
            table.setDropRow(min(max(row, favouriteRows.lowerBound), favouriteRows.upperBound), dropOperation: .above)
            return .move
        }
        if !newFavourites(info, row, operation).isEmpty {
            drops.end()
            table.setDropRow(max(row, favouriteRows.lowerBound), dropOperation: .above)
            let mask = info.draggingSourceOperationMask
            return [NSDragOperation.copy, .link, .generic].first(where: mask.contains) ?? []
        }
        // Files can only go into a place, so near its edge take the row itself.
        let row = operation == .on ? row : table.row(at: table.convert(info.draggingLocation, from: nil))
        guard let path = path(at: row) else { drops.end(); return [] }
        table.setDropRow(row, dropOperation: .on)
        return drops.validate(info, onto: path, springs: path != currentPath)
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int, dropOperation operation: NSTableView.DropOperation) -> Bool {
        let next = favouriteRows.contains(row) ? path(at: row) : nil
        if let moved = info.draggingPasteboard.string(forType: Self.dragged) {
            // Only what is in the list: any app can put a text on the pasteboard.
            guard Places.paths.contains(moved) else { return false }
            Places.move(moved, before: next)
            return true
        }
        let new = newFavourites(info, row, operation)
        if !new.isEmpty {
            Task { Places.add(await Task.detached { new.filter(PathTools.isFolder) }.value, before: next) }
            return true
        }
        guard rows.indices.contains(row), case .place(let name, _, let path) = rows[row],
              let request = drops.accept(info, onto: path) else { return false }
        onDrop?(request, name)
        return true
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) { fill(menu, for: table.clickedRow) }

    func fill(_ menu: NSMenu, for row: Int) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, _ path: String, isEnabled: Bool = true) {
            let item = NSMenuItem(title: title, action: isEnabled ? action : nil, keyEquivalent: "")
            item.target = self
            item.representedObject = path
            menu.addItem(item)
        }
        if let path = path(at: row) {
            add("Open", #selector(openPlace), path)
            add("Open in New Tab", #selector(openPlaceInTab), path)
            if path == TrashPlace.path {
                add("Open in Finder", #selector(openTrashInFinder), path)
                menu.addItem(.separator())
                add("Empty Trash…", #selector(emptyTrash), path, isEnabled: TrashPlace.obstacle == nil)
            }
            guard favouriteRows.contains(row) else { return }
            menu.addItem(.separator())
            add("Move Up", #selector(raisePlace), path, isEnabled: row > favouriteRows.lowerBound)
            add("Move Down", #selector(lowerPlace), path, isEnabled: row < favouriteRows.upperBound - 1)
            menu.addItem(.separator())
            add("Remove from Sidebar", #selector(removePlace), path)
        } else {
            let isThere = Places.paths.contains(currentPath)
            add(isThere ? "This Folder Is in the Sidebar" : "Add “\(Places.place(currentPath).name)” to Sidebar", #selector(addPlace), currentPath, isEnabled: !isThere)
            add("Restore Standard Places", #selector(restorePlaces), "", isEnabled: Places.paths != Places.standard.map(\.path))
        }
    }

    @objc private func openPlace(_ sender: NSMenuItem) { if let path = sender.representedObject as? String { onPick?(path) } }
    @objc private func openPlaceInTab(_ sender: NSMenuItem) { if let path = sender.representedObject as? String { onOpenTab?(path) } }
    @objc private func removePlace(_ sender: NSMenuItem) { if let path = sender.representedObject as? String { Places.remove(path) } }
    @objc private func addPlace(_ sender: NSMenuItem) { if let path = sender.representedObject as? String { Places.add([path]) } }
    @objc private func openTrashInFinder(_ sender: NSMenuItem) { TrashPlace.openInFinder() }
    @objc private func emptyTrash(_ sender: NSMenuItem) { onEmptyTrash?() }
    @objc private func restorePlaces(_ sender: NSMenuItem) { Places.restore() }

    @objc private func raisePlace(_ sender: NSMenuItem) { shift(sender, by: -1) }
    @objc private func lowerPlace(_ sender: NSMenuItem) { shift(sender, by: 2) }

    private func shift(_ sender: NSMenuItem, by step: Int) {
        guard let path = sender.representedObject as? String, let row = favouriteRows.first(where: { self.path(at: $0) == path }) else { return }
        Places.move(path, before: favouriteRows.contains(row + step) ? self.path(at: row + step) : nil)
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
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
