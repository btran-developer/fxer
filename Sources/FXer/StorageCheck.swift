#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The storage view by itself: pictures of every state, and checks that need no screen.
///
///     FXer --storage out.png --state folder [--dark] [--theme dusk | door] [--width 780] [--height 520] [--row 0]
///         states: see `State`. The count is made up, and nothing on the disk is looked at
enum StorageCheck {
    enum State: String, CaseIterable { case disk, asks, tools, counting, folder, empty, guarded, missing, single, unseen, trashed, long, longTools = "long-tools" }

    /// Says that it is the one in front, so that chosen rows look as they do then.
    final class InUse: NSWindow {
        override var isKeyWindow: Bool { true }
        override var canBecomeKey: Bool { true }
    }

    /// In a window that is never ordered in, with the bar at the bottom as in the real one.
    final class Page {
        let view = StorageView(home: "/Users/me"), path = PathBar()
        let window = InUse(contentRect: NSRect(x: 0, y: 0, width: 780, height: 520), styleMask: [.titled, .resizable], backing: .buffered, defer: true)

        init(_ state: State, width: CGFloat = 780, height: CGFloat = 520) {
            window.isReleasedWhenClosed = false
            StorageCell.picture = { item, _ in item.isFolder ? Pictures.folder : IconProvider.shared.icon(named: item.name) }
            let whole = NSView()
            for part in [view, path] as [NSView] {
                part.translatesAutoresizingMaskIntoConstraints = false
                whole.addSubview(part)
            }
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: whole.topAnchor), view.leadingAnchor.constraint(equalTo: whole.leadingAnchor), view.trailingAnchor.constraint(equalTo: whole.trailingAnchor),
                view.bottomAnchor.constraint(equalTo: path.topAnchor), path.leadingAnchor.constraint(equalTo: whole.leadingAnchor), path.trailingAnchor.constraint(equalTo: whole.trailingAnchor),
                path.bottomAnchor.constraint(equalTo: whole.bottomAnchor),
            ])
            window.contentView = whole
            window.backgroundColor = Theme.page
            view.onFooter = { [weak self] in self?.path.show(counts: $0) }
            view.onSelect = { [weak self] in self?.showPath() }
            show(state)
            resize(width, height)
        }

        func resize(_ width: CGFloat, _ height: CGFloat) {
            window.setContentSize(NSSize(width: width, height: height))
            window.contentView?.layoutSubtreeIfNeeded()
        }

        private func showPath() { path.show(path: view.selectedPaths.count == 1 ? view.selectedPaths[0] : view.count?.root ?? "/") }

        func show(_ state: State) {
            switch state {
            case .disk: view.show(.sample(.disk))
            case .tools:
                view.show(.sample(.disk))
                view.choose(.madeByTools)
                view.select(["/Users/me/dev/tidewatch/target"])
                window.makeFirstResponder(view.kinds)
            case .asks: view.show(.sample(.asks))
            case .counting: view.show(.sample(.counting))
            case .folder: view.show(.sample(.folder))
            case .empty: view.show(.sample(.empty))
            case .guarded: view.show(StorageCheck.guarded, at: "/Users/me/Library/Containers")
            case .missing: view.show(.failed(.notFound), at: "/Users/me/dev/gone")
            case .single: view.show(.sample(.single))
            case .unseen:
                view.show(.sample(.disk))
                view.choose(.notLookedInto)
            case .trashed:
                var count = StorageCount.sample(.disk)
                view.show(count)
                view.choose(.madeByTools)
                count.moveToTrash("/Users/me/dev/tidewatch/target")
                view.show(count)
            case .long: view.show(.sample(.long))
            case .longTools:
                view.show(.sample(.long))
                view.choose(.madeByTools)
            }
            showPath()
            window.contentView?.layoutSubtreeIfNeeded()
        }
    }

    static let guarded = FolderState.notCounted("“Containers” holds other apps’ private data, and macOS would ask you about it again and again.")

    static func picture(_ state: State, width: CGFloat, height: CGFloat, choosing row: Int?) async -> NSView? {
        let page = Page(state, width: width, height: height)
        kept = page
        // Only AppKit's own idea of the window in front makes a chosen row blue.
        if let row { page.view.places.selectRowIndexes([row], byExtendingSelection: false) }
        (page.window.firstResponder as? NSTableView)?.enumerateAvailableRowViews { row, _ in
            guard row.isSelected else { return }
            (row as? SelectedRowView)?.isAlwaysEmphasized = true
            (row.view(atColumn: 0) as? StorageCell)?.backgroundStyle = .emphasized
        }
        try? await Task.sleep(for: .milliseconds(400))
        page.window.contentView?.layoutSubtreeIfNeeded()
        return page.window.contentView
    }

    private static var kept: Page?
}

