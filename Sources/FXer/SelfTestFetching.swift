#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// A merge request by its number or link, from a folder that stands for a server. Nothing goes online here.
extension SelfTest {
    /// - Parameter base: the project of `branches`, on `fix/tide`.
    static func fetching(_ browser: BrowserWindowController, _ base: String, _ work: String) async {
        let store = BranchLook.store
        PretendServers.use(work + "/servers")
        BranchLook.store = ReviewStore(in: work + "/fetched")
        let stage = FetchStage(browser, base, work + "/servers/git.example.com/sea/harbor.git")
        stage.make()
        await stage.asks()
        await stage.shows()
        await stage.reads()
        await stage.comments()
        await stage.strays()
        await stage.someStray()
        await stage.commentsHere()
        await stage.fails()
        await stage.narrow()
        await stage.stops()
        browser.branchList.close()
        browser.model.endChanges()
        PretendServers.use(nil)
        BranchLook.store = store
    }
}

private struct FetchStage {
    let browser: BrowserWindowController, base: String, server: String
    var list: FileListViewController { browser.list }
    var model: BrowserModel { browser.model }
    var bar: ChangesBar { list.changesBar }
    var line: BranchLine { bar.branch }
    var panel: BranchList { browser.branchList }
    var names: [String] { model.items.map(\.name) }
    var message: BranchLook.Found.Message? { if case .branch(let message) = list.shownState { message } else { nil } }

    init(_ browser: BrowserWindowController, _ base: String, _ server: String) { (self.browser, self.base, self.server) = (browser, base, server) }

    func check(_ what: String, quiet: Bool = false, _ holds: @escaping () -> Bool) async { _ = await SelfTest.check(what, quiet: quiet, holds) }

    @discardableResult func git(_ folder: String, _ arguments: String...) -> String {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: Git.executable ?? "/usr/bin/git")
        process.arguments = ["-C", folder, "-c", "user.name=Mara Lind", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null", "-c", "maintenance.auto=false"] + arguments
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return "" }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The server has `main`, `calm`, and MR 7, whose commits the project doesn't know.
    func make() {
        try? FileManager.default.createDirectory(atPath: server, withIntermediateDirectories: true)
        git(server, "init", "-q", "--bare")
        git(server, "symbolic-ref", "HEAD", "refs/heads/main")
        git(base, "remote", "add", "origin", server)
        git(base, "push", "-q", "origin", "main:refs/heads/main", "main:refs/heads/calm")
        git(base, "fetch", "-q", "origin")
        git(base, "remote", "set-head", "origin", "main")
        request("1")
    }

    /// Made in a folder of its own, so that the project has none of it.
    func request(_ text: String, below: String = "") {
        let making = PathTools.parent(of: server)! + "/making"
        git(base, "clone", "-q", server, making)
        FileManager.default.createFile(atPath: making + "/pier.ts", contents: Data("let pier = \(text)\n".utf8))
        FileManager.default.createFile(atPath: making + "/src/tide.ts", contents: Data("let a = 1\nlet b = \(text)00\nlet b = \(text)00\n\(below)".utf8))
        git(making, "add", "-A")
        git(making, "commit", "-qm", "a pier")
        git(making, "push", "-qf", "origin", "HEAD:refs/merge-requests/7/head")
        try? FileManager.default.removeItem(atPath: making)
    }

    func ask(_ text: String) async {
        if !panel.isVisible { browser.chooseBranch(nil) }
        await check("(fetching: the list of branches)", quiet: true) { panel.isVisible && !panel.isReading }
        panel.field.stringValue = text
        panel.search()
    }

    func asks() async {
        await ask("!7")
        await check("fetching: a number gives one row that says what would happen, with two lines about it") {
            guard panel.rows.count == 3, case .fetch(let wish) = panel.rows[0], case .words(let first) = panel.rows[1], case .words(let second) = panel.rows[2] else { return false }
            return wish.title == "MR 7" && wish.remote == "origin" && panel.table.selectedRow == 0 && first.contains("sign-in") && second.contains("You stay on fix/tide.") && panel.hints.stringValue.hasPrefix("↩ Fetch and Review")
        }
        await ask("https://git.example.com/sea/harbor/-/merge_requests/7/diffs")
        await check("fetching: and so does a link") { if case .fetch(let wish)? = panel.rows.first { wish.number == 7 && panel.rows.count == 3 } else { false } }
        await ask("https://someone:secret@git.example.com/land/farm/-/merge_requests/7")
        await check("fetching: a link to another project is refused, by its name only") {
            panel.rows.isEmpty && panel.status.stringValue.contains("land/farm") && !panel.status.stringValue.contains("secret") && !panel.status.stringValue.contains("example.com")
        }
        await check("fetching: nothing was fetched by asking") { !FileManager.default.fileExists(atPath: PathTools.parent(of: base)! + "/fetched/Reviews") }
    }

