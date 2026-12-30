#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// What a branch would change in its target: the list, the panel with the branches, and what can't be done there.
extension SelfTest {
    static func branches(_ browser: BrowserWindowController, _ work: String) async {
        guard let window = browser.window, let tool = Git.executable else { return }
        let wasVisible = window.isVisible, frame = window.frame, preview = Settings.showsPreview, style = browser.list.style, targets = Settings.branchTargets, first = Settings.reviewsFirst
        let base = work + "/harbor"
        let stage = BranchStage(browser, window, base, tool)
        stage.make()
        browser.list.setStyle(.list)
        window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: 1200, height: 640)), display: true)
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        browser.model.open(work)
        await check("branch: an ordinary folder has no branches, and the command says why") { browser.obstacle(to: #selector(BrowserWindowController.chooseBranch)) != nil }
        browser.model.open(base)
        await check("(branch: a project)", quiet: true) { browser.model.path == base && browser.model.phase == .ready && browser.model.status?.commit != nil }

        await stage.own()
        await stage.notAllowed()
        await stage.panel()
        await stage.other()
        await stage.target()
        await stage.nothing()
        await stage.moves()
        await stage.reads()
        await stage.changesMeanwhile()
        await stage.narrow()
        await fetching(browser, base, work)

        browser.branchList.close()
        browser.model.endChanges()
        (Settings.branchTargets, Settings.reviewsFirst) = (targets, first)
        if Settings.showsPreview != preview { browser.toggleSidePreview(nil) }
        browser.list.setStyle(style)
        window.setFrame(frame, display: true)
        // A panel above a hidden window brings that up, as far as AppKit knows.
        if !wasVisible { window.orderOut(nil) }
        await check("(branch: as before)", quiet: true) { browser.model.changes == nil && window.frame.width == frame.width && window.isVisible == wasVisible }
    }
}

private struct BranchStage {
    let browser: BrowserWindowController, window: NSWindow, base: String, tool: String
    var list: FileListViewController { browser.list }
    var model: BrowserModel { browser.model }
    var bar: ChangesBar { list.changesBar }
    var line: BranchLine { bar.branch }
    var panel: BranchList { browser.branchList }
    var names: [String] { model.items.map(\.name) }

    init(_ browser: BrowserWindowController, _ window: NSWindow, _ base: String, _ tool: String) { (self.browser, self.window, self.base, self.tool) = (browser, window, base, tool) }

    func check(_ what: String, quiet: Bool = false, _ holds: @escaping () -> Bool) async { _ = await SelfTest.check(what, quiet: quiet, holds) }