// MARK: Checks

extension SelfTest {
    static func storageView() async {
        await storageLooks()
        await storageHands()
        await storageCounts()
        StorageCell.picture = { IconProvider.shared.icon(for: $0, whenReady: $1) }
    }

    private static func key(_ text: String, _ page: StorageCheck.Page) {
        let codes: [String: UInt16] = ["\r": 36, "\u{1b}": 53, "\t": 48, down: 125, up: 126]
        guard let code = codes[text], let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true), let event = NSEvent(cgEvent: made) else { return }
        page.window.sendEvent(event)
    }

    private static func cells(_ table: NSTableView) -> [StorageCell] { (0..<table.numberOfRows).compactMap { table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? StorageCell } }

    /// Where the capital letters of a line have their middle, in `view`.
    private static func middle(_ label: NSTextField, in view: NSView) -> CGFloat {
        let box = label.convert(label.alignmentRect(forFrame: label.frame).offsetBy(dx: -label.frame.minX, dy: -label.frame.minY), to: view)
        return box.minY + label.firstBaselineOffsetFromTop - (label.font?.capHeight ?? 0) / 2
    }

    private static func storageLooks() async {
        var over: [String] = [], numberless: [String] = [], alike: [String] = [], crooked: [String] = [], outside: [String] = [], rows = 0
        for state in StorageCheck.State.allCases {
            let page = StorageCheck.Page(state), view = page.view
            for (width, height) in [(1200, 700), (780, 520), (660, 520), (600, 420), (500, 420), (440, 560), (380, 480), (380, 260), (380, 190)] as [(CGFloat, CGFloat)] {
                page.resize(width, height)
                let place = "\(state) at \(Int(width)) x \(Int(height))"
                if page.window.contentView?.frame.width != width { outside.append("\(place): the window is \(page.window.contentView?.frame.width ?? 0) wide") }
                guard view.problem == nil else { continue }
                // What is beside or below each other, and never over it.
                let parts: [(String, NSView)] = [("number", view.number), ("detail", view.detail), ("bar", view.bar), ("the row about left out folders", view.notice), ("Kinds", view.kindsTitle), ("the kinds", view.kindsScroll), ("the heading", view.placesTitle),
                                                 ("the sentence", view.sentence), ("the button", view.trash), ("the places", view.placesScroll)].filter { !$0.1.isHidden && $0.1.frame.width > 0 && $0.1.frame.height > 0 }
                for (index, one) in parts.enumerated() {
                    let area = one.1.alignmentRect(forFrame: one.1.frame)
                    if !view.bounds.insetBy(dx: -0.5, dy: -0.5).contains(area) { outside.append("\(place): \(one.0)") }
                    for other in parts.dropFirst(index + 1) where area.insetBy(dx: 0.5, dy: 2).intersects(other.1.alignmentRect(forFrame: other.1.frame).insetBy(dx: 0.5, dy: 2)) { over.append("\(place): \(one.0) and \(other.0)") }
                }
                if !view.arrangement.isStacked, abs(middle(view.kindsTitle, in: view) - middle(view.placesTitle, in: view)) > 0.6 { crooked.append("\(place): the headings") }
                if !view.trash.isHidden, abs(middle(view.placesTitle, in: view) - view.trash.frame.midY) > 1 { crooked.append("\(place): the button") }
                for table in [view.kinds, view.places] {
                    for cell in cells(table) {
                        cell.layoutSubtreeIfNeeded()
                        rows += 1
                        if cell.size.isHidden || cell.size.frame.minX < 0 || cell.size.wantedWidth > cell.size.alignmentRect(forFrame: cell.size.frame).width + 0.5 { numberless.append("\(place), “\(cell.name.stringValue.prefix(12))”") }
                        if !cell.bar.isHidden, cell.detail.isHidden, !cell.detail.stringValue.isEmpty, cell.name.wantedWidth < 180 { alike.append("\(place), “\(cell.name.stringValue.prefix(12))”") }
                        let row = "\(place), “\(cell.name.stringValue.prefix(12))”"
                        let line = ([cell.swatch, cell.icon, cell.name, cell.detail, cell.bar, cell.size] as [NSView]).filter { !$0.isHidden }.map { $0.alignmentRect(forFrame: $0.frame) }
                        for (left, right) in zip(line, line.dropFirst()) where left.maxX > right.minX + 0.5 { over.append(row) }
                        if line.contains(where: { $0.minX < 0 || $0.maxX > cell.bounds.width }) { outside.append(row) }
                        let middles = [middle(cell.name, in: cell)] + ([cell.swatch, cell.icon, cell.bar] as [NSView]).filter { !$0.isHidden }.map(\.frame.midY)
                        let bases = [cell.name, cell.detail, cell.size].filter { !$0.isHidden }.map { middle($0, in: cell) + ($0.font?.capHeight ?? 0) / 2 }
                        if (middles.max()! - middles.min()!) > 0.6 || (bases.max()! - bases.min()!) > 0.01 { crooked.append(row) }
                        // Shortened, or all of it: a name never just ends at the number.
                        if cell.name.wantedWidth > cell.name.alignmentRect(forFrame: cell.name.frame).width + 0.5, cell.name.lineBreakMode != .byTruncatingMiddle || cell.toolTip?.isEmpty != false { outside.append(row + ": cut") }
                    }
                }
            }
        }
        if !over.isEmpty { print("      " + over.prefix(12).joined(separator: "\n      ")) }
        await check("storage: nothing is over anything else, in \(rows) rows and every size and state") { rows > 500 && over.isEmpty }
        if !crooked.isEmpty { print("      " + crooked.prefix(12).joined(separator: "\n      ")) }
        await check("storage: names, numbers, colours, icons and bars are on one line, and both headings, too") { crooked.isEmpty }
        if !outside.isEmpty { print("      " + outside.prefix(12).joined(separator: "\n      ")) }
        await check("storage: nothing sticks out or holds the window wide, with names of 200 letters") { outside.isEmpty }

        if !numberless.isEmpty { print("      " + numberless.prefix(12).joined(separator: "\n      ")) }
        await check("storage: every row has its size, whole, however small the window is") { numberless.isEmpty }
        if !alike.isEmpty { print("      " + alike.prefix(12).joined(separator: "\n      ")) }
        await check("storage: a bar goes before the folder that a row is in") { alike.isEmpty }

        let page = StorageCheck.Page(.long), view = page.view
        await check("storage: a long name is all in the tooltip") { cells(view.places).first?.toolTip?.contains("a name that goes on and on and on") == true && cells(view.places).first?.toolTip?.contains("to its end") == true }
        page.show(.disk)
        await check("storage: VoiceOver has a name for every part of the bar, the free one, too") {
            view.bar.elements.map { $0.accessibilityLabel() ?? "" }.map { $0.split(separator: ",").first.map(String.init) ?? "" } == view.kindRows.map(\.kind.title) + ["Free"]
                && view.bar.elements.allSatisfy { $0.isAccessibilityElement() && $0.frame.width > 3 && $0.frame.height > 10 }
        }
        await check("storage: and for every row") { cells(view.places).first?.name.accessibilityLabel() == "Pictures, in Home, 71.2 GB, Photos and videos 71.2 GB" && cells(view.kinds).last?.name.accessibilityLabel() == "Not looked into, 16.2 GB" }
    }

    private static func storageHands() async {
        let page = StorageCheck.Page(.disk), view = page.view, tidewatch = "/Users/me/dev/tidewatch/target"
        var opened: [String] = [], trashed: [[String]] = [], footers: [String] = []
        view.onOpen = { opened += view.selectedPaths }
        view.onTrash = { trashed.append($0) }
        view.onFooter = { footers.append($0) }
        func part(_ kind: StorageKind) -> NSPoint {
            let part = view.bar.parts.first { $0.kind == kind }!
            return view.bar.convert(NSPoint(x: part.x + part.width / 2, y: 8), to: nil)
        }
        func spot(_ table: NSTableView, _ row: Int) -> NSPoint { let area = table.rect(ofRow: row); return table.convert(NSPoint(x: area.minX + 60, y: area.midY), to: nil) }
        func settle() { page.window.contentView?.layoutSubtreeIfNeeded() }

        let inUse = NSApp.keyWindow
        asOnScreen { click(at: part(.madeByTools), in: page.window) }
        await check("storage: and leaves the keyboard with the window that had it") { NSApp.keyWindow === inUse }
        await check("storage: a click reaches this window while others are on the screen") { view.kind == .madeByTools }
        view.choose(nil); settle()
        click(at: part(.madeByTools), in: page.window); settle()
        await check("storage: a click on the bar chooses the kind") { view.kind == .madeByTools && view.kinds.selectedRow == 1 && view.rows.first?.path == tidewatch && !view.sentence.isHidden && view.placesTitle.stringValue == "Made by tools, largest first" }
        await check("storage: with nothing chosen, Move to Trash is grey and says why") { !view.trash.isHidden && !view.trash.isEnabled && view.trash.toolTip == "Choose in the list what should go" }
        click(view.trash)
        await check("storage: and does nothing") { trashed.isEmpty }
        click(at: part(.madeByTools), in: page.window); settle()
        await check("storage: a second click lets go of it") { view.kind == nil && view.kinds.selectedRow == -1 && view.rows.first?.name == "Pictures" && view.sentence.isHidden && view.trash.isHidden }
        click(at: spot(view.kinds, 1), in: page.window); settle()
        await check("storage: so does a click on the kind") { view.kind == .madeByTools }
        click(at: spot(view.kinds, 1), in: page.window); settle()
        await check("storage: and a second one there") { view.kind == nil }

        page.window.makeFirstResponder(view.kinds)
        key(down, page); key(down, page); settle()
        await check("storage: arrows go through the kinds") { view.kind == .madeByTools && view.hasKeyboard }
        page.window.recalculateKeyViewLoop()
        key("\t", page)
        await check("storage: Tab goes to the places") { page.window.firstResponder === view.places && view.hasKeyboard }
        key(down, page); key(down, page)
        await check("storage: arrows go through them, and it gives full paths") { view.selectedPaths == ["/Users/me/Library/Caches"] && view.selectedItems.map(\.path) == view.selectedPaths && view.trash.isEnabled }
        await check("storage: the footer says what is chosen") { footers.last == "1 selected, 18.6 GB" }
        key("\r", page)
        await check("storage: Return opens it") { opened == ["/Users/me/Library/Caches"] }
        view.select([tidewatch, "/Users/me/dev/harbor/.build"]); settle()
        click(view.trash)
        await check("storage: the button gives exactly the chosen rows") { trashed == [[tidewatch, "/Users/me/dev/harbor/.build"]] }
        for _ in 0..<20 { key(down, page) }
        await check("storage: the row for the smaller ones can’t be chosen") { view.places.selectedRow == view.rows.count - 1 && view.places.numberOfRows == view.rows.count + 1 }
        key("\u{1b}", page)
        await check("storage: Escape lets go of the kind first") { view.kind == nil && view.rows.first?.name == "Pictures" && view.selectedPaths.isEmpty }
        view.select(["/Applications"])
        key("\u{1b}", page)
        await check("storage: then of the rows") { view.selectedPaths.isEmpty && !view.letGo() }
        click(at: spot(view.places, 1), in: page.window)
        click(at: spot(view.places, 1), in: page.window, count: 2)
        await check("storage: a double click opens, too") { opened.last == "/Users/me/dev" }
        page.window.makeFirstResponder(nil)
        await check("storage: without the keyboard, it says so") { !view.hasKeyboard }
    }

    private static func storageCounts() async {
        let page = StorageCheck.Page(.counting), view = page.view
        await check("storage: while it counts, the footer says so, how far it is, and there is no Not looked into") { view.footer == "Counting… 184.1 GB of 371.2 GB so far" && !view.kindRows.contains { $0.kind == .notLookedInto } }
        view.select(["/Applications"])
        let before = view.rows.map(\.path)
        view.show(.sample(.disk))
        await check("storage: rows on show keep their places while it counts") { Array(view.rows.map(\.path).prefix(4)) == before && view.rows.count == 9 }
        await check("storage: what is chosen stays chosen") { view.selectedPaths == ["/Applications"] }
        view.places.deselectAll(nil)
        await check("storage: then the footer says that it is done") { view.footer == "Counted just now" }
        page.show(.trashed)
        await check("storage: after Move to Trash the row is gone, and the footer says what emptying frees") {
            !view.rows.contains { $0.name == "target" } && view.footer == "In the Trash. Empty it to free up to 21.4 GB." && view.kind == .madeByTools && view.kindRows.last?.size == 37_600_000_000
        }
        page.show(.asks)
        var asked = 0
        view.onCountAsked = { asked += 1 }
        await check("storage: one row says what macOS asks about, and how often") {
            !view.notice.isHidden && view.notice.label.stringValue == "macOS asks before FXer may count 7 folders, such as Desktop and Pictures. It asks once for each and remembers the answer."
        }
        click(view.notice.button)
        await check("storage: its button asks for them") { asked == 1 && view.notice.button.title == "Count Them Too" }
        await check("storage: with one or two folders it names them") {
            StorageNotice.words(["/Users/me/Library/Mobile Documents"], isShort: false).first == "macOS asks before FXer may count iCloud Drive." && StorageNotice.words(["/a/Music", "/a/Desktop"], isShort: false).first == "macOS asks before FXer may count Desktop and Music."
        }
        page.show(.unseen)
        await check("storage: without such folders the row is gone") { view.notice.isHidden && view.arrangement.notice == 0 }
        await check("storage: Not looked into has a sentence and no rows") { view.places.numberOfRows == 0 && view.sentence.stringValue.hasPrefix("Folders that macOS asks about") && !view.sentence.isHidden }
        // With a kind chosen that both have.
        page.show(.tools)
        page.show(.folder)
        await check("storage: another place begins without a kind, and says what is missing") { view.kind == nil && view.detail.stringValue == "in this folder, without 2 folders that weren’t opened" && view.number.stringValue == "63.4 GB" }
        page.show(.empty)
        await check("storage: an empty folder says so") { view.problem == .noStorage && view.kindsScroll.isHidden && view.footer.isEmpty }
        // Straight from rows that were chosen, which nobody sees any more.
        page.show(.tools)
        page.show(.guarded)
        await check("storage: so does one that FXer never opens") { view.problem == StorageCheck.guarded && view.selectedPaths.isEmpty && view.places.numberOfRows == 0 && view.kinds.numberOfRows == 0 }
        page.show(.disk)
        await check("storage: and it comes back from that") { view.problem == nil && !view.kindsScroll.isHidden && view.rows.count == 9 }
    }
}
#endif
