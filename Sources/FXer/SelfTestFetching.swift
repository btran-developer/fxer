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
    func request(_ text: String) {
        let making = PathTools.parent(of: server)! + "/making"
        git(base, "clone", "-q", server, making)
        FileManager.default.createFile(atPath: making + "/pier.ts", contents: Data("let pier = \(text)\n".utf8))
        FileManager.default.createFile(atPath: making + "/src/tide.ts", contents: Data("let a = 1\nlet b = \(text)00\n".utf8))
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
        request("2")
        await check("fetching: Fetch Again stands beside the names, and gets what is new") {
            if !bar.fetch.isHidden, bar.fetch.title == "Fetch Again", !browser.sidePreview.code.text.string.contains("let pier = 2"), model.branchLook.fetching == nil { SelfTest.click(bar.fetch) }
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
        if let item = model.items.first(where: { $0.name == "pier.ts" }) { list.selectForTest(item.key) }
        await check("(fetching: a file on show)", quiet: true) { browser.sidePreview.heading.facts.first == "MR" }
        browser.toggleFocus(nil)
        await check("fetching: in the focused layout the names, the words and Fetch Again fit, one below the other") {
            browser.window?.layoutIfNeeded()
            return browser.sides.isFocused && !bar.fetch.isHidden && bar.fetch.frame.minY >= line.frame.maxY && bar.fetch.frame.maxX <= bar.bounds.width && bar.done.frame.maxY < bar.bounds.height
                && [line.branch, line.target, line.words].allSatisfy { $0.frame.maxX <= line.bounds.width + 3 && $0.frame.maxY <= line.bounds.height + 0.5 }
        }
        browser.toggleFocus(nil)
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
