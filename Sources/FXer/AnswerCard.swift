import AppKit
import FXCore

/// Words for what became of a comment. None of them says that it is right.
extension Answer {
    private var isAnswered: Bool { comment.said != nil }

    var word: String {
        switch state {
        case .same: comment.reply != nil ? isAnswered ? "Answered" : "Not changed" : comment.isQuestion ? isAnswered ? "Answered" : "Question" : "Not changed"
        case .changed: "Changed"
        case .nearby: "Changed nearby"
        case .deleted: "Deleted"
        case .back: "Back"
        case .unknown, .unclear: "Can’t tell"
        case .waiting: "Waiting"
        }
    }

    var colour: NSColor {
        switch state {
        case .same: word == "Answered" ? Theme.green : word == "Question" ? Theme.secondary : Theme.orange
        case .unknown, .unclear, .waiting: Theme.secondary
        default: comment.isOnlyAsking ? Theme.orange : Theme.green
        }
    }

    /// As the agent has it, and says it in its answer.
    var number: String { comment.number.map { "\($0). " } ?? "" }

    /// In a sentence.
    var story: String {
        let theirs = comment.reply == nil ? "comment" : "reply"
        if state == .waiting { return "Your agent gets your reply when it goes through your comments." }
        if state == .unknown { return "FXer has no copy from when your agent got this \(theirs), so it can’t compare." }
        if state == .unclear { return "The file changed since your agent got your \(theirs), but FXer can’t tell whether \(comment.first == comment.last ? "this line" : "these lines") did." }
        let what = comment.isAboutFile ? "This file" : comment.first == comment.last ? "This line" : "These lines"
        let fact = switch state {
        case .same: comment.isAboutRemoved ? "\(what) did not come back" : "\(what) did not change"
        case .changed: "\(what) changed"
        case .nearby: "\(what) did not change, but something right beside did"
        case .deleted: "The file was deleted"
        case .back: comment.isAboutRemoved ? "\(what) came back" : "The file is there again"
        case .unknown, .unclear, .waiting: ""
        }
        let since = fact + " since your agent got your \(comment.reply == nil ? "comments" : "reply")."
        guard comment.isOnlyAsking else { return since }
        return since + (state != .same ? " You only asked a question." : isAnswered ? "" : " Your agent’s answer is where you asked it.")
    }

    /// Only in its last days.
    var farewell: String? { comment.goesSoon().map { "Goes \($0 <= .now ? "today" : "on " + $0.formatted(.dateTime.month(.wide).day())), because nothing was said for a while." } }
}

