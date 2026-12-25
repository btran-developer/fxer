import AppKit
import FXCore

/// The manual that came with the app. Read once, in the background.
enum ManualLibrary {
    /// Nil for the first moments after the start.
    private(set) static var manual: Manual?
    static let loading = Task.detached(priority: .utility) { Manual.load(from: Bundle.main.bundlePath + "/Contents/Resources/Manual") }

    static func load() { Task { manual = await loading.value } }
}

/// The manual in a window: chapters at the side, a search over all of them, and one chapter to read.
final class ManualWindowController: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate, NSMenuItemValidation {
    private(set) static var shared: ManualWindowController?

    /// - Parameter topic: where to open it. Without one it is where you left it.
    static func show(_ topic: Manual.Topic? = nil) {
        Task {
            let manual = await ManualLibrary.loading.value
            let controller = shared ?? ManualWindowController(manual)
            shared = controller
            if let topic {
                controller.field.stringValue = ""
                controller.search()
                controller.go(to: Place(chapter: topic.chapter, topic: topic))
            }
            controller.showWindow(nil)
            controller.window?.makeKeyAndOrderFront(nil)
            // Once there is something to point at.
            if topic != nil { controller.point() }
        }
    }

    private struct Place: Equatable {
        var chapter: Int
        var topic: Manual.Topic?
    }

    private enum Row {
        case chapter(Int)
        case topic(Manual.Topic)
    }

    private let manual: Manual
    let field = NSSearchField()
    let table = NSTableView()
    let page = ManualTextView(usingTextLayoutManager: false)
    private let pageScroll = NSScrollView()
    private let nothing = NSTextField(wrappingLabelWithString: "")
    private var rows: [Row] = []
    private var place = Place(chapter: 0)
    private var shownChapter: Int?
    /// Where each topic's title is in the page.
    private var titles: [String: NSRange] = [:]
    private var earlier: [Place] = [], later: [Place] = []
    /// While the rows change by themselves, their selection means nothing.
    private var isFilling = false

    private init(_ manual: Manual) {
        self.manual = manual
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "FXer Manual"
        window.contentMinSize = NSSize(width: 620, height: 380)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.titlebarSeparatorStyle = .none
        window.delegate = self

        let split = NSSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebar())
        side.minimumThickness = 210
        side.maximumThickness = 320
        side.canCollapse = false
        split.addSplitViewItem(side)
        let reading = NSSplitViewItem(viewController: reader())
        reading.minimumThickness = 380
        split.addSplitViewItem(reading)
        window.contentViewController = split
        window.setContentSize(NSSize(width: 900, height: 660))
        window.center()
        window.initialFirstResponder = field

        search()
        display()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Parts

