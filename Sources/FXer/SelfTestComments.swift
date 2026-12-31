#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Comments with several agents at work: each worktree has its own, and a new file takes them on its lines like a changed one.
extension SelfTest {
    static func commentsApart(_ browser: BrowserWindowController, _ base: String) async {
        let files = FileManager.default, model = browser.model, list = browser.list, looking = Looking.shared
        let harbor = base + "/harbor", night = harbor + "/.claude/worktrees/night"
        func write(_ path: String, _ text: String) {
            try? files.createDirectory(atPath: PathTools.parent(of: path)!, withIntermediateDirectories: true)
            files.createFile(atPath: path, contents: Data(text.utf8))
        }
        write(harbor + "/.git/HEAD", "ref: refs/heads/main\n")
        write(harbor + "/.git/config", "[core]\n\trepositoryformatversion = 0\n\tbare = false\n")
        for folder in ["objects", "refs/heads"] { try? files.createDirectory(atPath: harbor + "/.git/" + folder, withIntermediateDirectories: true) }
        write(harbor + "/src/tide.ts", "let a = 1\n")
        write(harbor + "/.git/worktrees/night/gitdir", night + "/.git\n")
        write(harbor + "/.git/worktrees/night/HEAD", "ref: refs/heads/night-mode\n")
        write(harbor + "/.git/worktrees/night/commondir", "../..\n")
        write(night + "/.git", "gitdir: \(harbor)/.git/worktrees/night\n")
        write(night + "/src/tide.ts", "let a = 1\n")

        _ = await looking.keep(harbor)
        model.open(harbor + "/src")
        await check("(a tracked repository)", quiet: true) { model.path == harbor + "/src" && model.phase == .ready && model.kept?.root == harbor && model.status?.branch == "main" }
        model.open(night + "/src")
        await check("a worktree inside a tracked repository is not taken for a part of it") {
            model.path == night + "/src" && model.phase == .ready && model.status?.branch == "night-mode" && model.kept == nil && model.lookedRoot == night
        }

        // New to git, and new since the folder is tracked.
        for (root, name) in [(harbor, "clock.ts"), (night, "lamp.ts")] {
            write(root + "/src/" + name, "let one = 1\nlet two = 2\nlet three = 3\n")
            model.open(root + "/src")
            await check("(\(name))", quiet: true) { model.path == root + "/src" && model.phase == .ready && model.items.contains { $0.name == name } }
            await pick(browser, name)
            let view = PreviewView(), window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            for scope in [BrowserModel.ChangeScope.sinceCommit, .sinceLooked] where scope == .sinceCommit || model.kept != nil {
                model.showChanges(scope)
                await check("(\(name) is a change)", quiet: true) { model.changes?.scope == scope && model.items.contains { $0.name == name && $0.change != nil } }
                view.show(model.items.first { $0.name == name }, in: model.project?.root, reviewed: model.lookedRoot)
                await check("the lines of a new file take comments, in \(scope.title)") { view.canComment && !view.code.isHidden }
                var asked: ClosedRange<Int>?
                let usual = view.code.onLines
                view.code.onLines = { lines, _ in asked = lines }
                let second = 1, place = view.code.reveal(second), point = view.code.numbers.convert(NSPoint(x: place.midX, y: place.midY), to: nil)
                for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let event = NSEvent.mouseEvent(with: kind, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                    if kind == .leftMouseDown { view.code.numbers.mouseDown(with: event) } else { view.code.numbers.mouseUp(with: event) }
                }
                await check("by a click on the number") { asked == second...second }
                view.code.onLines = usual
            }
            view.commentForTest("About \(name).", on: 1...1)
            view.stop()
            model.endChanges()
        }
        func said(_ root: String) -> String { Comments.shared.of(root).message(in: root)?.text ?? "" }
        await check("each has its own comments, with its branch") {
            said(harbor).contains("on the branch main") && said(harbor).contains("clock.ts, line 2\n   > let two = 2") && !said(harbor).contains("lamp")
                && said(night).contains("on the branch night-mode") && said(night).contains("1. src/lamp.ts, line 2") && !said(night).contains("clock")
        }

        browser.copyComments(nil)
        await check("handing over those of the worktree tracks it by itself, and leaves the others alone") {
            looking.folders.contains { $0.root == night } && model.kept?.root == night && model.kept?.look?.asked.count == 1 && Comments.shared.of(harbor).open.count == 1
        }
        write(night + "/src/lamp.ts", "let one = 1\nlet two = 22\nlet three = 3\n")
        model.showChanges(.answers)
        await check("so its answers can be told") { model.items.map { $0.change?.answer.map { $0.number + $0.word } } == ["1. Changed"] }
        model.endChanges()
        for root in [harbor, night] { Comments.shared.change(root) { comments in for comment in comments.all { comments.change(comment.id, to: "") }; comments.settle(Set(comments.all.map(\.id))) } }
        looking.scriptedAnswer = { true }
        for root in [night, harbor] {
            model.open(root)
            await check("(back in \(root == night ? "the worktree" : "the repository"))", quiet: true) { model.path == root && model.phase == .ready && model.kept?.root == root }
            browser.stopKeepingTrack(nil)
            await check("(no longer tracked)", quiet: true) { !looking.folders.contains { $0.root == root } }
        }
        looking.scriptedAnswer = nil
        await newFiles(browser, base + "/pier")
    }

