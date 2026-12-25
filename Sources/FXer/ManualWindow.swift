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
final class ManualWindowController: NSWindowController, NSWindowDelegate, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate, NSTextViewDelegate, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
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
    private let pageScroll = QuietScrollView()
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
        let window = ResizingWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 660), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
        super.init(window: window)
        window.title = "FXer Manual"
        window.contentMinSize = NSSize(width: 620, height: 380)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.backgroundColor = Theme.page
        // The bar has the page's colour, and the text ends below it.
        window.titlebarAppearsTransparent = true
        window.delegate = self

        let split = GripSplitViewController()
        let side = NSSplitViewItem(sidebarWithViewController: sidebar())
        side.minimumThickness = 236
        side.maximumThickness = 320
        side.canCollapse = false
        split.addSplitViewItem(side)
        let reading = NSSplitViewItem(viewController: reader())
        reading.minimumThickness = 380
        split.addSplitViewItem(reading)
        window.contentViewController = split
        window.edges.takesEdges = false
        window.edges.attach()
        let toolbar = NSToolbar(identifier: "manual")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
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
        let scroll = QuietScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.fadesByMask = true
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
        let layout = ManualLayout()
        layout.fill = Theme.wash
        layout.corner = Theme.pillCorner
        page.textContainer?.replaceLayoutManager(layout)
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
        pageScroll.drawsBackground = true
        pageScroll.backgroundColor = Theme.page
        pageScroll.automaticallyAdjustsContentInsets = false
        let view = NSView()
        pageScroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pageScroll)
        NSLayoutConstraint.activate([
            pageScroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), pageScroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            pageScroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), pageScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        let controller = NSViewController()
        controller.view = view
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

    /// What is on the page: the chapter, and the topic it was opened at.
    var here: [String] { [manual.chapters[place.chapter].title] + (place.topic.map { [$0.title] } ?? []) }

    /// The rows at the side.
    var listed: [String] {
        rows.map { row in
            switch row {
            case .chapter(let number): manual.chapters[number].title
            case .topic(let topic): topic.title
            }
        }
    }

    #if DEBUG || FXER_TOOLS
    /// Without showing it.
    static func prepareForCheck(_ manual: Manual) { shared = shared ?? ManualWindowController(manual) }

    /// For pictures: the chosen row as it looks with the keyboard, without taking it from anybody.
    func showAsFocused() {
        if table.selectedRow < 0 { step(1) }
        for row in 0..<table.numberOfRows { (table.rowView(atRow: row, makeIfNecessary: true) as? SelectedRowView)?.isAlwaysEmphasized = true }
        table.enumerateAvailableRowViews { row, _ in row.needsDisplay = true }
        table.selectedRowIndexes.forEach { table.rowView(atRow: $0, makeIfNecessary: false)?.isSelected = false; table.rowView(atRow: $0, makeIfNecessary: false)?.isSelected = true }
    }
    #endif

    func open(chapter: Int) { go(to: Place(chapter: chapter)) }

    private func display() {
        guard manual.chapters.indices.contains(place.chapter) else { return }
        if shownChapter != place.chapter {
            shownChapter = place.chapter
            let chapter = manual.chapters[place.chapter]
            page.textStorage?.setAttributedString(render(chapter))
        }
        scroll()
        window?.toolbar?.validateVisibleItems()
    }

    func scroll() {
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
            let last = result.length > 0 ? result.attribute(.paragraphStyle, at: result.length - 1, effectiveRange: nil) as? NSParagraphStyle : nil
            if result.length > 0 { result.append(NSAttributedString(string: "\n")) }
            let start = result.length
            result.append(Markdown.render(parsed, look: .manual) { [manual, place] link in
                ["http", "https"].contains(link.scheme?.lowercased()) || manual.target(of: link.relativeString, in: place.chapter) != nil
            })
            // Tables and lists end with less room than a paragraph.
            if let last, last.paragraphSpacing < 10, start < result.length {
                let first = (result.string as NSString).paragraphRange(for: NSRange(location: start, length: 0))
                if let style = (result.attribute(.paragraphStyle, at: start, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
                    style.paragraphSpacingBefore += 10 - last.paragraphSpacing + (last.textBlocks.isEmpty ? 0 : 6)
                    result.addAttribute(.paragraphStyle, value: style, range: first)
                }
            }
        }
        add("# " + chapter.title + "\n\n" + chapter.introduction)
        for topic in chapter.topics {
            let start = result.length + 1
            add("## " + topic.title + "\n\n" + topic.text)
            let length = (result.string as NSString).range(of: "\n", range: NSRange(location: start, length: result.length - start)).location
            titles[topic.anchor] = NSRange(location: start, length: (length == NSNotFound ? result.length : length) - start)
        }
        // For those who read on.
        if manual.chapters.indices.contains(place.chapter + 1) {
            let next = manual.chapters[place.chapter + 1]
            add("---\n\nNext: [\(next.title)](\(next.file))")
        }
        markKeys(in: result)
        return result
    }

    /// Shortcuts look like keys, and what is typed gets the same box.
    private func markKeys(in result: NSMutableAttributedString) {
        let text = result.string, whole = NSRange(location: 0, length: result.length)
        var boxes: [NSRange] = []
        result.enumerateAttribute(.backgroundColor, in: whole) { colour, range, _ in if colour != nil { boxes.append(range) } }
        result.removeAttribute(.backgroundColor, range: whole)
        for match in text.matches(of: Manual.shortcut) {
            boxes.append(NSRange(match.range, in: text))
            result.addAttribute(.toolTip, value: KeySigns.words(String(match.output)), range: NSRange(match.range, in: text))
        }
        for key in Manual.namedKeys(in: text) {
            let range = NSRange(key, in: text)
            // Headings stay plain.
            if let font = result.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont, font.pointSize < 15 { boxes.append(range) }
        }
        for range in boxes {
            result.addAttribute(.manualBox, value: true, range: range)
            // Room for the edges of the box.
            result.addAttribute(.kern, value: 3, range: NSRange(location: NSMaxRange(range) - 1, length: 1))
            if range.location > 0, (text as NSString).substring(with: NSRange(location: range.location - 1, length: 1)) != "\n" {
                result.addAttribute(.kern, value: 3, range: NSRange(location: range.location - 1, length: 1))
            }
        }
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

    // MARK: Toolbar

    private static let back = NSToolbarItem.Identifier("back"), forward = NSToolbarItem.Identifier("forward")

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.sidebarTrackingSeparator, Self.back, Self.forward] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        guard id == Self.back || id == Self.forward else { return nil }
        let isBack = id == Self.back, item = NSToolbarItem(itemIdentifier: id)
        item.label = isBack ? "Back" : "Forward"
        item.toolTip = isBack ? "Back (⌘[)" : "Forward (⌘])"
        item.image = NSImage(systemSymbolName: isBack ? Theme.Icon.back : Theme.Icon.forward, accessibilityDescription: item.label)
        item.isBordered = true
        item.isNavigational = true
        item.target = self
        item.action = isBack ? #selector(goBack) : #selector(goForward)
        return item
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { item.action == #selector(goBack) ? !earlier.isEmpty : !later.isEmpty }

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
        // New results begin at the best one, also when the page on show is further down among them.
        if !text.isEmpty { table.deselectAll(nil) }
        isFilling = false
        if text.isEmpty { markRow() }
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

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        if let known = tableView.makeView(withIdentifier: SelectedRowView.id, owner: nil) as? SelectedRowView { return known }
        let made = SelectedRowView()
        made.identifier = SelectedRowView.id
        return made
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

nonisolated private extension NSAttributedString.Key {
    /// A key, or something to type.
    static let manualBox = NSAttributedString.Key("dev.btran.fxer.manualBox")
}

/// Draws small round boxes behind keys. A plain background would be as high as the line, with sharp corners.
nonisolated private final class ManualLayout: NSLayoutManager {
    var fill = NSColor.clear, corner: CGFloat = 0

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        if let storage = textStorage, let container = textContainers.first {
            storage.enumerateAttribute(.manualBox, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)) { value, range, _ in
                guard value != nil, let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return }
                // All of it, also when only a part is drawn anew.
                var whole = NSRange()
                _ = storage.attribute(.manualBox, at: range.location, longestEffectiveRange: &whole, in: NSRange(location: 0, length: storage.length))
                let glyphs = glyphRange(forCharacterRange: whole, actualCharacterRange: nil)
                enumerateEnclosingRects(forGlyphRange: glyphs, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0), in: container) { rect, _ in
                    let first = self.glyphIndex(for: NSPoint(x: rect.minX + 1, y: rect.midY), in: container)
                    let baseline = self.lineFragmentRect(forGlyphAt: first, effectiveRange: nil).minY + self.location(forGlyphAt: first).y
                    let box = NSRect(x: rect.minX - 3, y: baseline - font.capHeight - 4.5, width: rect.width + 3, height: font.capHeight + 9)
                    self.fill.setFill()
                    NSBezierPath(roundedRect: box.offsetBy(dx: origin.x, dy: origin.y), xRadius: self.corner, yRadius: self.corner).fill()
                }
            }
        }
        super.drawBackground(forGlyphRange: glyphs, at: origin)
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
        showColours()
    }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { showColours() } }

    private func showColours() {
        let isChosen = backgroundStyle == .emphasized
        title.textColor = isChosen ? Theme.onAccent : Theme.text
        detail.textColor = isChosen ? Theme.onAccentSecondary : Theme.secondary
    }
}
