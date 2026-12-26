import AppKit
import FXCore
import Synchronization

/// Cmd-K: one box for folders, files, commands, paths and the manual.
///
/// Every search runs in the background on a snapshot. Typing never waits for one, and a newer one cancels it.
final class Palette: NSObject, NSTextFieldDelegate, NSTableViewDataSource, NSTableViewDelegate {
    struct Entry {
        enum Action {
            case place(PaletteSearch.Place)
            case command(MenuCommands.Command)
            case topic(Manual.Topic)
            case tab(NSWindow, path: String)
            case nothing
        }

        let title: String
        let detail: String
        let trailing: String
        let action: Action
        var isEnabled = true
    }

    enum Row {
        case header(String)
        case entry(Entry)
    }

    var onOpen: ((PaletteSearch.Place, _ reveal: Bool) -> Void)?
    var onCommand: ((NSMenuItem) -> Void)?
    var onTopic: ((Manual.Topic) -> Void)?
    var onTab: ((NSWindow) -> Void)?

    private final class Panel: NSPanel {
        var onReveal: (() -> Void)?
        override var canBecomeKey: Bool { true }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command, event.charactersIgnoringModifiers == "\r" {
                onReveal?()
                return true
            }
            return super.performKeyEquivalent(with: event)
        }
    }

    private let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420), styleMask: [.borderless], backing: .buffered, defer: true)
    let field = NSTextField()
    let table = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private(set) var rows: [Row] = []

    private var folder = ""
    private var home = NSHomeDirectory()
    private var commands: [MenuCommands.Command] = []
    /// Those that are open besides this one.
    private var tabs: [(window: NSWindow, path: String)] = []
    private var index: FileIndex?
    private var indexing: Task<Void, Never>?
    private var searching: Task<Void, Never>?
    /// The text the rows on screen belong to.
    private var shownText: String?
    /// Return was pressed before the rows for the text were there.
    private var waitingToOpen: (reveal: Bool, Void)? { didSet { if waitingToOpen == nil { patience?.cancel(); patience = nil } } }
    /// Ends the wait for names after Return.
    private var patience: Task<Void, Never>?
    private var isIndexing = false
    /// For the developer tools: called once new rows are laid out.
    var onResults: (() -> Void)?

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
        panel.onReveal = { [weak self] in self?.submit(reveal: true) }
        panel.setAccessibilityTitle("Go to anything")

        let back = PaletteBackground()
        let glass = NSImageView(image: NSImage(systemSymbolName: Theme.Icon.search, accessibilityDescription: nil)!)
        glass.contentTintColor = Theme.secondary
        glass.symbolConfiguration = .init(pointSize: 16, weight: .medium)
        glass.setAccessibilityElement(false)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = Theme.font(18)
        field.placeholderString = "Folder, file, command or path"
        field.setAccessibilityLabel("Folder, file, command or path")
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self

        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.floatsGroupRows = false
        table.refusesFirstResponder = true
        table.intercellSpacing = NSSize(width: 0, height: 1)
        table.addTableColumn(NSTableColumn(identifier: .init("entry")))
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityLabel("Results")
        let scroll = QuietScrollView()
        scroll.fadeColour = Theme.palette
        scroll.documentView = table
        scroll.drawsBackground = false

        let hints = NSTextField(labelWithString: "↩ Open    ⌘↩ Show in Folder    esc Close")
        for label in [status, hints] {
            label.font = Theme.font(11)
            label.textColor = Theme.secondary
        }
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        let top = LineView(), bottom = LineView()
        for view in [glass, field, top, scroll, bottom, status, hints] {
            view.translatesAutoresizingMaskIntoConstraints = false
            back.addSubview(view)
        }
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18),
            glass.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            glass.widthAnchor.constraint(equalToConstant: 20),
            field.leadingAnchor.constraint(equalTo: glass.trailingAnchor, constant: 10),
            field.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18),
            field.topAnchor.constraint(equalTo: back.topAnchor, constant: 14),
            top.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 13),
            top.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: top.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottom.topAnchor),
            bottom.leadingAnchor.constraint(equalTo: back.leadingAnchor),
            bottom.trailingAnchor.constraint(equalTo: back.trailingAnchor),
            bottom.bottomAnchor.constraint(equalTo: back.bottomAnchor, constant: -30),
            status.leadingAnchor.constraint(equalTo: back.leadingAnchor, constant: 18),
            status.centerYAnchor.constraint(equalTo: back.bottomAnchor, constant: -15),
            hints.leadingAnchor.constraint(greaterThanOrEqualTo: status.trailingAnchor, constant: 12),
            hints.trailingAnchor.constraint(equalTo: back.trailingAnchor, constant: -18),
            hints.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])
        panel.contentView = back
        panel.initialFirstResponder = field
        NotificationCenter.default.addObserver(self, selector: #selector(lostKeyboard), name: NSWindow.didResignKeyNotification, object: panel)
    }

    // MARK: Opening and closing

    /// `commands` are gathered by the caller, before the palette takes the keyboard and changes what can run.
    func show(on window: NSWindow, folder: String, root: String, commands: [MenuCommands.Command], tabs: [(window: NSWindow, path: String)] = []) {
        self.folder = folder
        self.commands = commands
        self.tabs = tabs
        field.stringValue = ""
        waitingToOpen = nil
        shownText = nil
        if index?.root != root { index = nil }

        let frame = window.frame, width = min(640, frame.width - 48), height = min(420, frame.height - 90)
        panel.setFrame(NSRect(x: frame.midX - width / 2, y: frame.maxY - 64 - height, width: width, height: height), display: false)
        window.addChildWindow(panel, ordered: .above)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(field)
        // Without a text there is nothing to look up on the disk, so the first rows are there at once.
        show(search().run(""), for: "")
        reindex(root)
    }

    func close() {
        guard panel.isVisible else { return }
        indexing?.cancel()
        searching?.cancel()
        waitingToOpen = nil
        let parent = panel.parent
        parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        parent?.makeKey()
    }

    /// Clicking another FXer window closes it. Switching to another app and back does not.
    @objc private func lostKeyboard() {
        Task {
            guard NSApp.isActive, panel.isVisible, !panel.isKeyWindow, panel.attachedSheet == nil else { return }
            let next = NSApp.keyWindow
            close()
            if let next, next !== panel { next.makeKey() }
        }
    }

    /// What can run may become known a moment later, as with the GitHub link.
    func update(obstacle: String?, to action: Selector) {
        guard let number = commands.firstIndex(where: { $0.item.action == action }), commands[number].obstacle != obstacle else { return }
        let old = commands[number]
        commands[number] = .init(item: old.item, title: old.title, menu: old.menu, keys: old.keys, obstacle: obstacle)
        if isVisible { startSearch() }
    }

    /// The last index is used at once, while a new one is made.
    private func reindex(_ root: String) {
        indexing?.cancel()
        isIndexing = true
        showStatus(isReading: true)
        let updates = AsyncStream<FileIndex> { continuation in
            let stop = Flag(), hidden = Settings.showsHidden
            continuation.onTermination = { _ in stop.set() }
            DispatchQueue.global(qos: .userInitiated).async {
                FileIndex.build(root: root, includesHidden: hidden, isCancelled: { stop.isSet }) { continuation.yield($0) }
                continuation.finish()
            }
        }
        indexing = Task {
            for await new in updates where !Task.isCancelled {
                // A partial new index is worse than a whole older one.
                guard new.isComplete || index?.isComplete != true else { continue }
                use(new)
            }
            guard !Task.isCancelled else { return }
            isIndexing = false
            showStatus(isReading: false)
            // Without a last index to wait for, what there is will do.
            if waitingToOpen != nil { startSearch() }
        }
    }

    func use(_ new: FileIndex) {
        index = new
        showStatus(isReading: !new.isComplete)
        if !field.stringValue.isEmpty { startSearch() }
    }

    func stopIndexing() {
        indexing?.cancel()
        isIndexing = false
    }

    #if DEBUG || FXER_TOOLS
    /// As right after the start.
    func forgetNames() { index = nil }

    /// As if just opened with nothing known, and without a window. The names come with `use`.
    func readNames(of root: String, commands: [MenuCommands.Command]) {
        stopIndexing()
        folder = root
        self.commands = commands
        index = nil
        shownText = nil
        waitingToOpen = nil
        isIndexing = true
    }
    #endif

    private func showStatus(isReading: Bool) {
        guard let index else { status.stringValue = "Reading names…"; return }
        let count = index.count.formatted(), name = index.root == home ? "Home" : PathTools.name(of: index.root)
        status.stringValue = index.isComplete ? "\(count) items in \(name)"
            : isReading ? "\(count) items in \(name) so far…" : "The first \(count) items in \(name)"
    }

    // MARK: Searching

    private func search() -> PaletteSearch {
        PaletteSearch(folder: folder, habits: Settings.habits, index: index, commands: commands.map(\.title), manual: ManualLibrary.manual)
    }

    func controlTextDidChange(_ notification: Notification) {
        waitingToOpen = nil
        startSearch()
    }

    private func startSearch() {
        searching?.cancel()
        let text = field.stringValue, search = search()
        searching = Task {
            let results = await Self.run(search, text)
            guard !Task.isCancelled else { return }
            show(results, for: text)
        }
    }

    @concurrent private static func run(_ search: PaletteSearch, _ text: String) async -> PaletteSearch.Results {
        let stop = Flag()
        return await withTaskCancellationHandler { search.run(text, isCancelled: { stop.isSet }) } onCancel: { stop.set() }
    }

    private func show(_ results: PaletteSearch.Results, for text: String) {
        var new: [Row] = []
        func section(_ title: String, _ entries: [Entry]) {
            if !entries.isEmpty { new.append(.header(title)); new += entries.map(Row.entry) }
        }
        func folderEntry(_ path: String) -> Entry {
            Entry(title: path == home ? "Home" : PathTools.name(of: path), detail: short(PathTools.parent(of: path) ?? ""), trailing: "",
                  action: .place(.init(location: FileLocation(path: path), isFolder: true)))
        }
        func placeEntry(_ place: PaletteSearch.Place, relativeTo root: String?) -> Entry {
            let location = place.location, parent = PathTools.parent(of: location.path) ?? ""
            let detail = root.flatMap { PathFormats.relative(parent, to: $0) }.map { $0 == "." ? "" : $0 } ?? short(parent)
            let line = location.line.map { "Line \($0)" + (location.column.map { ", column \($0)" } ?? "") } ?? ""
            return Entry(title: PathTools.name(of: location.path), detail: detail, trailing: line, action: .place(place))
        }

        let manual = ManualLibrary.manual
        let pages = results.manual.compactMap { number -> Entry? in
            guard let manual, manual.topics.indices.contains(number) else { return nil }
            let topic = manual.topics[number]
            return Entry(title: topic.title, detail: manual.chapters[topic.chapter].title, trailing: "", action: .topic(topic))
        }
        if results.isQuestion { section("Manual", pages) }
        section("Path", results.places.map { placeEntry($0, relativeTo: nil) })
        if let missing = results.missing {
            section("Path", [Entry(title: "Nothing there", detail: short(missing), trailing: "", action: .nothing, isEnabled: false)])
        }
        section(text.isEmpty ? "Recent and Frequent" : "Folders", results.folders.map(folderEntry))
        section("Open Tabs", tabs(for: text).map { tab in
            let entry = folderEntry(tab.path)
            return Entry(title: entry.title, detail: entry.detail, trailing: "Tab", action: .tab(tab.window, path: tab.path))
        })
        section("Files", results.files.map { placeEntry($0, relativeTo: index?.root) })
        section("Commands", results.commands.filter { $0 < commands.count }.map { number in
            let command = commands[number]
            return Entry(title: command.title, detail: command.obstacle ?? command.menu, trailing: command.keys, action: .command(command), isEnabled: command.obstacle == nil)
        })
        if !results.isQuestion { section("Manual", pages) }
        if new.isEmpty { new = [.entry(Entry(title: "No matches", detail: "", trailing: "", action: .nothing, isEnabled: false))] }

        // Return waits for the best match, and another one may be in that row now.
        let keepsPlace = shownText == text && waitingToOpen == nil, selected = table.selectedRow
        rows = new
        shownText = text
        table.reloadData()
        let first = rows.firstIndex { if case .entry(let entry) = $0 { entry.isEnabled } else { false } }
        if let row = keepsPlace && rows.indices.contains(selected) && isSelectable(selected) ? selected : first {
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(keepsPlace ? row : 0)
        }
        if let onResults { table.layoutSubtreeIfNeeded(); onResults() }
        guard let waiting = waitingToOpen else { return }
        // Until the names are read, the best match can be a poor one. A path, a command or a page of the manual needs no names.
        let query = text.trimmingCharacters(in: .whitespaces)
        if isIndexing, index?.isComplete != true, results.places.isEmpty, !query.isEmpty, !query.hasPrefix(">"), !query.hasPrefix("?"), !(results.isQuestion && !results.manual.isEmpty) {
            if patience == nil {
                patience = Task { [weak self] in
                    try? await Task.sleep(for: Theme.patience)
                    guard !Task.isCancelled, let self else { return }
                    patience = nil
                    guard let waiting = waitingToOpen, shownText == field.stringValue else { return }
                    waitingToOpen = nil
                    submit(reveal: waiting.reveal)
                }
            }
            return
        }
        waitingToOpen = nil
        submit(reveal: waiting.reveal)
    }

    private func tabs(for text: String) -> [(window: NSWindow, path: String)] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return Array(tabs.prefix(8)) }
        guard !query.hasPrefix(">"), !query.hasPrefix("?"), !tabs.isEmpty else { return [] }
        return FuzzyIndex(tabs.map(\.path)).search(query, limit: 5).map { tabs[$0.index] }
    }

    /// `~/dev` for paths below home.
    private func short(_ path: String) -> String {
        PathFormats.relative(path, to: home).map { $0 == "." ? "~" : "~/" + $0 } ?? path
    }

    // MARK: Choosing

    private func isSelectable(_ row: Int) -> Bool {
        if case .entry(let entry) = rows[row], case .nothing = entry.action { return false }
        if case .header = rows[row] { return false }
        return true
    }

    private func move(_ step: Int) {
        waitingToOpen = nil
        var row = table.selectedRow + step
        while rows.indices.contains(row), !isSelectable(row) { row += step }
        guard rows.indices.contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        // With its heading, when that is just above.
        table.scrollRowToVisible(row > 0 && !isSelectable(row - 1) ? row - 1 : row)
        table.scrollRowToVisible(row)
    }

    private func submit(reveal: Bool) {
        // What is on screen may still belong to the letter before.
        guard shownText == field.stringValue else { waitingToOpen = (reveal, ()); return }
        guard rows.indices.contains(table.selectedRow), case .entry(let entry) = rows[table.selectedRow], entry.isEnabled else { NSSound.beep(); return }
        switch entry.action {
        case .nothing: NSSound.beep()
        case .place(let place):
            close()
            onOpen?(place, reveal)
        case .tab(let window, _):
            guard !reveal else { NSSound.beep(); return }
            close()
            onTab?(window)
        case .command(let command):
            guard !reveal else { NSSound.beep(); return }
            close()
            onCommand?(command.item)
        case .topic(let topic):
            close()
            onTopic?(topic)
        }
    }

    /// Tab fills in the selected place, to type on from there.
    private func complete() {
        guard rows.indices.contains(table.selectedRow), case .entry(let entry) = rows[table.selectedRow], case .place(let place) = entry.action else { return }
        let path = short(place.location.path)
        field.stringValue = PathFormats.shell(path).hasPrefix("'") ? path.replacing(" ", with: "\\ ") : path
        if place.isFolder, !field.stringValue.hasSuffix("/") { field.stringValue += "/" }
        field.currentEditor()?.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        waitingToOpen = nil
        startSearch()
    }

    @objc private func clicked() { if table.clickedRow >= 0 { submit(reveal: NSApp.currentEvent?.modifierFlags.contains(.command) == true) } }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): submit(reveal: false)
        case #selector(NSResponder.cancelOperation(_:)): close()
        case #selector(NSResponder.moveUp(_:)): move(-1)
        case #selector(NSResponder.moveDown(_:)): move(1)
        case #selector(NSResponder.insertTab(_:)): complete()
        default: return false
        }
        return true
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .header = rows[row] { 26 } else { 32 }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { isSelectable(row) }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if let known = tableView.makeView(withIdentifier: SelectedRowView.id, owner: nil) as? SelectedRowView { return known }
        let made = SelectedRowView()
        made.identifier = SelectedRowView.id
        made.isAlwaysEmphasized = true
        return made
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let title):
            let cell = tableView.makeView(withIdentifier: PaletteHeaderCell.id, owner: nil) as? PaletteHeaderCell ?? PaletteHeaderCell()
            cell.label.stringValue = title
            return cell
        case .entry(let entry):
            let cell = tableView.makeView(withIdentifier: PaletteCell.id, owner: nil) as? PaletteCell ?? PaletteCell()
            cell.show(entry)
            return cell
        }
    }
}

