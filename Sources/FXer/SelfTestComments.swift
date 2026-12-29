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
            list.selectForTest(model.items.first { $0.name == name }?.key ?? "")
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
        for root in [harbor, night] { Comments.shared.change(root) { comments in for comment in comments.all { comments.change(comment.id, to: "") } } }
        looking.scriptedAnswer = { true }
        for root in [night, harbor] {
            model.open(root)
            await check("(back in \(root == night ? "the worktree" : "the repository"))", quiet: true) { model.path == root && model.phase == .ready && model.kept?.root == root }
            browser.stopKeepingTrack(nil)
            await check("(no longer tracked)", quiet: true) { !looking.folders.contains { $0.root == root } }
        }
        looking.scriptedAnswer = nil
    }
}
#endif