    func shows() async {
        let before = git(base, "for-each-ref") + git(base, "count-objects", "-v")
        await ask("7")
        _ = panel.control(panel.field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
        await check("fetching: Return gets it, and shows what it changes") { !panel.isVisible && names == ["pier.ts", "tide.ts"] && line.branch.button.title.hasPrefix("MR 7") && line.target.button.title.hasPrefix("origin/main") }
        await check("fetching: with who wrote it") { line.words.stringValue.hasPrefix("1 commit by Mara Lind. Fetched ") }
        await check("fetching: the project got no branch and no commit from it") { git(base, "for-each-ref") + git(base, "count-objects", "-v") == before }
        if let item = model.items.first(where: { $0.name == "pier.ts" }) { list.selectForTest(item.key) }
        await check("fetching: the preview shows a file that isn't in the folder, and says MR") { browser.sidePreview.heading.facts.first == "MR" && browser.sidePreview.code.text.string.contains("let pier = 1") }
        await check("fetching: which can't be opened from here, and it says why") { browser.obstacle(to: #selector(BrowserWindowController.openSelection))?.contains("MR 7") == true }
        /// By their own words: in a folder that is tracked, nothing else would hold these back.
        func saysWhy() -> Bool {
            [#selector(BrowserWindowController.putBack), #selector(BrowserWindowController.discardLines)].allSatisfy { browser.obstacle(to: $0) == "These are commits, which FXer doesn’t change" }
                && [#selector(BrowserWindowController.markSeen), #selector(BrowserWindowController.markAllSeen)].allSatisfy { browser.obstacle(to: $0) == "Only in the list To Review (⌥⌘G)" }
        }
        await check("fetching: nothing changes a file from here, and no arrow discards") {
            [#selector(BrowserWindowController.trashSelection), #selector(BrowserWindowController.renameSelection), #selector(BrowserWindowController.cut(_:)), #selector(BrowserWindowController.duplicateSelection),
             #selector(BrowserWindowController.putBack), #selector(BrowserWindowController.discardLines), #selector(BrowserWindowController.markSeen)].allSatisfy { browser.obstacle(to: $0) != nil } && saysWhy() && browser.sidePreview.code.arrows.arrows.isEmpty
        }
        request("2")
        await check("fetching: Fetch Again stands beside the names, and gets what is new") {
            if !bar.fetch.isHidden, bar.fetch.accessibilityLabel() == "Fetch Again", !browser.sidePreview.code.text.string.contains("let pier = 2"), model.branchLook.fetching == nil { SelfTest.click(bar.fetch) }
            return browser.sidePreview.code.text.string.contains("let pier = 2")
        }
        browser.chooseTarget(nil)
        await check("fetching: it can only go into branches of the same remote") {
            !panel.isReading && panel.rows.count == 3 && panel.rows.allSatisfy { if case .branch(let branch) = $0 { branch.remote == "origin" } else { $0 == .heading("On origin") } }
        }
        if let row = panel.rows.firstIndex(where: { if case .branch(let branch) = $0 { branch.name == "calm" } else { false } }) { panel.choose(row) }
        await check("fetching: and another one can be chosen") { line.target.button.title.hasPrefix("origin/calm") && names.count == 2 }
        model.showBranch(nil)
        await check("(fetching: back)", quiet: true) { names == ["horn.ts", "old.md", "tide.ts"] && bar.fetch.isHidden }
        await ask("7")
        await check("fetching: one that is here can be seen again without the network") { panel.rows.contains { if case .request(let request) = $0 { request.number == 7 } else { false } } }
        if let row = panel.rows.firstIndex(where: { if case .request = $0 { true } else { false } }) { panel.choose(row) }
        await check("fetching: into what was chosen for it") { names.count == 2 && line.target.button.title.hasPrefix("origin/calm") }
    }

    /// Far down in a file of the MR, while its author adds to it.
    func reads() async {
        let view = browser.sidePreview, text = view.code.text
        func lines(_ new: Int) -> String { (0..<new).map { "new \($0)\n" }.joined() + (1...400).map { "line \($0) of the tide\n" }.joined() }
        func fetchAgain(_ what: String, _ isThere: @escaping () -> Bool) async {
            browser.fetchReviewAgain(nil)
            await check("(fetching: \(what))", quiet: true) { model.branchLook.fetching == nil && isThere() }
        }
        if let item = model.items.first(where: { $0.name == "tide.ts" }) { list.selectForTest(item.key) }
        request("2", below: lines(0))
        await fetchAgain("a long file") { text.string.contains("line 400 ") }
        SelfTest.scroll(text, to: 0.6)
        let above = SelfTest.top(text)
        request("2", below: lines(30))
        await fetchAgain("with more above") { text.string.contains("new 29") }
        await check("fetching: after Fetch Again the line that somebody reads is still at the top, though there is more above it now") { list.selectedItems.map(\.name) == ["tide.ts"] && above?.hasPrefix("line ") == true && SelfTest.top(text) == above }
        // The same file in another MR is another matter.
        if let item = model.items.first(where: { $0.name == "tide.ts" }), let away = model.away {
            view.show(item, in: model.project?.root, reviewed: model.lookedRoot, away: AwaySubject(.request(remote: "origin", number: 8), in: away.place))
            await check("fetching: the same file of another MR begins at its top") { text.string.contains("line 400 ") && text.place == nil }
            browser.updatePreviews()
        }
        request("2")
        await fetchAgain("short again") { text.string.contains("let b = 200") && !text.string.contains("line 400 ") }
    }

    /// On the MR: its own, never the folder's, and for nobody but the person.
    func comments() async {
        let root = model.lookedRoot, view = browser.sidePreview, sharing = CommentSharing.shared, work = PathTools.parent(of: base)!, files = FileManager.default
        // The file that `fxer review` reads, with one of the folder's in it, so that it is known to be written.
        try? files.createDirectory(atPath: work + "/told", withIntermediateDirectories: true)
        let told = SharedComments(in: work + "/told", requests: work + "/asked")
        func shared() -> String { files.contents(atPath: told.path).map { String(decoding: $0, as: UTF8.self) } ?? "" }
        if let item = model.items.first(where: { $0.name == "tide.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: a file with lines)", quiet: true) { view.code.text.string.contains("let b = 200") && view.canComment }
        // The line is there twice, and the second one is meant.
        let row = view.code.text.string.components(separatedBy: "\n").lastIndex { $0.contains("let b = 200") } ?? 0
        view.commentForTest("Why 200?", on: row...row)
        await check("fetching: a comment on it is shown at its line, and isn’t one of the folder’s") {
            view.code.marked == [row] && Comments.shared.of(root).isEmpty && Comments.shared.roots.isEmpty && model.away.map { Comments.shared.of($0.key).all.count } == 1
        }
        let before = sharing.store
        sharing.store = told
        sharing.begin()
        if let own = ReviewComment(path: "a.txt", text: "One of the folder’s") { Comments.shared.change(root) { $0.add(own) } }
        await check("fetching: and `fxer review` tells only the folder’s") { shared().contains("One of the folder’s") && !shared().contains("Why 200?") }
        Comments.shared.change(root) { $0 = ReviewComments() }
        await check("(fetching: none left to tell)", quiet: true) { !shared().contains("One of the folder’s") }
        sharing.end()
        sharing.store = before
        await check("fetching: it can be copied, and removed") { bar.comments.accessibilityLabel() == "Copy 1 Comment" && !bar.remove.isHidden && browser.obstacle(to: #selector(BrowserWindowController.copyComments)) == nil }
        SelfTest.click(bar.comments)
        await check("fetching: the message says what it is about, and that the files here are to stay") {
            guard let text = FileClipboard.shared.pasteboard.string(forType: .string) else { return false }
            return text.hasPrefix("My review comments on MR 7 (Mara Lind), into origin/calm:") && text.contains("Please change nothing here") && text.contains("Why 200?") && text.contains("src/tide.ts, line 3")
        }
        await check("fetching: afterwards it is still there, and no agent is waited for") { !bar.comments.isHidden && view.code.marked == [row] && model.away.map { Comments.shared.of($0.key).listed.isEmpty } == true && !model.changeScopes.contains(.answers) }
        model.showBranch(nil)
        await check("fetching: the own branch has none of it") { names.count == 3 && bar.comments.isHidden && bar.remove.isHidden }
        if let request = BranchLook.store?.requests(of: base + "/.git").first { model.showRequest(request) }
        await check("fetching: and with the MR it is back") { names.count == 2 && !bar.comments.isHidden }
        let scripted = Looking.shared.scriptedAnswer
        Looking.shared.scriptedAnswer = { false }
        browser.removeComments(nil)
        try? await Task.sleep(for: .milliseconds(100))
        await check("fetching: Cancel keeps it") { !bar.comments.isHidden }
        Looking.shared.scriptedAnswer = { true }
        await check("fetching: Remove takes it away") { if !bar.remove.isHidden { SelfTest.click(bar.remove) }; return bar.comments.isHidden && model.away.map { Comments.shared.of($0.key).isEmpty } == true }
        Looking.shared.scriptedAnswer = scripted
    }

    /// The author changes the very lines that somebody commented on.
    func strays() async {
        let view = browser.sidePreview, card = view.strays
        guard let away = model.away else { return await check("fetching: an MR is on show") { false } }
        func fetchAgain(_ text: String) async {
            request(text)
            browser.fetchReviewAgain(nil)
            await check("(fetching: version \(text))", quiet: true) { model.branchLook.fetching == nil && view.code.text.string.contains("let b = \(text)00") }
        }
        if let item = model.items.first(where: { $0.name == "tide.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: its lines)", quiet: true) { view.code.text.string.contains("let b = 200") && view.canComment }
        let rows = view.code.text.string.components(separatedBy: "\n").enumerated().filter { $0.element.contains("let b = 200") }.map(\.offset)
        guard rows.count == 2 else { return await check("fetching: the line is there twice") { false } }
        view.commentForTest("Why 200 here?", on: rows[0]...rows[0])
        view.commentForTest("And why again?", on: rows[1]...rows[1])
        await check("fetching: comments beside their lines need nothing else") { view.code.marked == Set(rows) && card.isHidden && card.frame.height == 0 }
        await fetchAgain("3")
        await check("fetching: a comment whose line the author changed stands above the code, with the line it was about") {
            browser.window?.layoutIfNeeded()
            return view.code.marked.isEmpty && !card.isHidden && card.frame.height > 40 && card.words.stringValue == "“Why 200 here?”" && card.quote.stringValue == "let b = 200" && card.heading.stringValue == "On line 2 of an earlier version"
        }
        await check("fetching: and nothing of it is cut off or reaches over the code") {
            [card.heading, card.quote, card.words, card.edit, card.next].allSatisfy { card.bounds.insetBy(dx: -3, dy: -3).contains($0.convert($0.bounds, to: card)) } && view.code.convert(view.code.bounds, to: view).intersection(card.frame).isEmpty
        }
        await check("(fetching: two of them)", quiet: true) { !card.next.isHidden && card.next.title == "1 of 2" }
        SelfTest.click(card.next)
        await check("fetching: a click shows the next one") { card.words.stringValue == "“And why again?”" && card.next.title == "2 of 2" }
        // As the bubble does when it closes without words.
        if let id = Comments.shared.of(away.key).all.first(where: { $0.text.hasPrefix("And") })?.id { Comments.shared.change(away.key) { $0.change(id, to: "") } }
        await check("fetching: a deleted one goes from there, and the other stays") { card.words.stringValue == "“Why 200 here?”" && card.next.isHidden && !card.isHidden }
        if let item = model.items.first(where: { $0.name == "pier.ts" }) { list.selectForTest(item.key) }
        await check("fetching: it is only above its own file") { view.code.text.string.contains("let pier") && card.isHidden && card.frame.height == 0 }
        if let item = model.items.first(where: { $0.name == "tide.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: and there again)", quiet: true) { !card.isHidden }
        await fetchAgain("2")
        await check("fetching: when the line is as it was, the comment is beside it again") { view.code.marked == [rows[0]] && card.isHidden }
        Comments.shared.change(away.key) { $0 = ReviewComments() }
        await check("(fetching: no comments left)", quiet: true) { view.code.marked.isEmpty }
    }

    /// Three comments in one file, and its author changes the lines of the first and the last, and adds one above them all.
    func someStray() async {
        let view = browser.sidePreview, card = view.strays
        guard let away = model.away else { return await check("fetching: an MR is on show") { false } }
        func row(_ text: String) -> Int? { view.code.text.string.components(separatedBy: "\n").firstIndex { $0.contains(text) } }
        func fetchAgain(_ below: String, until text: String) async {
            request("2", below: below)
            browser.fetchReviewAgain(nil)
            await check("(fetching: a version with \(text))", quiet: true) { model.branchLook.fetching == nil && row(text) != nil && view.canComment }
        }
        await fetchAgain("let c = 10\nlet d = 20\nlet e = 30\n", until: "let e = 30")
        // Not in the order of the file.
        for (text, line) in [("About e", "let e = 30"), ("About c", "let c = 10"), ("About d", "let d = 20")] { if let row = row(line) { view.commentForTest(text, on: row...row) } }
        await check("fetching: three comments in one file stand beside their lines") { view.code.marked == Set(["let c = 10", "let d = 20", "let e = 30"].compactMap(row)) && view.code.marked.count == 3 && card.isHidden }
        await fetchAgain("let new = 5\nlet c = 11\nlet d = 20\nlet e = 31\n", until: "let e = 31")
        await check("fetching: when two of the three lines changed, the other comment stays beside its own, which moved down") { view.code.marked == Set([row("let d = 20")].compactMap(\.self)) && view.code.marked.count == 1 }
        await check("fetching: and the two stand above the code, the first in the file first") { card.words.stringValue == "“About c”" && card.quote.stringValue == "let c = 10" && card.heading.stringValue == "On line 4 of an earlier version" && card.next.title == "1 of 2" }
        SelfTest.click(card.next)
        await check("fetching: then the other one, with its own line") { card.words.stringValue == "“About e”" && card.quote.stringValue == "let e = 30" && card.heading.stringValue == "On line 6 of an earlier version" && card.next.title == "2 of 2" }
        SelfTest.click(card.next)
        await check("fetching: and after the last the first again") { card.words.stringValue == "“About c”" && card.next.title == "1 of 2" }
        await check("fetching: the message has all three") { ["About c", "About d", "About e"].allSatisfy { Comments.shared.of(away.key).message(in: away.key)?.text.contains($0) == true } }
        Comments.shared.change(away.key) { $0 = ReviewComments() }
        request("2")
        browser.fetchReviewAgain(nil)
        await check("(fetching: as it was)", quiet: true) { model.branchLook.fetching == nil && row("let e") == nil && row("let b = 200") != nil && view.code.marked.isEmpty && card.isHidden }
    }

    /// On the branch that is checked out: the folder's own, by the lines of its files.
    func commentsHere() async {
        let root = model.lookedRoot, view = browser.sidePreview, file = base + "/src/tide.ts", before = FileManager.default.contents(atPath: file)
        FileManager.default.createFile(atPath: file, contents: Data("// not committed\nlet a = 10\nlet b = 2\nlet c = 3\n".utf8))
        model.showBranch(nil)
        await check("(fetching: the own branch)", quiet: true) { names.count == 3 }
        if let item = model.items.first(where: { $0.name == "tide.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: its file)", quiet: true) { view.heading.facts.first == "Branch" && view.code.text.string.contains("let c = 3") && view.canComment }
        let row = view.code.text.string.components(separatedBy: "\n").firstIndex { $0.contains("let c = 3") } ?? 0
        view.commentForTest("Is c used?", on: row...row)
        await check("fetching: a comment on the own branch is the folder’s, with the number that its line has there") {
            Comments.shared.of(root).open.first?.first == 4 && view.code.marked == [row] && bar.comments.accessibilityLabel() == "Copy 1 Comment" && bar.remove.isHidden
        }
        Comments.shared.change(root) { $0 = ReviewComments() }
        FileManager.default.createFile(atPath: file, contents: before)
        if let request = BranchLook.store?.requests(of: base + "/.git").first { model.showRequest(request) }
        await check("(fetching: the MR again)", quiet: true) { names.count == 2 }
    }

    func fails() async {
        await ask("99")
        panel.choose(0)
        await check("fetching: a number that isn't there is said to be so, and no target is made up") { message?.title == "No MR 99 on origin" && line.branch.button.title.hasPrefix("MR 99") && line.target.isHidden && names.isEmpty }
        git(base, "remote", "set-url", "origin", "git://git.example.com/sea/harbor.git")
        await ask("7")
        await check("fetching: a remote that is reached another way isn't tried") { panel.status.stringValue.contains("only by https or ssh") && !panel.rows.contains { if case .fetch = $0 { true } else { false } } }
        panel.close()
        model.fetch(ForgeWish(number: 7, kind: .merge, remote: "origin"))
        await check("fetching: not even when it became one meanwhile") { line.words.stringValue.hasPrefix("FXer doesn’t fetch from there.") && names.count == 2 }
        git(base, "remote", "set-url", "origin", server)
        let request = BranchLook.store?.requests(of: base + "/.git").first
        if let request { model.showRequest(request) }
        await check("(fetching: the MR)", quiet: true) { names.count == 2 }
        git(server, "update-ref", "-d", "refs/merge-requests/7/head")
        browser.fetchReviewAgain(nil)
        await check("fetching: when it can't come again, what is here stays, and it says so") { names.count == 2 && line.words.stringValue.hasPrefix("No MR 7 on origin.") && line.words.toolTip?.contains("Check the number") == true }
    }

    func narrow() async {
        await crowded()
        if let item = model.items.first(where: { $0.name == "pier.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: a file on show)", quiet: true) { browser.sidePreview.heading.facts.first == "MR" }
        browser.toggleFocus(nil)
        await check("fetching: in the focused layout the words are below the names, and Fetch Again, in words too, ends their last line or has one of its own") {
            browser.window?.layoutIfNeeded()
            let words = line.convert(line.words.frame, to: bar), last = bar.fetch.frame.minY >= words.maxY || abs(bar.fetch.frame.maxY - words.maxY) <= 4 && bar.fetch.frame.maxX > words.maxX
            return browser.sides.isFocused && !bar.fetch.isHidden && bar.fetch.title == "Fetch Again" && bar.fetch.image == nil && last && line.words.stringValue.contains("\n") && bar.fetch.frame.maxY < bar.bounds.height
                && [line.branch, line.target, line.words].allSatisfy { $0.frame.maxX <= line.bounds.width + 3 && $0.frame.maxY <= line.bounds.height + 0.5 }
        }
        browser.toggleFocus(nil)
    }

    /// Beside the list, with all the buttons there are.
    func crowded() async {
        guard let window = browser.window, let away = model.away, let comment = ReviewComment(path: "pier.ts", text: "x") else { return }
        let frame = window.frame
        Comments.shared.change(away.key) { $0.add(comment) }
        for width in [1200, 900, 700, 580] as [CGFloat] {
            window.setFrame(NSRect(origin: frame.origin, size: NSSize(width: width, height: frame.height)), display: true)
            await check("fetching: in a window \(Int(width)) wide both names can be read, and no button covers another") {
                window.layoutIfNeeded()
                let buttons = [bar.remove, bar.fetch, bar.comments].map { $0.convert($0.bounds, to: bar) }.sorted { $0.minX < $1.minX }, names = line.convert(line.bounds, to: bar)
                return line.branch.button.title.hasPrefix("MR 7") && line.target.button.title.hasPrefix("origin/calm") && names.maxX <= buttons[0].minX && zip(buttons, buttons.dropFirst()).allSatisfy { $0.maxX <= $1.minX }
                    && buttons[2].maxX <= bar.bounds.width && line.words.frame.maxX <= line.bounds.width + 4 && [bar.remove, bar.fetch, bar.comments].allSatisfy { $0.frame.width >= $0.intrinsicContentSize.width - 0.5 && ($0 === bar.remove || $0.frame.height == Theme.buttonHeight) && $0.accessibilityLabel()?.isEmpty == false }
            }
        }
        window.setFrame(frame, display: true)
        Comments.shared.change(away.key) { $0 = ReviewComments() }
    }

    func stops() async {
        model.showBranch(nil)
        await check("(fetching: the own branch)", quiet: true) { names.count == 3 }
        model.fetch(ForgeWish(number: 7, kind: .merge, remote: "origin"))
        await check("fetching: while it runs, the same button stops it") {
            if model.branchLook.fetching?.isRunning == true, bar.fetch.title == "Stop" { SelfTest.click(bar.fetch) }
            return model.branchLook.fetching == nil && names == ["horn.ts", "old.md", "tide.ts"] && bar.fetch.isHidden
        }
    }
}
#endif
