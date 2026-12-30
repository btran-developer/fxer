#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Above and below the narrow list of the focused layout: the names of the lists, a branch in words, and what can be done.
extension SelfTest {
    private static let four: [(BrowserModel.ChangeScope, Int?)] = [(.sinceCommit, 5), (.sinceLooked, 3), (.answers, 2), (.branch, 1234)]

    private static func everything(_ bar: ChangesBar) -> [(String, () -> Void)] {
        func show(_ scope: BrowserModel.ChangeScope, marked: Int = 0, comments: Int = 0, answered: Int = 0, _ branch: BranchLine.Content? = nil) {
            bar.show(scope, of: four, note: "", count: 3, marked: marked, comments: comments, answered: answered, branch: branch, isAway: branch?.fetching != .no && branch != nil)
        }
        let long = String(repeating: "a-very-long-branch-name-", count: 8)
        return [
            ("Not Committed", { show(.sinceCommit) }), ("Not Committed with a comment", { show(.sinceCommit, comments: 1) }), ("Last Day", { show(.lastDay, comments: 2) }),
            ("To Review", { show(.sinceLooked) }), ("To Review with a comment", { show(.sinceLooked, comments: 1) }), ("To Review with all", { show(.sinceLooked, marked: 1234, comments: 12) }), ("Answers", { show(.answers, comments: 1, answered: 2) }),
            ("a branch", { show(.branch, comments: 1, .init(branch: "fix/tide", target: "main", facts: ["3 commits.", "Leaves out the 5 files you haven’t committed."])) }),
            ("a long branch", { show(.branch, .init(branch: long, target: "origin/" + long, facts: ["14 commits by Mara Lind and 2 others."])) }),
            ("an MR", { show(.branch, comments: 1234, .init(branch: "MR 128", target: "origin/main", facts: ["6 commits by Mara Lind.", "Fetched just now."], fetching: .possible)) }),
            ("an MR that comes", { show(.branch, comments: 1, .init(branch: "MR 128", target: "origin/main", facts: ["Fetching… 40%"], fetching: .running)) }),
            ("an MR that didn’t come", { show(.branch, comments: 1, .init(branch: "MR 128", target: "origin/main", facts: ["No MR 128 on origin.", "This is as it was fetched before."], fetching: .possible)) }),
        ]
    }