    private func sidebar() -> NSViewController {
        field.placeholderString = "Search the manual"
        field.setAccessibilityLabel("Search the manual")
        field.delegate = self
        field.sendsSearchStringImmediately = true
        table.headerView = nil
        table.style = .sourceList
        table.backgroundColor = .clear
        table.addTableColumn(NSTableColumn(identifier: .init("page")))
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Chapters")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        nothing.font = Theme.font(12)
        nothing.textColor = Theme.secondary
        nothing.alignment = .center
        nothing.isHidden = true

        let view = NSView()
        for part in [field, scroll, nothing] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            field.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            field.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            nothing.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 28),
            nothing.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            nothing.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
        ])
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    private func reader() -> NSViewController {
        page.isEditable = false
        page.isSelectable = true
        page.backgroundColor = Theme.page
        page.autoresizingMask = [.width]
        page.isVerticallyResizable = true
        page.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        page.linkTextAttributes = [.foregroundColor: Theme.blue, .underlineStyle: NSUnderlineStyle.single.rawValue, .cursor: NSCursor.pointingHand]
        page.delegate = self
        page.setAccessibilityLabel("Manual")
        pageScroll.documentView = page
        pageScroll.hasVerticalScroller = true
        pageScroll.autohidesScrollers = true
        pageScroll.drawsBackground = true
        pageScroll.backgroundColor = Theme.page
        let controller = NSViewController()
        controller.view = pageScroll
        return controller
    }

    // MARK: Going places

    private func go(to new: Place, keepsHistory: Bool = true) {
        guard manual.chapters.indices.contains(new.chapter) else { return }
        if keepsHistory, new != place {
            earlier.append(place)
            later = []
        }
        place = new
        display()
        markRow()
    }

    private func display() {
        guard manual.chapters.indices.contains(place.chapter) else { return }
        if shownChapter != place.chapter {
            shownChapter = place.chapter
            let chapter = manual.chapters[place.chapter]
            page.textStorage?.setAttributedString(render(chapter))
            window?.subtitle = chapter.title
        }
        scroll()
    }

    private func scroll() {
        guard let layout = page.layoutManager, let container = page.textContainer else { return }
        window?.layoutIfNeeded()
        layout.ensureLayout(for: container)
        page.sizeToFit()
        var top = -pageScroll.contentInsets.top
        if let topic = place.topic, let range = titles[topic.anchor] {
            let line = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
            top += max(0, line.minY + page.textContainerOrigin.y - 16)
        }
        let lowest = max(-pageScroll.contentInsets.top, page.frame.height - pageScroll.contentView.bounds.height)
        pageScroll.contentView.scroll(to: NSPoint(x: 0, y: min(top, lowest)))
        pageScroll.reflectScrolledClipView(pageScroll.contentView)
    }

    /// The system's own bounce around found text.
    private func point() {
        if let topic = place.topic, let range = titles[topic.anchor] { page.showFindIndicator(for: range) }
    }

    private func render(_ chapter: Manual.Chapter) -> NSAttributedString {
        let result = NSMutableAttributedString()
        titles = [:]
        func add(_ source: String) {
            guard !source.isEmpty, let parsed = Markdown.parse(source) else { return }
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            result.append(Markdown.render(parsed) { [manual, place] link in
                ["http", "https"].contains(link.scheme?.lowercased()) || manual.target(of: link.relativeString, in: place.chapter) != nil
            })
        }
        add("# " + chapter.title + "\n\n" + chapter.introduction)
        for topic in chapter.topics {
            let start = result.length + 1
            add("## " + topic.title + "\n\n" + topic.text)
            let length = (result.string as NSString).range(of: "\n", range: NSRange(location: start, length: result.length - start)).location
            titles[topic.anchor] = NSRange(location: start, length: (length == NSNotFound ? result.length : length) - start)
        }
        // Shortcuts look like keys.
        let text = result.string
        for match in text.matches(of: Manual.shortcut) {
            result.addAttributes([.backgroundColor: Theme.wash, .kern: 0.5], range: NSRange(match.range, in: text))
        }
        return result
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at index: Int) -> Bool {
        guard let url = link as? URL else { return false }
        guard let target = manual.target(of: url.relativeString, in: place.chapter) else { return false }
        go(to: Place(chapter: target.chapter, topic: target.topic))
        point()
        return true
    }

    // MARK: What the menus ask for. The names are those of the browser window, so the same keys work.

    @objc func goBack(_ sender: Any?) {
        guard let last = earlier.popLast() else { return }
        later.append(place)
        go(to: last, keepsHistory: false)
    }

    @objc func goForward(_ sender: Any?) {
        guard let next = later.popLast() else { return }
        earlier.append(place)
        go(to: next, keepsHistory: false)
    }

    @objc func showFilter(_ sender: Any?) { window?.makeFirstResponder(field) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goBack): !earlier.isEmpty
        case #selector(goForward): !later.isEmpty
        default: true
        }
    }

    override func cancelOperation(_ sender: Any?) { window?.performClose(sender) }

    // MARK: Searching

    func find(_ text: String) {
        field.stringValue = text
        search()
    }

    func controlTextDidChange(_ notification: Notification) { search() }

    private func search() {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        rows = text.isEmpty ? manual.chapters.indices.map(Row.chapter) : manual.search(text, inText: true).map { .topic(manual.topics[$0]) }
        nothing.stringValue = "Nothing about “\(text)”. Try another word, or a shorter one."
        nothing.isHidden = !rows.isEmpty
        isFilling = true
        table.reloadData()
        isFilling = false
        markRow()
        if !rows.isEmpty { table.scrollRowToVisible(max(0, table.selectedRow)) }
    }

    /// Selects the row of what is on the page, if it has one.
    private func markRow() {
        let row = rows.firstIndex { row in
            switch row {
            case .chapter(let number): number == place.chapter
            case .topic(let topic): topic == place.topic
            }
        }
        isFilling = true
        table.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
        isFilling = false
    }

    private func open(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        switch rows[row] {
        case .chapter(let number): go(to: Place(chapter: number))
        case .topic(let topic):
            go(to: Place(chapter: topic.chapter, topic: topic))
            point()
        }
    }

    /// The arrow keys move through the results while the box keeps the keyboard. Escape empties it, and then closes the window.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.moveDown(_:)): step(1)
        case #selector(NSResponder.moveUp(_:)): step(-1)
        case #selector(NSResponder.insertNewline(_:)): open(max(0, table.selectedRow))
        case #selector(NSResponder.cancelOperation(_:)):
            if field.stringValue.isEmpty { window?.performClose(nil) } else { find("") }
        default: return false
        }
        return true
    }

    private func step(_ step: Int) {
        let row = table.selectedRow < 0 ? 0 : table.selectedRow + step
        guard rows.indices.contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if case .topic = rows[row] { 42 } else { 28 }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if !isFilling { open(table.selectedRow) }
    }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let title: String, detail: String
        switch rows[row] {
        case .chapter(let number): (title, detail) = (manual.chapters[number].title, "")
        case .topic(let topic): (title, detail) = (topic.title, manual.chapters[topic.chapter].title)
        }
        let cell = tableView.makeView(withIdentifier: ManualCell.id, owner: nil) as? ManualCell ?? ManualCell()
        cell.show(title, detail)
        return cell
    }
}

/// Keeps its lines at a readable length, in the middle of a wide window.
final class ManualTextView: NSTextView {
    override func setFrameSize(_ size: NSSize) {
        let side = max(28, (size.width - Theme.readingWidth) / 2)
        if textContainerInset.width != side { textContainerInset = NSSize(width: side, height: 20) }
        super.setFrameSize(size)
    }
}

/// A chapter, or a topic with its chapter below it.
private final class ManualCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("manual")
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = Self.id
        textField = title
        title.font = Theme.font(13)
        detail.font = Theme.font(11)
        detail.textColor = Theme.secondary
        for label in [title, detail] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        }
        let stack = NSStackView(views: [title, detail])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ name: String, _ chapter: String) {
        title.stringValue = name
        title.toolTip = name
        detail.stringValue = chapter
        detail.isHidden = chapter.isEmpty
    }
}