/// Set from any thread.
nonisolated final class Flag: Sendable {
    private let value = Atomic(false)
    var isSet: Bool { value.load(ordering: .relaxed) }
    func set() { value.store(true, ordering: .relaxed) }
}

final class PaletteBackground: NSView {
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        Theme.palette.setFill()
        shape.fill()
        Theme.line.setStroke()
        shape.stroke()
    }
}

private final class PaletteHeaderCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("header")
    let label = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        label.font = Theme.font(11, .semibold)
        label.textColor = Theme.secondary
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

final class PaletteCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("entry")
    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")
    private let trailing = NSTextField(labelWithString: "")
    private var shown = ""

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        textField = title
        icon.setAccessibilityElement(false)
        title.font = Theme.font(13)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.init(400), for: .horizontal)
        detail.font = Theme.font(12)
        detail.textColor = Theme.secondary
        detail.lineBreakMode = .byTruncatingMiddle
        detail.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        trailing.font = Theme.font(12)
        trailing.textColor = Theme.secondary
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        for view in [icon, title, detail, trailing] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 18),
            icon.heightAnchor.constraint(equalToConstant: 18),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 9),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.leadingAnchor.constraint(equalTo: title.trailingAnchor, constant: 9),
            detail.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: trailing.leadingAnchor, constant: -12),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            trailing.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A few letters of a place say nothing. The tooltip or the title has it then.
    override func layout() {
        super.layout()
        detail.alphaValue = detail.frame.width < min(64, detail.intrinsicContentSize.width) ? 0 : 1
    }

    private var isEnabled = true
    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }

    private func showColours() {
        let isChosen = backgroundStyle == .emphasized
        title.textColor = isChosen ? Theme.onAccent : isEnabled ? Theme.text : Theme.tertiary
        for label in [detail, trailing] { label.textColor = isChosen ? Theme.onAccentSecondary : isEnabled ? Theme.secondary : Theme.tertiary }
        icon.contentTintColor = isChosen ? Theme.onAccent : Theme.secondary
    }

    /// For another list than ⌘K's: a tick, or nothing, at the front.
    func show(_ title: String, detail: String, trailing: String, isTicked: Bool, help: String) {
        shown = ""
        self.title.stringValue = title
        self.detail.stringValue = detail
        self.trailing.stringValue = trailing
        isEnabled = true
        showColours()
        icon.image = isTicked ? NSImage(systemSymbolName: Theme.Icon.tick, accessibilityDescription: nil) : nil
        toolTip = help
        self.title.setAccessibilityLabel([title, isTicked ? "this one" : "", detail, trailing].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    func show(_ entry: Palette.Entry) {
        title.stringValue = entry.title
        detail.stringValue = entry.detail
        trailing.stringValue = entry.trailing
        isEnabled = entry.isEnabled
        showColours()
        icon.alphaValue = entry.isEnabled ? 1 : 0.4
        title.setAccessibilityLabel([entry.title, entry.detail, entry.trailing].filter { !$0.isEmpty }.joined(separator: ", "))
        switch entry.action {
        case .place(let place):
            let path = place.location.path
            shown = path
            let item = FileItem(path: path, name: PathTools.name(of: path), isFolder: place.isFolder)
            icon.image = IconProvider.shared.icon(for: item) { [weak self] image in
                if self?.shown == path { self?.icon.image = image }
            }
        case .tab:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.tab, accessibilityDescription: nil)
        case .command(let command):
            shown = ""
            icon.image = command.item.image?.isTemplate == true ? command.item.image : NSImage(systemSymbolName: Theme.Icon.command, accessibilityDescription: nil)
        case .topic:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.manual, accessibilityDescription: nil)
        case .nothing:
            shown = ""
            icon.image = NSImage(systemSymbolName: Theme.Icon.unknown, accessibilityDescription: nil)
        }
    }
}