    /// With everything that can be there, by the frames of its parts: × never moves, and nothing covers another part, is cut or is only a symbol.
    static func reviewBars(_ browser: BrowserWindowController) async {
        guard let window = browser.window, let split = browser.scene.sheet.split.splitView as? GripSplitView else { return }
        let bar = browser.list.changesBar, foot = bar.foot, frame = split.arrangedSubviews[0].frame.width
        for width in [PreviewShare.focusedLists.lowerBound, 210, PreviewShare.usualFocusedList, 340] {
            split.setPosition(width, ofDividerAt: 0)
            var wrong: [String] = [], closes: Set<CGFloat> = []
            for (name, state) in everything(bar) {
                state()
                window.layoutIfNeeded()
                let line = bar.branch, tabs = (bar.tabs.tabs + [bar.tabs.more]).filter { !$0.isHidden }, low = [bar.keep, bar.seen, bar.settle, bar.comments, bar.unsee, bar.remove].filter { !$0.isHidden }, words = line.words
                /// By their words, not by the air around them.
                func place(_ view: NSView, _ into: NSView) -> NSRect { view.convert(view.bounds.insetBy(dx: (view as? BarButton)?.surface == BarButton.Surface.none ? BarButton.air : 0, dy: view === bar.fetch ? 3 : 0), to: into) }
                var high = tabs.map { place($0, bar) } + [bar.done.frame] + (bar.scopes.isHidden ? [] : [bar.scopes.frame])
                if !line.isHidden {
                    high += ([line.branch, line.target, line.into] as [NSView]).map { $0.convert($0.alignmentRect(forFrame: $0.bounds), to: bar) }
                    // Beside the last line of the words, or below all of them.
                    let all = line.convert(words.frame, to: bar), last = ((words.stringValue.components(separatedBy: "\n").last ?? "") as NSString).size(withAttributes: [.font: words.font!])
                    if !bar.fetch.isHidden { high.append(place(bar.fetch, bar)) }
                    if !bar.fetch.isHidden, bar.fetch.frame.minY < all.maxY - 4 { high += [NSRect(x: all.minX, y: all.minY, width: all.width, height: all.height - last.height - 1), NSRect(x: all.minX, y: all.maxY - last.height, width: last.width + 4, height: last.height)] } else { high.append(all) }
                }
                let below = low.map { place($0, foot) } + (foot.count.isHidden || low.isEmpty ? [] : [foot.count.alignmentRect(forFrame: foot.count.frame)])
                closes.insert(bar.done.frame.minY)
                for (what, parts, bounds) in [("above", high, bar.bounds), ("below", below, foot.bounds)] {
                    for part in parts where !bounds.insetBy(dx: 6, dy: 0).contains(part) { wrong.append("\(name): outside, \(what): \(part)") }
                    if parts.indices.contains(where: { one in parts.indices.contains { $0 > one && parts[$0].insetBy(dx: 0.5, dy: 1).intersects(parts[one].insetBy(dx: 0.5, dy: 1)) } }) { wrong.append(name + ": one over another, " + what) }
                }
                if !(low + [bar.fetch, bar.done].filter { !$0.isHidden }).allSatisfy({ $0.frame.width >= $0.intrinsicContentSize.width - 0.5 && $0.accessibilityLabel()?.isEmpty == false && $0.toolTip?.isEmpty == false }) { wrong.append(name + ": cut, or without words") }
                if !(low + [bar.fetch]).filter({ !$0.isHidden }).allSatisfy({ !$0.title.isEmpty && $0.image == nil }) { wrong.append(name + ": a symbol") }
                if !tabs.allSatisfy({ $0.frame.width - ChangesTabs.gap >= $0.full }) { wrong.append(name + ": the name of a list is cut") }
                if bar.done.frame.maxX != bar.bounds.width - ReviewFoot.side { wrong.append(name + ": × isn’t at the right") }
                if !line.isHidden, let cell = words.cell, cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: words.frame.width, height: 1_000)).height > words.frame.height + 1 { wrong.append(name + ": words cut") }
                if (high.map(\.maxY).max() ?? 0) + 20 < bar.bounds.height { wrong.append(name + ": an empty row") }
                if name == "Not Committed", bar.bounds.height != PreviewView.headingHeight + 1 || !foot.isEmpty { wrong.append(name + ": more than the names") }
                // All that can be done is there, the words for it are whole for VoiceOver, and the foot is as high as it needs.
                if !low.isEmpty, foot.frame.height != (below.map(\.maxY).max() ?? 0) + 8 { wrong.append(name + ": the foot is \(foot.frame.height) high") }
                if !bar.comments.isHidden, bar.comments.accessibilityLabel()?.contains("Comment") != true { wrong.append(name + ": VoiceOver has only “\(bar.comments.accessibilityLabel() ?? "")”") }
            }
            await check("focus: around a list \(Int(width)) wide × stays where it is, all is in words, and nothing is cut or covered\(wrong.isEmpty ? "" : ": " + wrong.joined(separator: "; "))") { wrong.isEmpty && closes.count == 1 }
        }
        split.setPosition(PreviewShare.usualFocusedList, ofDividerAt: 0)
        func shown(_ scope: BrowserModel.ChangeScope, _ all: [(BrowserModel.ChangeScope, Int?)]) -> [String] {
            bar.show(scope, of: all, note: "", count: 5, marked: 0, comments: 0)
            window.layoutIfNeeded()
            return (bar.tabs.tabs + [bar.tabs.more]).filter { !$0.isHidden }.map(\.title)
        }
        let three = four.filter { $0.0 != .answers }, usual = three.map { shown($0.0, three) }
        await check("focus: at the usual width three lists have their names, whichever is on show: \(usual)") { usual.allSatisfy { $0 == ["Not Committed", "To Review", "Branch"] } }
        let last = shown(.branch, four)
        await check("focus: with a fourth, the one on show stays, and what has no room is in the menu: \(last)") { last == ["Not Committed", "Branch", "More"] }
        split.setPosition(PreviewShare.focusedLists.lowerBound, ofDividerAt: 0)
        let least = shown(.sinceCommit, four)
        await check("focus: with room for one only, its name opens the menu") { least == ["Not Committed"] && bar.tabs.stop?.hasMenu == true }
        split.setPosition(frame, ofDividerAt: 0)
        bar.show(.sinceLooked, of: [(.sinceCommit, 1234), (.sinceLooked, 1234), (.answers, 12)], note: "", count: 1234, marked: 1234, comments: 12)
    }

    // MARK: In use

    static func tabs(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window, let split = browser.scene.sheet.split.splitView as? GripSplitView else { return }
        let files = FileManager.default, list = browser.list, model = browser.model, bar = list.changesBar, tabs = bar.tabs, present = tabs.present
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        for name in ["package.json"] + (10...69).map({ "file\($0).ts" }) { files.createFile(atPath: base + "/" + name, contents: Data("{}\n".utf8)) }
        model.open(base)
        await check("(tabs: a project)", quiet: true) { model.path == base && model.phase == .ready && model.project != nil }
        model.showChanges(.lastHour)
        await check("(tabs: its files)", quiet: true) { model.items.count == 61 }
        await pick(browser, "file69.ts")
        browser.toggleFocus(nil)
        await check("tabs: in the focused layout the lists are names, and the one on show has the line") {
            window.layoutIfNeeded()
            return browser.sides.isFocused && tabs.tabs.map(\.title) == ["Recent", "To Review"] && tabs.tabs.map(\.isChosen) == [true, false] && tabs.more.isHidden && bar.choice.superview == nil
        }

        // By hand.
        click(tabs.tabs[1])
        await check("tabs: a click on a name shows that list, and the line goes along") { model.changes?.scope == .sinceLooked && tabs.tabs.map(\.isChosen) == [false, true] && browser.sides.isFocused }
        click(tabs.tabs[0])
        await check("tabs: and back, where Last Hour and Last Day are below the names") { model.changes?.scope == .lastHour && !bar.scopes.isHidden && model.items.count == 61 }
        bar.scopes.selectedSegment = 1
        bar.scopes.sendAction(bar.scopes.action, to: bar.scopes.target)
        await check("tabs: Last Day is still the same name") { model.changes?.scope == .lastDay && tabs.stop?.title == "Recent" && model.items.count == 61 }

        // By keys.
        window.makeFirstResponder(tabs.stop)
        await press(right)
        await check("tabs: → goes to the next list, and the keyboard stays on the names") { model.changes?.scope == .sinceLooked && window.firstResponder === tabs.tabs[1] }
        await press(right)
        await check("tabs: → at the last one does nothing", quiet: true) { model.changes?.scope == .sinceLooked && window.firstResponder === tabs.tabs[1] }
        await press(left)
        await check("tabs: ← goes back") { model.changes?.scope == .lastHour && window.firstResponder === tabs.tabs[0] && model.items.count == 61 }
        var loop: [NSView] = [], next: NSView? = window.contentView
        while let view = next, !loop.contains(view) { loop.append(view); next = view.nextKeyView }
        await check("tabs: Tab comes to the names once, to the one on show") { tabs.tabs.filter(\.isStop) == [tabs.tabs[0]] && tabs.tabs.allSatisfy { !$0.acceptsFirstResponder || loop.contains($0) } }

        // A comment, with the list scrolled to its end.
        await pick(browser, "file69.ts")
        let table = list.table, scroll = table.enclosingScrollView!
        scroll.contentView.scroll(to: NSPoint(x: 0, y: table.frame.height - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        window.layoutIfNeeded()
        func rows() -> [CGFloat] { window.layoutIfNeeded(); return [table.numberOfRows - 1, table.numberOfRows - 9].map { table.convert(table.rect(ofRow: $0), to: nil).minY } }
        let before = rows(), root = model.lookedRoot
        await check("tabs: without anything to do, the foot says how many are selected") { bar.foot.isEmpty && list.pathBar.frame.height == 30 && list.pathBar.shownText.hasPrefix("1 of 61 selected") }
        Comments.shared.change(root) { if let new = ReviewComment(path: "file69.ts", text: "Why?") { $0.add(new) } }
        await check("tabs: the first comment brings its button to the foot, and no file moves") { !bar.comments.isHidden && bar.comments.window === window && bar.comments.title == "Copy 1 Comment" && list.pathBar.frame.height == 40 && rows() == before }
        await check("tabs: beside it is how many are selected") { !bar.foot.count.isHidden && bar.foot.count.stringValue == "1 of 61" }
        func button() -> NSRect { window.layoutIfNeeded(); return bar.comments.convert(bar.comments.bounds, to: nil) }
        let place = button()
        list.pathBar.flash("Something was done, and it takes more than one line to say so in here")
        await check("tabs: a message comes above it for a moment, whole, and the button stays") { button() == place && list.pathBar.frame.height > 70 && rows() == before }
        await check("tabs: and goes again") { button() == place && list.pathBar.frame.height == 40 }
        await everyButton("around the narrow list", window, atLeast: 6)
        Comments.shared.change(root) { $0.remove(Set($0.all.map(\.id))) }
        await check("tabs: without the comment the foot is as before") { bar.foot.isEmpty && list.pathBar.frame.height == 30 && list.pathBar.shownText.hasPrefix("1 of 61 selected") }

        await menus(bar, window, split)
        tabs.present = present
        list.updateBars()
        browser.toggleFocus(nil)
        await check("tabs: beside the whole list it is the switch again, with its buttons") { bar.choice.window === window && tabs.superview == nil && bar.comments.isDescendant(of: bar) && bar.keep.superview == nil && bar.foot.isEmpty && list.pathBar.frame.height == 30 }
        model.endChanges()
        await check("(tabs: back in the folder)", quiet: true) { model.changes == nil }
    }

    /// The menu, VoiceOver and how they look, with lists that are made up.
    private static func menus(_ bar: ChangesBar, _ window: NSWindow, _ split: GripSplitView) async {
        let tabs = bar.tabs, pick = tabs.onPick
        var picked: [Int] = [], menu: NSMenu?
        tabs.onPick = { picked.append($0) }
        tabs.present = { made, _ in menu = made }
        defer { tabs.onPick = pick }
        func show(_ scope: BrowserModel.ChangeScope, at width: CGFloat) {
            split.setPosition(width, ofDividerAt: 0)
            bar.show(scope, of: four, note: "", count: 5, marked: 0, comments: 0)
            window.layoutIfNeeded()
        }
        show(.branch, at: PreviewShare.usualFocusedList)
        click(tabs.more)
        let first = menu?.items.map { [$0.name, $0.count ?? "", $0.state == .on ? "on" : ""] }
        await check("tabs: More has the other lists, each with its number: \(first ?? [])") { first == [["To Review", "3", ""], ["Answers", "2", ""]] }
        if let item = menu?.items.last, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        await check("tabs: and goes there") { picked == [2] }
        window.makeFirstResponder(tabs.more)
        menu = nil
        await press(down)
        await check("tabs: ↓ opens it") { menu?.items.count == 2 }
        await press(left)
        await check("tabs: ← goes through all lists, also from there and to those in it") { picked == [2, 2] }
        menu = nil
        _ = tabs.more.accessibilityPerformShowMenu()
        await check("tabs: so does VoiceOver") { menu?.items.count == 2 }
        let shown = tabs.tabs.filter { !$0.isHidden }
        await check("tabs: VoiceOver hears tabs, which one is selected, and a menu") {
            tabs.accessibilityRole() == .tabGroup && tabs.accessibilityLabel() == "Which changes" && shown.map { $0.accessibilityLabel() } == ["Not Committed", "Branch"]
                && shown.allSatisfy { $0.accessibilityRole() == .radioButton && $0.accessibilitySubrole() == .tabButtonSubrole } && shown.map { ($0.accessibilityValue() as? NSNumber)?.boolValue } == [false, true] && shown.map { $0.isAccessibilitySelected() } == [false, true]
                && tabs.more.accessibilityRole() == .popUpButton && tabs.more.accessibilityLabel() == "More"
        }
        await check("tabs: the tooltips have the numbers, and say what each list is") { tabs.tabs[3].toolTip?.hasPrefix("Branch, 1,234 in all. ") == true && tabs.tabs.allSatisfy { ($0.toolTip?.count ?? 0) > 40 } }
        show(.sinceCommit, at: PreviewShare.focusedLists.lowerBound)
        menu = nil
        click(tabs.stop)
        let all = menu?.items.map { [$0.name, $0.count ?? "", $0.state == .on ? "on" : ""] }
        await check("tabs: where one name has room, it opens a menu with all of them: \(all ?? [])") { all == [["Not Committed", "5", "on"], ["To Review", "3", ""], ["Answers", "2", ""], ["Branch", "1,234", ""]] && picked == [2, 2] }
        await check("tabs: for VoiceOver it is a menu then, with the name") { tabs.stop?.accessibilityRole() == .popUpButton && tabs.stop?.accessibilityValue() as? String == "Not Committed" }

        // Names are short today. A longer one would lose its middle and keep its arrow and tooltip.
        let long = ChangesTabs(), name = String(repeating: "A long name ", count: 16)
        long.frame = NSRect(x: 0, y: 0, width: 140, height: 37)
        long.show([.init(name: name, count: 1, help: name), .init(name: "Branch", count: nil, help: "x")], chosen: 0)
        _ = colours(long.tabs[0])
        await check("tabs: a name of \(name.count) letters is shortened in the middle, and stays inside") { long.tabs[0].shownText.contains("…") && long.tabs[0].shownText.count < 30 && long.tabs[0].frame.maxX <= 140 && long.tabs[0].toolTip == name && long.tabs[0].hasMenu }

        // The line, as it is painted.
        let before = (Settings.theme, Settings.macDisplay)
        defer { (Settings.theme, Settings.macDisplay) = before }
        show(.sinceLooked, at: PreviewShare.usualFocusedList)
        for theme in WindowTheme.allCases {
            Settings.theme = theme
            var lines: [Int] = []
            for strong in [false, true] {
                Settings.macDisplay = { MacDisplay(increasesContrast: strong) }
                lines.append(tabs.stop.map(colours) ?? 0)
            }
            let other = tabs.tabs.first { !$0.isHidden && !$0.isChosen }.map(colours)
            await check("tabs: in \(theme) the line below the chosen name has the colour of the theme, and is thicker with Increase Contrast: \(lines)") { lines == [2, 3] && other == 0 }
        }
    }

    /// How many points at the lower end of a name are painted in the accent of the theme.
    private static func colours(_ tab: TabButton) -> Int {
        guard let picture = tab.bitmapImageRepForCachingDisplay(in: tab.bounds) else { return -1 }
        tab.cacheDisplay(in: tab.bounds, to: picture)
        // A picture has the numbers of the display's colours, so the one to compare with is painted into another like it.
        guard let other = tab.bitmapImageRepForCachingDisplay(in: tab.bounds), let context = NSGraphicsContext(bitmapImageRep: other) else { return -1 }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        tab.effectiveAppearance.performAsCurrentDrawingAppearance { Theme.accentLine.setFill(); tab.bounds.fill() }
        NSGraphicsContext.restoreGraphicsState()
        guard let wanted = other.colorAt(x: 5, y: 5) else { return -1 }
        let scale = CGFloat(picture.pixelsHigh) / tab.bounds.height
        return (1...6).count { row in
            guard let dot = picture.colorAt(x: picture.pixelsWide / 2, y: picture.pixelsHigh - Int((CGFloat(row) - 0.5) * scale) - 1) else { return false }
            return dot.alphaComponent > 0.9 && abs(dot.redComponent - wanted.redComponent) + abs(dot.greenComponent - wanted.greenComponent) + abs(dot.blueComponent - wanted.blueComponent) < 0.12
        }
    }
}
#endif