    /// The same in the window's own previews, with git's own files, and with the kinds of files that show something else than their lines.
    private static func newFiles(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window, let tool = Git.executable else { return _ = await check("new files: a window, and git") { false } }
        let files = FileManager.default, model = browser.model, list = browser.list, looking = Looking.shared
        let before = (style: list.style, preview: Settings.showsPreview, frame: window.frame)
        func git(_ arguments: String...) {
            let process = Process()
            process.executableURL = URL(filePath: tool)
            process.arguments = ["-C", base, "-c", "user.name=T", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", "-c", "init.defaultBranch=main"] + arguments
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
            process.waitUntilExit()
        }
        func write(_ name: String, _ text: String) { files.createFile(atPath: base + "/" + name, contents: Data(text.utf8)) }
        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        write("old.ts", "let a = 1\n")
        git("init", "-q")
        git("add", "-A")
        git("commit", "-qm", "x")
        window.setFrame(NSRect(x: before.frame.minX, y: before.frame.minY, width: 1200, height: 700), display: true)
        list.setStyle(.list)
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        model.open(base)
        await check("(new files: a repository)", quiet: true) { model.path == base && model.phase == .ready && model.project?.root == base }
        _ = await looking.keep(base)
        write("quay.ts", "let one = 1\nlet two = 2\n")
        write("added.ts", "let one = 1\nlet two = 2\n")
        write("notes.md", "# One\n\ntwo\n")
        write("wide.json", "{\"a\":1,\n\"b\":2}")
        write("Dockerfile", "FROM a\nRUN b\n")
        write("clock.ts", "// Formats a time of day on a 24-hour clock, like \"14:12\".\nexport function formatTime(time: Date): string {\n  const hours = String(time.getHours()).padStart(2, \"0\")\n  const minutes = String(time.getMinutes()).padStart(2, \"0\")\n  return `${hours}:${minutes}`\n}\n")
        git("add", "added.ts")
        let names = ["quay.ts", "added.ts", "notes.md", "wide.json", "Dockerfile"]

        /// What a click on the second number does, once the file is on show there.
        func clicked(_ view: PreviewView, _ name: String) async -> String {
            await pick(browser, name)
            await check("(new files: \(name) on show)", quiet: true) { view.window === window && !view.isHiddenOrHasHiddenAncestor && view.title.stringValue == name && view.fileComment.isHidden == false }
            window.layoutIfNeeded()
            if case .markdown = view.content, view.code.isHidden { return "read" }
            guard !view.code.isHidden else { return "no lines" }
            var asked: ClosedRange<Int>?
            let usual = view.code.onLines, place = view.code.reveal(1)
            // The bubble itself needs a window on the screen.
            if usual != nil { view.code.onLines = { lines, _ in asked = lines } }
            click(at: view.code.numbers.convert(NSPoint(x: place.midX, y: place.midY), to: nil), in: window)
            view.code.onLines = usual
            return asked == 1...1 ? "takes it" : view.code.numbers.toolTip?.contains("Comment on File") == true ? "says why not" : "nothing"
        }
        func all(_ view: PreviewView) async -> [String] {
            var said: [String] = []
            for name in names { said.append(await clicked(view, name)) }
            return said
        }
        let wanted = ["takes it", "takes it", "takes it", "takes it", "takes it"]
        for scope in [BrowserModel.ChangeScope.sinceCommit, .sinceLooked] {
            model.showChanges(scope)
            await check("(new files: listed)", quiet: true) { model.changes?.scope == scope && names.allSatisfy { name in model.items.contains { $0.name == name && $0.change != nil } }
                // Git may have been asked before the file was staged. Then its row moves to the other group a moment later, and is selected no more.
                && (scope != .sinceCommit || model.items.first { $0.name == "added.ts" }?.change?.section == .staged) }
            _ = await clicked(browser.sidePreview, "quay.ts")
            await check("all lines of a new file look added, beside \(scope.title)") {
                browser.sidePreview.code.text.lines.map(\.sign) == ["+", "+"] && browser.sidePreview.code.text.lines.allSatisfy { $0.tint == Theme.added } && browser.sidePreview.heading.facts == ["New", "+2"]
            }
            let said = await all(browser.sidePreview)
            await check("a click on a line of a new file, beside \(scope.title): \(zip(names, said).map { "\($0) \($1)" }.joined(separator: ", "))") { said == wanted }
        }
        _ = await clicked(browser.sidePreview, "notes.md")
        let mode = browser.sidePreview.mode
        await check("new Markdown shows its lines among the changes") { mode.selectedSegment == 1 && browser.sidePreview.canComment }
        mode.selectedSegment = 0
        mode.sendAction(mode.action, to: mode.target)
        await check("and is a page again with one click") { browser.sidePreview.code.isHidden && !mode.isHidden }

        // Where long lines wrap, macOS only guesses the places of those that it didn't lay out since. So no line is looked up again before a click.
        _ = await clicked(browser.sidePreview, "clock.ts")
        var clicks = 0, lost: [String] = []
        for width in [900, 1000, 900, 860] as [CGFloat] {
            window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: width, height: 700)), display: true)
            try? await Task.sleep(for: .milliseconds(700))
            let code = browser.sidePreview.code, usual = code.onLines
            for line in 0..<6 {
                let place = code.reveal(line)
                for _ in 0..<3 {
                    var asked: ClosedRange<Int>?
                    code.onLines = { lines, _ in asked = lines }
                    click(at: code.numbers.convert(NSPoint(x: place.midX, y: place.minY + 9), to: nil), in: window)
                    clicks += 1
                    if asked != line...line { lost.append("\(Int(width)): line \(line + 1), \(asked.map { "\($0)" } ?? "nothing")") }
                }
            }
            code.onLines = usual
        }
        await check("every click on the number of a line that wraps counts\(lost.isEmpty ? "" : ", but not \(lost.count) of \(clicks): \(lost.prefix(4).joined(separator: "; "))")") { clicks == 72 && lost.isEmpty }
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 1200, height: 700)), display: true)
        // For a moment after the file changed, all heights are a guess, and drawing the window would hide that. So the numbers get these clicks themselves.
        let code = browser.sidePreview.code, usual = code.onLines
        var wrong: [String] = []
        for line in 0..<6 {
            let place = code.reveal(line), wanted = line...line
            for y in stride(from: place.minY + 9, to: place.maxY, by: 18) {
                var asked: ClosedRange<Int>?
                code.onLines = { lines, _ in asked = lines }
                if let storage = code.text.textStorage { storage.setAttributedString(NSAttributedString(attributedString: storage)) }
                let point = code.numbers.convert(NSPoint(x: place.midX, y: y), to: nil)
                code.numbers.mouseDown(with: mouse(.leftMouseDown, point, window, 1))
                code.numbers.mouseUp(with: mouse(.leftMouseUp, point, window, 1))
                if asked != wanted { wrong.append("line \(line + 1), \(asked.map { "\($0)" } ?? "nothing")") }
            }
        }
        code.onLines = usual
        await check("and so it does right after the file changed\(wrong.isEmpty ? "" : ", but not \(wrong.joined(separator: "; "))")") { wrong.isEmpty }

        model.endChanges()
        browser.toggleSidePreview(nil)
        list.setStyle(.columns)
        await check("(new files: columns)", quiet: true) { model.changes == nil && model.phase == .ready && !list.columns.isHidden && list.columns.panes.contains { $0.path == base } }
        let said = await all(list.columnPreview)
        await check("(new files: no colours in a folder)", quiet: true) { list.columnPreview.code.text.lines.allSatisfy { $0.sign == nil } }
        await check("and beside the columns: \(zip(names, said).map { "\($0) \($1)" }.joined(separator: ", "))") { said == ["takes it", "takes it", "read", "says why not", "takes it"] }

        list.setStyle(before.style)
        if Settings.showsPreview != before.preview { browser.toggleSidePreview(nil) }
        window.setFrame(before.frame, display: true)
        looking.scriptedAnswer = { true }
        browser.stopKeepingTrack(nil)
        await check("(new files: no longer tracked)", quiet: true) { !looking.folders.contains { $0.root == base } }
        looking.scriptedAnswer = nil
    }
}
#endif
