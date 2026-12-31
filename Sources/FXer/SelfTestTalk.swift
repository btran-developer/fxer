#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Conversations below a comment: folding, writing a reply in the card, what an answer can show, and when all of it goes.
extension SelfTest {
    /// For pictures: more was said about the second comment. Waits after handing it over, so that somebody can change the file.
    static func talk(_ kind: String, in folder: String, waiting seconds: Double) async {
        guard let id = Comments.shared.of(folder).all.first(where: { $0.number == 2 })?.id else { return }
        func reply(_ text: String) { Comments.shared.change(folder) { $0.reply(to: id, text) } }
        func say(_ text: String) { Comments.shared.change(folder) { $0.say(text, about: 2) } }
        func give() async {
            guard let given = Comments.shared.handOver(folder) else { return }
            _ = await Looking.shared.folder(around: folder)?.beginRound(given.comments)
        }
        if kind == "waiting" { return reply("And if somebody turns the settings off? Then it should ask the harbour master.") }
        if kind == "code" {
            reply("Which cases does it cover now? Show me the part that matters.")
            await give()
            say("""
                It covers **three cases**, in this order:

                1. The harbour has a range of its own: that one.
                2. Its settings are off: the range of the last week.
                3. Neither: `USUAL_RANGE`, as before.

                ```ts
                export function rangeOf(harbour: Harbour, week: Measured[] = []): number {
                  if (harbour.settings.isOn) return harbour.range ?? USUAL_RANGE
                  return week.length > 0 ? highest(week) - lowest(week) : USUAL_RANGE // metres
                }
                ```

                - The caller stays as it is
                - A boat without a draught is still turned away
                """)
        } else if kind == "long" {
            for turn in 1...5 {
                reply("Round \(turn): I still see the old number in one place. Can you look at the other callers as well, and tell me which of them you changed?")
                await give()
                say("I went through all callers again. The one in the calendar had a copy of the number, so I took that out and pass the harbour’s own range along. The one on the map only shows what it gets, so nothing changed there. The report for the harbour master asks for both, the usual range and the measured one, and prints them beside each other, which is what the page on tides says as well. (\(turn))")
            }
        } else {
            reply("Not only from the settings, please. What if they are turned off?")
            await give()
            say("Then it takes the highest and lowest of the last week.")
            reply("Good. Say that in a comment above the function, too.")
            await give()
            print("again")
            fflush(stdout)
            try? await Task.sleep(for: .seconds(seconds))
            say("Done: two lines above `rangeOf` say where the range comes from, and what happens without one.")
        }
    }

    private nonisolated final class Closings: @unchecked Sendable { var count = 0 }