/// Above the file: what somebody wrote, what was said about it since, what became of it by the files alone, and the ways to go on.
///
/// A reply is written right here. Whoever does something else beside it goes on later. With another row, another window or without the preview, what was typed is saved.
final class AnswerCard: NSView {
    let words = NSTextField(wrappingLabelWithString: ""), story = NSTextField(wrappingLabelWithString: "")
    let earlier = NSButton(), talk = ConversationView(), field = ReplyField()
    let settled = BarButton(), answer = BarButton(), keep = BarButton()
    let save = BarButton(), cancel = BarButton(), takeBack = BarButton()
    private let hint = YieldingLabel(labelWithString: "")
    private let all = NSStackView(), line = LineView()
    private var folded: NSLayoutConstraint!
    private var shown: (answer: Answer, root: String)?
    private var isOpen = false
    private(set) var isWriting = false
    /// The keyboard was in the field, and goes back to where it is usually.
    var onLeave: (() -> Void)?

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        words.font = Theme.font(13)
        words.textColor = Theme.text
        words.maximumNumberOfLines = 5
        story.font = Theme.font(11.5)
        story.textColor = Theme.secondary
        story.maximumNumberOfLines = 3
        for label in [words, story] {
            label.isSelectable = false
            label.cell?.truncatesLastVisibleLine = true
            label.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        }
        hint.font = Theme.font(11)
        hint.textColor = Theme.secondary
        hint.lineBreakMode = .byTruncatingTail
        hint.setContentCompressionResistancePriority(.init(190), for: .horizontal)
        earlier.isBordered = false
        earlier.imagePosition = .imageLeading
        earlier.imageHugsTitle = true
        earlier.target = self
        earlier.action = #selector(fold)
        earlier.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        settled.surface = .filled
        settled.set("Settled")
        settled.toolTip = "Fine now. The comment and what was said about it leave the list (⌃⌘M)"
        settled.onClick = { NSApp.sendAction(#selector(ReviewActions.settleComments), to: nil, from: nil) }
        answer.surface = .outlined
        answer.onClick = { [weak self] in self?.write() }
        keep.surface = .outlined
        keep.set("Keep")
        keep.toolTip = "Keep this comment for another 30 days"
        keep.onClick = { [weak self] in if let shown = self?.shown { Comments.shared.change(shown.root) { $0.keep(shown.answer.comment.id) } } }
        save.surface = .accent
        save.set("Save")
        save.toolTip = "Your agent gets it when it goes through your comments (↩)"
        save.onClick = { [weak self] in self?.finish(saves: true) }
        cancel.surface = .outlined
        cancel.set("Cancel")
        cancel.toolTip = "Leave it as it was (esc)"
        cancel.onClick = { [weak self] in self?.finish(saves: false) }
        takeBack.surface = .outlined
        takeBack.set("Delete Reply")
        takeBack.toolTip = "The comment is then as it was before your reply"
        takeBack.onClick = { [weak self] in self?.field.words = ""; self?.finish(saves: true) }
        field.onSave = { [weak self] in self?.finish(saves: true) }
        field.onCancel = { [weak self] in self?.finish(saves: false) }
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        for button in [settled, answer, keep, save, cancel, takeBack] { button.setContentCompressionResistancePriority(.init(250), for: .horizontal) }
        let buttons = NSStackView(views: [settled, answer, keep, save, cancel, takeBack, gap, hint])
        buttons.spacing = 8
        all.setViews([words, earlier, talk, story, field, buttons], in: .top)
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 6
        // Else nothing says that the room below the buttons belongs to the code, and now and then a card kept an empty strip there.
        all.setHuggingPriority(.init(600), for: .vertical)
        for view in [all, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        folded = heightAnchor.constraint(equalToConstant: 0)
        let end = all.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), bottom = bottomAnchor.constraint(equalTo: all.bottomAnchor, constant: 11)
        // Neither may hold on to its place while there is no card, or while the preview is folded away.
        for constraint in [end, bottom] { constraint.priority = .init(900) }
        for view in [words, talk, story, field, buttons] { view.widthAnchor.constraint(equalTo: all.widthAnchor).isActive = true }
        NSLayoutConstraint.activate([
            folded, all.topAnchor.constraint(equalTo: topAnchor, constant: 11), all.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), end, bottom,
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(putDown), name: Comments.finishWriting, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowLeft), name: NSWindow.didResignKeyNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter root: the folder that is reviewed.
    func show(_ answer: Answer?, in root: String?) {
        let new = answer.flatMap { answer in root.map { (answer: answer, root: $0) } }
        if new?.answer.comment.id != shown?.answer.comment.id || new?.root != shown?.root {
            putDown()
            isOpen = false
        }
        shown = new
        Comments.shared.hold(new?.answer.comment.id, by: self)
        isHidden = new == nil
        folded.isActive = new == nil
        update()
    }

    /// Whether a reply to this one can be written here.
    func shows(_ id: UUID) -> Bool { shown?.answer.comment.id == id && !isHiddenOrHasHiddenAncestor }

    private func update() {
        guard let answer = shown?.answer else { return }
        let comment = answer.comment, before = comment.earlier
        words.stringValue = answer.number + "“\(comment.text)”"
        words.toolTip = comment.text
        earlier.isHidden = before.isEmpty
        let count = before.count == 1 ? "1 earlier message" : "\(before.count.formatted()) earlier messages"
        earlier.attributedTitle = NSAttributedString(string: " " + count, attributes: [.font: Theme.font(12), .foregroundColor: Theme.secondary])
        earlier.image = NSImage(systemSymbolName: isOpen ? Theme.Icon.openMessages : Theme.Icon.foldedMessages, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 7.5, weight: .bold))
        earlier.contentTintColor = Theme.secondary
        earlier.toolTip = isOpen ? "Hide what was said before" : "Show what was said before"
        earlier.setAccessibilityLabel(count)
        earlier.setAccessibilityExpanded(isOpen)
        // While somebody changes a reply, it is in the field.
        let newest = (comment.talk ?? []).dropFirst(before.count).filter { !(isWriting && comment.isWaiting && $0.isMine) }
        talk.show(isOpen ? before : [], newest)
        talk.isHidden = !isOpen && newest.isEmpty
        let farewell = answer.farewell
        story.stringValue = [answer.story, farewell].compactMap(\.self).joined(separator: " ")
        story.isHidden = isWriting
        self.answer.set(comment.isWaiting ? "Edit Reply…" : "Reply…")
        self.answer.toolTip = comment.isWaiting ? "Change your reply, or delete it (⌃⌘R)" : "Not right yet, or a question. Your agent gets the whole conversation (⌃⌘R)"
        field.isHidden = !isWriting
        for button in [settled, self.answer] { button.isHidden = isWriting }
        for button in [save, cancel] { button.isHidden = !isWriting }
        keep.isHidden = isWriting || farewell == nil
        takeBack.isHidden = !isWriting || !comment.isWaiting
        hint.isHidden = !isWriting || comment.isWaiting
        hint.stringValue = "⌥↩ starts a new line"
    }

    @objc private func fold() {
        isOpen.toggle()
        talk.wantsLayer = true
        Motion.fadeText(of: talk)
        update()
    }

    // MARK: Writing

    /// Opens the field, or goes back to it.
    func write() {
        guard let comment = shown?.answer.comment else { return }
        if !isWriting {
            isWriting = true
            field.words = comment.isWaiting ? comment.reply ?? "" : ""
            update()
            window?.recalculateKeyViewLoop()
        }
        // The panel that Space opens leaves the keyboard to the list until somebody types in it.
        if window?.isKeyWindow == false, window is NSPanel { window?.makeKey() }
        window?.makeFirstResponder(field)
        field.currentEditor()?.moveToEndOfDocument(nil)
    }

    private func finish(saves: Bool) {
        guard isWriting, let shown else { return }
        let text = field.words, hadKeyboard = field.currentEditor() != nil
        isWriting = false
        if hadKeyboard { onLeave?() }
        if saves { Comments.shared.reply(to: shown.answer.comment.id, text, in: shown.root) }
        update()
        window?.recalculateKeyViewLoop()
    }

    /// Whoever turns to something else hasn't said that the words should go, and without words, nothing should change.
    @objc private func putDown() {
        guard isWriting else { return }
        finish(saves: !field.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @objc private func windowLeft(_ notification: Notification) { if notification.object as? NSWindow === window { putDown() } }

    /// The preview was folded away.
    override func viewDidHide() { super.viewDidHide(); putDown() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.page.setFill()
        bounds.fill()
    }
}