    @discardableResult func git(_ arguments: String...) -> Bool {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = ["-C", base, "-c", "user.name=Mara Lind", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main", "-c", "core.hooksPath=/dev/null", "-c", "maintenance.auto=false"] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    func write(_ path: String, _ text: String) {
        try? FileManager.default.createDirectory(atPath: PathTools.parent(of: base + "/" + path)!, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: base + "/" + path, contents: Data(text.utf8))
    }

    func commit(_ words: String) { git("add", "-A"); git("commit", "-qm", words) }

    /// `main`, `fix/tide` which is checked out, and `lamp` whose files aren't in the folder or differ there.
    func make() {
        write("src/tide.ts", "let a = 1\nlet b = 2\n")
        write("old.md", "x\n")
        write("a.txt", "a\n")
        git("init", "-q")
        commit("first")
        git("switch", "-qc", "lamp")
        write("src/tide.ts", "let a = 1\nlet b = 3\nlet lamp = true\n")
        write("lamp.ts", "let on = true\n")
        write("lamp.png", "not really a picture")
        commit("a lamp")
        git("switch", "-q", "main")
        git("switch", "-qc", "fix/tide")
        write("src/tide.ts", "let a = 10\nlet b = 2\nlet c = 3\n")
        write("horn.ts", "let horn = 1\n")
        git("rm", "-q", "old.md")
        commit("the tide")
        write("notes.txt", "not committed\n")
        write("a.txt", "not committed either\n")
    }

    func select(_ name: String) { if let item = model.items.first(where: { $0.name == name }) { list.selectForTest(item.key) } }
    func obstacle(_ action: Selector) -> String? { browser.obstacle(to: action) }

    func own() async {
        model.showChanges(.sinceCommit)
        await check("branch: the switch has it last, with its number of files, while another list is on show") {
            let count = bar.choice.segmentCount
            return model.changeScopes.last == .branch && count > 0 && bar.choice.label(forSegment: count - 1)?.hasSuffix("3") == true && bar.branch.isHidden && !bar.note.isHidden
        }
        let first = Settings.reviewsFirst
        model.showChanges(.branch)
        await check("branch: it shows what the branch checked out would change, and nothing that isn't committed") { names == ["horn.ts", "old.md", "tide.ts"] }
        await check("branch: that never becomes what Show Changes begins with") { Settings.reviewsFirst == first }
        await check("branch: two names and how much there is stand where the words of other lists do") {
            line.branch.button.title.hasPrefix("fix/tide") && line.target.button.title.hasPrefix("main") && line.words.stringValue == "1 commit. Leaves out the 2 files you haven’t committed." && !line.isHidden && bar.note.isHidden
        }
        await check("branch: a column has the lines, and those with dates and sizes are away") {
            let shown = list.table.tableColumns.filter { !$0.isHidden }.map(\.identifier.rawValue)
            return shown == ["name", "lines"]
        }
        select("tide.ts")
        await check("branch: the preview shows its lines, and says that they are of the branch") {
            browser.sidePreview.heading.facts == ["Branch", "+2  −1"] && browser.sidePreview.code.text.string.contains("let c = 3")
        }
        // What is in the folder now is another matter.
        write("src/tide.ts", "let a = 99\n")
        try? await Task.sleep(for: .milliseconds(600))
        await check("branch: and stays with the commit when the file in the folder changes") { browser.sidePreview.code.text.string.contains("let c = 3") && !browser.sidePreview.code.text.string.contains("99") }
        git("checkout", "--", "src/tide.ts")
    }

    func notAllowed() async {
        select("tide.ts")
        await check("branch: a file that is there opens as usual") { obstacle(#selector(BrowserWindowController.openSelection)) == nil && obstacle(#selector(BrowserWindowController.copyPath)) == nil }
        await check("branch: but nothing changes one from here") {
            [#selector(BrowserWindowController.trashSelection), #selector(BrowserWindowController.renameSelection), #selector(BrowserWindowController.cut(_:)), #selector(BrowserWindowController.duplicateSelection),
             #selector(BrowserWindowController.putBack), #selector(BrowserWindowController.discardLines), #selector(BrowserWindowController.markSeen)].allSatisfy { obstacle($0) != nil }
        }
        await check("branch: and there are no arrows that discard") { browser.sidePreview.code.arrows.arrows.isEmpty }
    }

    func panel() async {
        await check("branch: a click on the name opens the list of branches") {
            if !panel.isVisible { SelfTest.click(line.branch.button) }
            return panel.isVisible && !panel.isReading
        }
        await check("branch: it says what is here, and begins with another one") {
            guard panel.rows.count == 4, panel.rows[0] == .heading("On This Mac"), case .branch(let chosen) = panel.rows[panel.table.selectedRow] else { return false }
            return chosen.reference != "refs/heads/fix/tide" && panel.status.stringValue.hasPrefix("Only branches of this Mac")
        }
        panel.field.stringValue = "LAMP mara"
        panel.search()
        await check("branch: words find it by name and by who wrote it") { panel.rows.count == 2 && panel.table.selectedRow == 1 }
        panel.field.stringValue = "nothing-like-that"
        panel.search()
        await check("branch: and what isn't there is said to be so") { panel.rows.isEmpty && panel.status.stringValue == "No branch is called that" }
        panel.field.stringValue = "lamp"
        panel.search()
        _ = panel.control(panel.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
    }

    func other() async {
        await check("branch: Return shows that one, though it isn't checked out") { !panel.isVisible && names == ["lamp.png", "lamp.ts", "tide.ts"] && line.branch.button.title.hasPrefix("lamp") && line.words.stringValue == "1 commit." }
        select("tide.ts")
        await check("branch: with its own lines, not those in the folder") { browser.sidePreview.code.text.string.contains("let lamp = true") }
        await check("branch: that file can't be opened from here, and it says why") {
            [#selector(BrowserWindowController.openSelection), #selector(BrowserWindowController.openInEditor), #selector(BrowserWindowController.showInFinder), #selector(BrowserWindowController.copyPath),
             #selector(BrowserWindowController.copy(_:)), #selector(BrowserWindowController.toggleQuickLook)].allSatisfy { obstacle($0)?.contains("lamp") == true }
        }
        await check("branch: and nobody is told that it is selected") { browser.sharedSelection.paths.isEmpty }
        model.showChanges(.sinceCommit)
        await check("(branch: another list)", quiet: true) { model.changes?.scope == .sinceCommit && names.contains("notes.txt") }
        model.showChanges(.branch)
        await check("branch: going through the switch keeps the branch") { names.contains("lamp.ts") }
        model.endChanges()
        model.showChanges(.branch)
        await check("branch: and beginning anew has the one checked out again") { names == ["horn.ts", "old.md", "tide.ts"] }
    }

    func target() async {
        await check("branch: the other name has the same list") {
            if !panel.isVisible { SelfTest.click(line.target.button) }
            return panel.isVisible && !panel.isReading && panel.purpose == .target
        }
        if let row = panel.rows.firstIndex(where: { if case .branch(let branch) = $0 { branch.name == "lamp" } else { false } }) { panel.choose(row) }
        await check("branch: what it goes into can be another one") { line.target.button.title.hasPrefix("lamp") && names.count == 3 && model.branch?.target == "refs/heads/lamp" }
        model.endChanges()
        model.showChanges(.branch)
        await check("branch: which is remembered for this branch") { model.branch?.target == "refs/heads/lamp" && model.changes?.isRunning == false }
        git("branch", "-q", "-D", "lamp")
        model.refresh()
        await check("branch: until that one is gone") { model.branch?.target == "refs/heads/main" }
    }

    func nothing() async {
        model.showBranch("refs/heads/main")
        await check("branch: one into itself says that there is nothing to compare") {
            guard let found = model.branch, found.branch == found.target else { return false }
            return model.items.isEmpty && found.message(uncommitted: 2).help == .branch
        }
        model.showBranch(nil)
        await check("(branch: back)", quiet: true) { names.count == 3 }
    }

    func moves() async {
        git("stash", "-qu")
        git("commit", "-q", "--allow-empty", "-m", "nothing")
        await check("branch: a new commit is noticed") { line.words.stringValue.hasPrefix("2 commits.") }
        git("update-ref", "refs/heads/main", "refs/heads/fix/tide")
        await check("branch: and so is one in what it goes into, of which the status knows nothing") { model.items.isEmpty && model.branch?.changes?.commits == 0 }
        git("update-ref", "refs/heads/main", "refs/heads/fix/tide~2")
        await check("(branch: as it was)", quiet: true) { names.count == 3 }
    }

    /// Far down in a file that changed, while somebody commits more of it, above and below.
    func reads() async {
        let text = browser.sidePreview.code.text
        func lines(_ new: Int) -> String { "let a = 10\n" + (0..<new).map { "new \($0)\n" }.joined() + (1...400).map { "line \($0) of the tide\n" }.joined() + "last \(new)\n" }
        select("tide.ts")
        write("src/tide.ts", lines(0))
        commit("more")
        await check("(branch: a long file)", quiet: true) { text.string.contains("last 0") }
        SelfTest.scroll(text, to: 0.6)
        let above = SelfTest.top(text)
        write("src/tide.ts", lines(30))
        commit("more above")
        await check("(branch: with more above)", quiet: true) { text.string.contains("last 30") }
        await check("branch: after another commit the line that somebody reads is still at the top, though there is more above it now") { above?.hasPrefix("line ") == true && SelfTest.top(text) == above }
        git("reset", "-q", "--hard", "HEAD~2")
        await check("(branch: short again)", quiet: true) { text.string.contains("let c = 3") && !text.string.contains("line 400 ") }
    }

    /// FXer changes files while another one is being read, which stops the reading. Whatever is on show, that file still comes.
    func changesMeanwhile() async {
        let view = browser.sidePreview, text = view.code.text, looking = Looking.shared
        func tide(_ words: String) -> String { "let a = 1\n" + (1...400).map { "line \($0) of the tide\n" }.joined() + words + "\n" }
        func hasArrows() -> Bool { window.layoutIfNeeded(); return !view.code.arrows.isHidden && !view.code.arrows.arrows.isEmpty }
        write("src/tide.ts", tide("last"))
        commit("a long tide")
        // Only when this part runs alone.
        if looking.store == nil { await looking.open(KeptFolders(in: base + "-support")) }
        browser.keepTrack(nil)
        await check("(branch: tracked, too)", quiet: true) { model.kept?.root == base && model.kept?.look != nil }
        write("src/tide.ts", tide("last").replacingOccurrences(of: "let a = 1\n", with: "let a = 11\n"))
        write("horn.ts", "let horn = 2\n")
        for scope in [BrowserModel.ChangeScope.sinceCommit, .sinceLooked] {
            model.showChanges(scope)
            await check("(branch: two files, \(scope.title))", quiet: true) { model.changes?.scope == scope && names.contains("horn.ts") && names.contains("tide.ts") }
            select("horn.ts")
            await check("(branch: one of them, \(scope.title))", quiet: true) { text.string.contains("let horn = 2") && hasArrows() }
            select("tide.ts")
            browser.filesDidChange()
            await check("\(scope.title): a file chosen in the moment in which files change is shown, with its arrows") { view.title.stringValue == "tide.ts" && text.string.contains("let a = 11") && hasArrows() }
            browser.filesDidChange()
            await check("\(scope.title): and has them again after one more change") { text.string.contains("let a = 11") && hasArrows() }
        }

        // Undo puts another file in the place of the first, and for an instant there is none.
        write("src/tide.ts", "let a = 11\n" + tide("more"))
        await check("(branch: changed again)", quiet: true) { text.string.contains("more") }
        // So that all lines are in the difference, before and after.
        write("src/tide.ts", tide("last").replacingOccurrences(of: " of the tide", with: " of the tide "))
        await check("(branch: every line)", quiet: true) { text.string.contains("line 400 of the tide \n") }
        // Each line is there twice, removed and added, and only the added ones go away with the file.
        func row() -> Int? { window.layoutIfNeeded(); return text.place.map { (text.string as NSString).substring(to: $0.letter).filter { $0 == "\n" }.count } }
        let aside = base + "-aside.ts", files = FileManager.default
        for scope in [BrowserModel.ChangeScope.sinceLooked, .sinceCommit] {
            model.showChanges(scope)
            await check("(branch: every line, \(scope.title))", quiet: true) { model.changes?.scope == scope && names.contains("tide.ts") }
            select("tide.ts")
            for (scrolls, isEarly) in [(false, false), (false, true), (true, false)] {
                await check("(branch: on show, \(scope.title))", quiet: true) { view.title.stringValue == "tide.ts" && text.string.contains("line 400 of the tide \n") && hasArrows() }
                // Before that its height is a guess, and with it which line this is.
                text.layOut()
                SelfTest.scroll(text, to: 0.8)
                let read = row()
                await check("(branch: an added line at the top, \(scope.title), \(read ?? 0))", quiet: true) { read.map { $0 > 410 } == true }
                try? files.moveItem(atPath: base + "/src/tide.ts", toPath: aside)
                // As when the preview reads it before the list has noticed: the row still says that it changed.
                if isEarly {
                    browser.updatePreviews()
                    await check("(branch: read while it is away, \(scope.title))", quiet: true) { !text.string.contains("line 400 of the tide \n") || view.code.isHidden }
                }
                await check("(branch: away for a moment, \(scope.title))", quiet: true) { model.items.contains { $0.name == "tide.ts" && $0.isDeleted } && !text.string.contains("line 400 of the tide \n") }
                if scrolls { SelfTest.scroll(text, to: 0.3) }
                let between = SelfTest.top(text)
                try? files.moveItem(atPath: aside, toPath: base + "/src/tide.ts")
                await check("(branch: back again, \(scope.title))", quiet: true) { text.string.contains("line 400 of the tide \n") && hasArrows() }
                if scrolls {
                    await check("\(scope.title): unless somebody scrolled in the meantime") { between?.hasPrefix("line ") == true && row().map { $0 < 402 } == true && SelfTest.top(text) == between }
                } else {
                    await check("\(scope.title): a file that is away for a moment comes back at the line that somebody reads\(isEarly ? ", also when it was read before the list knew" : "")") { row() == read }
                }
            }
        }
        model.showChanges(.sinceLooked)
        await check("(branch: to review again)", quiet: true) { model.changes?.scope == .sinceLooked && names.contains("tide.ts") }

        // An answer shows the lines it is about, also when it is asked for twice.
        if let own = ReviewComment(path: "src/tide.ts", lines: [.init(old: nil, new: 301, text: "line 300 of the tide ")], text: "Why?") { Comments.shared.change(base) { $0.add(own) } }
        browser.copyComments(nil)
        model.showChanges(.answers)
        await check("(branch: an answer to come)", quiet: true) { model.changes?.scope == .answers && model.items.contains { $0.change?.answer != nil } }
        write("horn.ts", "let horn = 3\n")
        await check("(branch: and another file)", quiet: true) { names.contains("horn.ts") }
        select("horn.ts")
        await check("(branch: which is on show)", quiet: true) { text.string.contains("let horn = 3") }
        if let item = model.items.first(where: { $0.change?.answer != nil }) { list.selectForTest(item.key) }
        browser.filesDidChange()
        await check("Check the Answers: a comment chosen in that moment is shown at its lines") {
            guard text.string.contains("line 300 of the tide"), let line = SelfTest.top(text)?.split(separator: " ").last.flatMap({ Int($0) }) else { return false }
            return (270...300).contains(line)
        }
        Comments.shared.change(base) { comments in for comment in comments.all { comments.change(comment.id, to: "") }; comments.settle(Set(comments.all.map(\.id))) }

        // In a folder nothing is shown anew when its rows are the same.
        model.showChanges(.sinceCommit)
        await check("(branch: not committed)", quiet: true) { model.changes?.scope == .sinceCommit && names.contains("tide.ts") }
        select("tide.ts")
        await check("(branch: a difference)", quiet: true) { view.title.stringValue == "tide.ts" && hasArrows() }
        model.endChanges()
        select("a.txt")
        browser.filesDidChange()
        await check("a folder: a file chosen in that moment is shown, too") { view.title.stringValue == "a.txt" && text.string == "a" }

        model.showChanges(.branch)
        await check("(branch: on show again)", quiet: true) { names.count == 3 }
        select("horn.ts")
        await check("(branch: the horn)", quiet: true) { view.title.stringValue == "horn.ts" }
        write("src/tide.ts", tide("committed just now"))
        commit("meanwhile")
        select("tide.ts")
        browser.filesDidChange()
        await check("branch: a file chosen while somebody commits ends up as it was committed") { view.title.stringValue == "tide.ts" && text.string.contains("committed just now") && !hasArrows() }
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(branch: tracked no more)", quiet: true) { looking.folders.isEmpty }
        looking.scriptedAnswer = nil
        git("reset", "-q", "--hard", "HEAD~2")
        await check("(branch: short once more)", quiet: true) { names.count == 3 && text.string.contains("let c = 3") && !text.string.contains("line 400 ") }
    }

    func narrow() async {
        select("tide.ts")
        await check("(branch: a file on show)", quiet: true) { browser.sidePreview.heading.facts.first == "Branch" }
        browser.toggleFocus(nil)
        await check("branch: in the focused layout both names are on one line if they are whole there, or on two, and all fits") {
            window.layoutIfNeeded()
            let inside = [line.branch, line.into, line.target, line.words].allSatisfy { $0.frame.maxX <= line.bounds.width + 3 && $0.frame.maxY <= line.bounds.height + 0.5 }
            return browser.sides.isFocused && line.isNarrow && (line.branch.full + line.into.frame.width + line.target.full + 8 <= line.bounds.width + 4) == (line.target.frame.minY == line.branch.frame.minY) && line.words.frame.minY >= line.target.frame.maxY && line.words.frame.height > 10 && inside
                && bar.convert(line.frame, to: nil).width > 100 && list.table.tableColumn(withIdentifier: LinesCell.columnID)?.isHidden == true
        }
        await check("branch: where their list opens as well") {
            if !panel.isVisible { SelfTest.click(line.branch.button) }
            return panel.isVisible
        }
        panel.close()
        model.showChanges(.sinceCommit)
        await check("branch: while another list is on show there, only the switch’s last part gives up its name, and × is where it was") {
            window.layoutIfNeeded()
            let last = bar.choice.segmentCount - 1
            return model.changes?.scope == .sinceCommit && last >= 2 && (0..<last).allSatisfy { bar.choice.label(forSegment: $0)?.hasPrefix(bar.choices[$0].title) == true } && bar.choice.label(forSegment: last) == "" && bar.choice.image(forSegment: last) != nil
                && bar.choice.intrinsicContentSize.width <= bar.choice.frame.width && bar.choice.frame.maxX < bar.done.frame.minX && bar.done.frame.maxX == bar.bounds.width - 12 && bar.frame.height == PreviewView.headingHeight + 1
        }
        model.showChanges(.branch)
        browser.toggleFocus(nil)
        await check("branch: and beside the list they are on one line again") { !browser.sides.isFocused && !line.isNarrow && line.target.frame.minY == line.branch.frame.minY }
    }
}
#endif