    static func talking(_ browser: BrowserWindowController, _ base: String) async {
        guard let window = browser.window else { return }
        let files = FileManager.default, model = browser.model, list = browser.list, looking = Looking.shared, comments = Comments.shared, side = browser.sidePreview, card = side.answerCard
        let before = (style: list.style, preview: Settings.showsPreview, frame: window.frame), day: TimeInterval = 24 * 3_600
        let lines = (1...40).map { "line \($0)\n" }.joined()
        func write(_ name: String, _ text: String) { files.createFile(atPath: base + "/" + name, contents: Data(text.utf8)) }
        func comment(_ number: Int) -> ReviewComment? { comments.of(base).all.first { $0.number == number } }
        func word(_ number: Int) -> String? { model.items.compactMap(\.change?.answer).first { $0.comment.number == number }?.word }
        func say(_ text: String, _ number: Int = 1) { comments.change(base) { $0.say(text, about: number) } }
        func choose(_ number: Int) async {
            await pick(browser, "comment \(number)") { $0.items.first { $0.change?.answer?.comment.number == number } }
            await check("(talk: comment \(number) is on show)", quiet: true) { !card.isHiddenOrHasHiddenAncestor && card.words.stringValue.hasPrefix("\(number). ") }
        }
        var editor: NSTextView? { card.field.currentEditor() as? NSTextView }
        func type(_ text: String) { editor?.insertText(text, replacementRange: editor?.selectedRange() ?? NSRange()) }
        func writing() -> Bool { card.isWriting && editor != nil && !card.field.isHidden && !card.save.isHidden && card.settled.isHidden && card.answer.isHidden }
        func atRest() -> Bool { !card.isWriting && editor == nil && card.field.isHidden && card.save.isHidden && !card.settled.isHidden && !card.answer.isHidden }

        try? files.createDirectory(atPath: base, withIntermediateDirectories: true)
        write("a.txt", lines)
        write("b.txt", lines)
        write("c.txt", lines)
        list.setStyle(.list)
        window.setFrame(NSRect(x: before.frame.minX, y: before.frame.minY, width: 1200, height: 700), display: true)
        if !Settings.showsPreview { browser.toggleSidePreview(nil) }
        model.open(base)
        await check("(talk: a folder)", quiet: true) { model.path == base && model.phase == .ready }
        _ = await looking.keep(base)
        for (name, text) in [("a.txt", "Use the other word."), ("b.txt", "And here?"), ("c.txt", "Leave this.")] {
            if let new = ReviewComment(path: name, lines: [.init(old: nil, new: 3, text: "line 3")], text: text) { comments.change(base) { $0.add(new) } }
        }
        browser.toggleLooked(nil)
        await check("(talk: the changes)", quiet: true) { model.changes != nil && model.kept?.look != nil }
        browser.copyComments(nil)
        await check("(talk: three comments, given)", quiet: true) { comments.of(base).listed.count == 3 && model.kept?.look?.asked.count == 3 }
        write("a.txt", lines.replacing("line 3\n", with: "row 3\n"))
        model.showChanges(.answers)
        await check("(talk: the answers)", quiet: true) { model.changes?.scope == .answers && word(1) == "Changed" && word(2) == "Not changed" }

        // A reply in the card.
        await choose(1)
        await check("without anything said there is nothing to unfold") { atRest() && card.earlier.isHidden && card.talk.isHidden && card.answer.title == "Reply…" && card.keep.isHidden }
        await press("r", [.command, .control], queued: true)
        await check("Ctrl-Cmd-R opens a field in the card, with the keyboard") { writing() }
        type("Not that one, the oter word.")
        editor?.setSelectedRange(NSRange(location: 17, length: 0))
        say("Used the other word.")
        write("new.txt", "x")
        await check("(talk: news)", quiet: true) { card.talk.spoken == ["Your agent: Used the other word."] && model.items.contains { $0.name == "new.txt" } }
        await check("an answer and other news leave the words and the place in them alone") { writing() && editor?.string == "Not that one, the oter word." && editor?.selectedRange() == NSRange(location: 17, length: 0) }
        await press("\r")
        await check("Return saves it, and the list has the keyboard again") { atRest() && comment(1)?.reply == "Not that one, the oter word." && comment(1)?.isWaiting == true && window.firstResponder === list.keyboardView }
        await check("it waits for the agent, and says so") { word(1) == "Waiting" && card.answer.title == "Edit Reply…" && card.story.stringValue == "Your agent gets your reply when it goes through your comments." && list.changesBar.comments.title == "Copy 1 Comment" }
        await press("r", [.command, .control], queued: true)
        await check("the same keys change it") { writing() && editor?.string == "Not that one, the oter word." && !card.takeBack.isHidden }
        type(" Or not.")
        await press("\u{1b}")
        await check("Escape leaves it as it was") { atRest() && comment(1)?.reply == "Not that one, the oter word." && window.firstResponder === list.keyboardView }
        click(card.answer)
        await check("(talk: by a click)", quiet: true) { writing() }
        editor?.selectAll(nil)
        type("Not that one, the other word.")
        await choose(2)
        await check("another row saves it with the comment it was written for") { atRest() && comment(1)?.reply == "Not that one, the other word." && comment(2)?.reply == nil }
        click(card.answer)
        await check("(talk: the second)", quiet: true) { writing() && card.takeBack.isHidden }
        await choose(1)
        await check("a field without words changes nothing") { atRest() && comment(2)?.reply == nil && comment(2)?.isWaiting == false }
        click(card.answer)
        await check("(talk: to delete it)", quiet: true) { writing() }
        click(card.takeBack)
        await check("Delete Reply brings back what was there before") { atRest() && word(1) == "Changed" && comment(1)?.reply == nil && card.talk.spoken == ["Your agent: Used the other word."] }
        // The focused layout, with a reply half written.
        if let clip = side.code.text.enclosingScrollView?.contentView {
            window.layoutIfNeeded()
            clip.scroll(to: NSPoint(x: 0, y: 90))
            let place = side.code.text.place
            await press("r", [.command, .control], queued: true)
            await check("(talk: a reply before the focused layout)", quiet: true) { writing() }
            type("Half of it")
            window.layoutIfNeeded()
            let before = side.code.text.place
            browser.toggleFocus(nil)
            await check("into the focused layout, the words and the place in the code stay") { browser.sides.isFocused && card.isWriting && card.field.words == "Half of it" && side.code.text.place == before }
            await press("r", [.command, .control], queued: true)
            await check("and the reply goes on") { writing() && editor?.string == "Half of it" }
            await press("\u{1b}")
            await check("Escape there ends only the reply") { atRest() && browser.sides.isFocused && model.changes?.scope == .answers && comment(1)?.reply == nil }
            await press("r", [.command, .control], queued: true)
            await check("(talk: once more in there)", quiet: true) { writing() }
            type("Half of it")
            browser.toggleFocus(nil)
            await check("and out of it they stay as well") { !browser.sides.isFocused && card.isWriting && card.field.words == "Half of it" && side.code.text.place == before }
            await press("r", [.command, .control], queued: true)
            // The keys above wait in the queue, and Escape doesn't: without this it comes first, to the list, and ends the list of changes.
            await check("(talk: the reply goes on out of it)", quiet: true) { writing() }
            await press("\u{1b}")
            await check("(talk: at rest again)", quiet: true) { atRest() && place != nil }
        }
        // The preview that Space opens is a panel, which Space and Escape close. Not while somebody writes in it. In a hidden window it isn't opened, only given the keys.
        let panel = browser.previewPanel, there = panel.preview.answerCard, closings = Closings()
        let watch = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel, queue: nil) { _ in closings.count += 1 }
        func key(_ letters: String, _ code: UInt16) {
            if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: letters, charactersIgnoringModifiers: letters, isARepeat: false, keyCode: code) { panel.sendEvent(event) }
        }
        // On the screen it is: of a panel that was open before and isn't now, macOS doesn't say that it closes.
        if !isHidden { panel.show(over: window) }
        panel.preview.show(list.selectedItems.first, in: nil, reviewed: base)
        await check("the preview that Space opens has the conversation, too") { !there.isHidden && there.words.stringValue == card.words.stringValue && !there.answer.isHidden }
        there.write()
        await check("(talk: a reply in the panel)", quiet: true) { there.isWriting && (panel.firstResponder as? NSTextView)?.isFieldEditor == true }
        key(" ", 49)
        key("\u{1b}", 53)
        await check("while somebody writes, Space and Escape don’t close it") { closings.count == 0 }
        (panel.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        await check("Escape ends the reply there") { !there.isWriting && comment(1)?.reply == nil && (panel.firstResponder as? NSTextView)?.isFieldEditor != true }
        key(" ", 49)
        await check("and then Space closes it") { closings.count == 1 }
        NotificationCenter.default.removeObserver(watch)
        panel.preview.show(nil, in: nil)
        // The preview goes away under it.
        await press("r", [.command, .control], queued: true)
        await check("(talk: once more)", quiet: true) { writing() }
        type("Not that one, the other word.")
        window.makeFirstResponder(list.keyboardView)
        await check("clicking elsewhere leaves the field as it is") { card.isWriting && card.field.words == "Not that one, the other word." }
        browser.toggleSidePreview(nil)
        await check("closing the preview saves it") { !card.isWriting && comment(1)?.reply == "Not that one, the other word." }
        if let one = comment(1) {
            CommentEditor.replyForTest(one, typing: "In a bubble.", in: base)
            await check("without a preview, a bubble does the same") { comment(1)?.reply == "In a bubble." && comment(1)?.text == "Use the other word." }
        }
        if let one = comment(1) { CommentEditor.replyForTest(one, typing: "Not that one, the other word.", in: base) }
        browser.toggleSidePreview(nil)
        await choose(1)

        // The next round.
        browser.copyComments(nil)
        await check("the agent gets the whole conversation, with the number it had") {
            let text = FileClipboard.shared.pasteboard.string(forType: .string) ?? ""
            return text.contains("1. a.txt, line 3") && text.contains("Use the other word.") && text.contains("Used the other word.") && text.contains("Not that one, the other word.") && !text.contains("And here?")
        }
        await check("and now it is compared with how the file was then") { word(1) == "Not changed" && card.story.stringValue.hasSuffix("since your agent got your reply.") }
        say("Now it is the other one.")
        await check("what was said before folds away") { word(1) == "Answered" && !card.earlier.isHidden && card.earlier.title == " 1 earlier message" && card.talk.spoken == ["You: Not that one, the other word.", "Your agent: Now it is the other one."] }
        click(card.earlier)
        await check("a click unfolds it") { card.talk.spoken.count == 3 && card.talk.spoken.first == "Your agent: Used the other word." && card.earlier.isAccessibilityExpanded() }
        await choose(2)
        await choose(1)
        await check("and another comment folds it again") { card.talk.spoken.count == 2 && !card.earlier.isAccessibilityExpanded() }

        // What an answer can show.
        let width = side.frame.width, height = window.frame.height
        func fits() -> Bool {
            window.layoutIfNeeded()
            let code = side.code.convert(side.code.bounds, to: side)
            return side.frame.width == width && window.frame.height == height && abs(card.settled.convert(card.settled.bounds, to: card).minY - 11) < 1 && card.talk.frame.height <= ConversationView.most.open + ConversationView.slack && code.height > 150
        }
        func all(_ view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + all($0) } }
        func boxes() -> [ConversationView.CodeBox] { all(card.talk).compactMap { $0 as? ConversationView.CodeBox } }
        func labels() -> [NSTextField] { all(card.talk).compactMap { $0 as? NSTextField } }
        let code = "func a() {\n\n    if b { return \"\(String(repeating: "c", count: 200))\" }\n}"
        say("**Three** things:\n\n- one\n- `two`\n\n```swift\n\(code)\n```\n\nDone.")
        await check("a list, and code in a box of its own that scrolls sideways") {
            guard fits(), let box = boxes().first, boxes().count == 1, let document = box.scroll.documentView else { return false }
            return document.frame.width > box.frame.width && labels().contains { $0.stringValue == code } && labels().contains { $0.stringValue.contains("Three things:\n\n\t•\tone\n\t•\ttwo") } && box.frame.height < 100
        }
        /// Whether the ground is painted there, in points from the upper left.
        func isPainted(_ picture: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> Bool {
            let scale = CGFloat(picture.pixelsWide) / picture.size.width
            return (picture.colorAt(x: Int(x * scale), y: Int(y * scale))?.alphaComponent ?? 0) > 0.5
        }
        for place in ["at the beginning", "in the middle", "at the end"] {
            await check("a block of code has four round corners, \(place)") {
                guard let box = boxes().first, let document = box.scroll.documentView, let picture = box.bitmapImageRepForCachingDisplay(in: box.bounds) else { return false }
                let far = document.frame.width - box.scroll.contentView.bounds.width, width = box.bounds.width, height = box.bounds.height
                box.scroll.contentView.scroll(to: NSPoint(x: place == "at the beginning" ? 0 : place == "at the end" ? far : far / 2, y: 0))
                box.scroll.reflectScrolledClipView(box.scroll.contentView)
                box.cacheDisplay(in: box.bounds, to: picture)
                let corners = [(0.5, 0.5), (width - 1, 0.5), (0.5, height - 1), (width - 1, height - 1)] as [(CGFloat, CGFloat)]
                let hasFades = (box.scroll.strength(at: .minX) == 1) == (place != "at the beginning") && (box.scroll.strength(at: .maxX) == 1) == (place != "at the end")
                return far > 60 && hasFades && corners.allSatisfy { !isPainted(picture, $0.0, $0.1) } && isPainted(picture, 1, height / 2) && isPainted(picture, width - 2, height / 2)
            }
        }
        // Every height around the limit.
        var wrong: [String] = [], whole = 0, scrolling = 0
        for count in 6...24 {
            say(String(repeating: "- a\n", count: count) + "end")
            await check("(talk: \(count) lines)", quiet: true) { card.talk.spoken.last?.hasSuffix(String(repeating: "- a\n", count: count) + "end") == true }
            window.layoutIfNeeded()
            let scroll = card.talk.scroll, page = scroll.documentView?.frame.height ?? 0, hidden = page - scroll.contentView.bounds.height
            if hidden <= 0.5 { whole += 1 } else { scrolling += 1 }
            let isRight = hidden <= 0.5 ? scroll.strength(at: .maxY) == 0 : hidden > ConversationView.slack && scroll.strength(at: .maxY) == 1
            if !isRight || (page <= ConversationView.most.usual + ConversationView.slack) != (hidden <= 0.5) { wrong.append("\(count) lines: \(Int(hidden)) of \(Int(page)) hidden") }
        }
        await check("an answer shows whole, or more than two lines of it are hidden, with a full fade \(wrong)") { wrong.isEmpty && whole > 3 && scrolling > 3 }
        say("[a link](https://example.com) ![a picture](https://example.com/a.png) <b onclick=\"x()\">HTML</b> <script>x</script>\n# Title\n| a | b |")
        await check("links, pictures and HTML stay words that do nothing") {
            fits() && boxes().isEmpty && labels().contains { $0.stringValue.contains("[a link](https://example.com) ![a picture](https://example.com/a.png) <b onclick=\"x()\">HTML</b>") && $0.stringValue.contains("# Title\n| a | b |") }
                && labels().allSatisfy { !$0.isSelectable && !$0.attributedStringValue.containsAttachments && $0.attributedStringValue.attribute(.link, at: 0, effectiveRange: nil) == nil }
        }
        for (what, text) in [("one word of 2,000 letters", String(repeating: "W", count: 2_000)), ("2,000 marks", String(repeating: "*`", count: 1_000)), ("a list of 600 lines", String(repeating: "- a\n", count: 500)), ("code without an end", "```\n" + String(repeating: "W", count: 1_990))] {
            say(text)
            await check("\(what): the card keeps its place, and the code stays in view") { card.talk.spoken.last?.contains(text.prefix(20)) == true && fits() }
        }
        say("Now it is the other one.")
        await check("(talk: a short one again)", quiet: true) { fits() && card.talk.frame.height < 80 }

        // When they go.
        comments.change(base) { $0.keep(comment(1)?.id ?? UUID(), at: .now - 25 * day) }
        await check("in its last week it says when it goes, with a way to keep it") { card.story.stringValue.contains("Goes on ") && card.story.stringValue.hasSuffix("because nothing was said for a while.") && !card.keep.isHidden && fits() }
        click(card.keep)
        await check("Keep begins the thirty days anew") { card.keep.isHidden && !card.story.stringValue.contains("Goes") && (comment(1)?.goes ?? .now) > .now + 29 * day }
        for number in 1...3 { comments.change(base) { $0.keep(comment(number)?.id ?? UUID(), at: .now - (number == 3 ? 29 : 31) * day) } }
        await comments.tidy()
        await check("one that is on show doesn't go, one after 31 days does, and one after 29 stays") { comment(1) != nil && comment(2) == nil && comment(3) != nil }
        await choose(3)
        await comments.tidy()
        await check("the next look takes it") { comment(1) == nil && comments.of(base).all.count == 1 && model.kept?.look?.asked.count == 1 }
        await check("and no file of anybody's changes") { files.contents(atPath: base + "/a.txt") == Data(lines.replacing("line 3\n", with: "row 3\n").utf8) && files.contents(atPath: base + "/b.txt") == Data(lines.utf8) }

        // Settle All.
        for name in ["a.txt", "b.txt"] { if let new = ReviewComment(path: name, text: "About \(name)") { comments.change(base) { $0.add(new) } } }
        browser.copyComments(nil)
        await check("(talk: three again)", quiet: true) { comments.of(base).listed.count == 3 }
        let first = comments.of(base).all.first { $0.path == "a.txt" }?.number ?? 0, second = comments.of(base).all.first { $0.path == "b.txt" }?.number ?? 0
        say("Done.", first)
        await check("with one answer there is no Settle All, and the command says why") { word(first) != nil && list.changesBar.settle.isHidden && browser.obstacle(to: #selector(BrowserWindowController.settleAllAnswered)) == "Fewer than two are answered" }
        say("Done.", second)
        await check("with two there is") { !list.changesBar.settle.isHidden && browser.obstacle(to: #selector(BrowserWindowController.settleAllAnswered)) == nil }
        looking.scriptedAnswer = { false }
        browser.settleAllAnswered(nil)
        try? await Task.sleep(for: .milliseconds(200))
        await check("it asks first") { comments.of(base).listed.count == 3 }
        looking.scriptedAnswer = { true }
        browser.settleAllAnswered(nil)
        await check("and then only those without an answer stay") { comments.of(base).all.map(\.path) == ["c.txt"] && list.changesBar.settle.isHidden }

        // On the disk, and from where 0.13.0 kept them.
        let support = base + "-support", place = support + "/Comments"
        final class Left: @unchecked Sendable { nonisolated(unsafe) var data: Data? = Data() }
        let left = Left(), store = CommentStore(in: support)
        func kept() -> [String] { ((try? files.contentsOfDirectory(atPath: place)) ?? []).filter { $0.hasSuffix(".json") } }
        await comments.open(store, old: try? JSONEncoder().encode(["/nowhere/one": comments.of(base), "/nowhere/two": comments.of(base)])) { left.data = $0 }
        await check("old comments move into files of their own, and leave the preferences") { left.data == nil && kept().count == 3 && comments.roots.contains("/nowhere/one") && store.all()[base] == comments.of(base) }
        for root in ["/nowhere/one", "/nowhere/two"] { await comments.settle(Set(comments.of(root).all.map(\.id)), in: root) }
        await comments.tidy()
        await check("settled ones leave no file") { kept().count == 1 }
        await choose(3)
        await press("r", [.command, .control], queued: true)
        await check("(talk: a last one)", quiet: true) { writing() }
        type("Typed, and FXer quits.")
        comments.finish()
        await check("quitting saves what was typed") { store.all()[base]?.all.first?.reply == "Typed, and FXer quits." }
        await comments.settle(Set(comments.of(base).all.map(\.id)), in: base)
        comments.close()
        await check("and the last one takes the file along") { kept().isEmpty && comments.of(base).isEmpty }

        // A tracked folder that is gone.
        let lost = base + "-lost"
        try? files.createDirectory(atPath: lost, withIntermediateDirectories: true)
        files.createFile(atPath: lost + "/a.txt", contents: Data("a".utf8))
        _ = await looking.keep(lost)
        await looking.tidy()
        try? files.moveItem(atPath: lost, toPath: lost + "-elsewhere")
        await looking.tidy()
        await check("a tracked folder that is gone says when its copies go") { (looking.folders.first { $0.root == lost }?.entry?.goes ?? .now) > .now + 29 * day && looking.folders.first { $0.root == base }?.entry?.goes == nil }
        await looking.tidy(now: .now + 29 * day)
        await check("after 29 days they are there") { looking.folders.contains { $0.root == lost } }
        await looking.tidy(now: .now + 31 * day)
        await check("after 31 they aren’t, and other folders stay tracked") { !looking.folders.contains { $0.root == lost } && looking.folders.contains { $0.root == base } && looking.store?.all().contains { $0.root == lost } == false }

        model.endChanges()
        browser.stopKeepingTrack(nil)
        await check("(talk: no longer tracked)", quiet: true) { !looking.folders.contains { $0.root == base } }
        looking.scriptedAnswer = nil
        list.setStyle(before.style)
        if Settings.showsPreview != before.preview { browser.toggleSidePreview(nil) }
        window.setFrame(before.frame, display: true)
    }
}
#endif
