import AppKit
import FXCore

/// Comments on lines and what was said about them, kept until somebody settles them, also when FXer is closed meanwhile.
final class Comments {
    static let shared = Comments()
    static let didChange = Notification.Name("Comments.didChange")
    /// Whoever holds a half-written reply saves it now.
    static let finishWriting = Notification.Name("Comments.finishWriting")

    private var byRoot: [String: ReviewComments] = [:] { didSet { NotificationCenter.default.post(name: Self.didChange, object: nil) } }
    /// Nil in test runs, unless they bring their own.
    private var store: CommentStore?
    /// One after the other, or an older file could take the place of a newer one.
    private static let disk = DispatchQueue(label: "dev.btran.fxer.comments-on-disk", qos: .utility)

    private static func onDisk<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in disk.async { continuation.resume(returning: work()) } }
    }

    /// Reads what is there, after bringing over what an earlier FXer kept in the preferences.
    func open(_ store: CommentStore, old: Data? = Settings.oldComments, left: @escaping @Sendable (Data?) -> Void = { Settings.leaveOldComments($0) }) async {
        let (stayed, saved) = await Self.onDisk {
            let stayed = old.map { store.takeOver($0, left: left) } ?? [:]
            return (stayed, store.all())
        }
        self.store = store
        let early = byRoot
        byRoot = stayed.merging(saved) { $1 }
        // Written while the disk was still busy.
        for (root, comments) in early { change(root) { for comment in comments.all { $0.add(comment) } } }
    }

    /// The folders with comments on what is in them. What is about a branch or a merge request elsewhere is never among them, so that no agent gets it.
    var roots: [String] { byRoot.keys.filter { AwaySubject($0) == nil } }

    func of(_ root: String) -> ReviewComments { byRoot[root] ?? ReviewComments() }

    func change(_ root: String, _ work: (inout ReviewComments) -> Void) {
        let before = of(root)
        var comments = before
        work(&comments)
        if let branch = Repository.branch(in: root) { comments.note(branch, forAllBut: Set(before.all.map(\.id))) }
        guard comments != before else { return }
        if let store { Self.disk.async { [comments] in store.save(comments, on: root) } }
        byRoot[root] = comments.isEmpty ? nil : comments
        // The copies that belonged to those that are gone.
        Looking.shared.folders.first { $0.root == root }?.forget(asked: Set(before.listed.map(\.id)).subtracting(comments.all.map(\.id)))
    }

    /// Without words, a reply that still waits is taken back.
    func reply(to id: UUID, _ text: String, in root: String) {
        guard let comment = of(root).all.first(where: { $0.id == id }), comment.number != nil else { return }
        let asked = Looking.shared.folders.first { $0.root == root }?.look?.asked[id]
        change(root) { $0.reply(to: id, text, on: Repository.branch(in: root)) }
        guard !comment.isWaiting else { return }
        // It is about the lines as they are now.
        Task {
            let lines = await Looking.inBackground { Answer.linesNow(comment, asked, in: root) }
            if !lines.isEmpty { change(root) { $0.move(id, to: lines) } }
        }
    }

    // MARK: Those that go

    private var held: [ObjectIdentifier: UUID] = [:]

    /// On show there, or being answered, so it doesn't go under somebody's eyes.
    func hold(_ id: UUID?, by holder: AnyObject) { held[ObjectIdentifier(holder)] = id }

    /// Settled ones leave with all that was said, and with their copies. What changed for them doesn't come back as a change that nobody asked for.
    func settle(_ ids: Set<UUID>, in root: String) async {
        let kept = Looking.shared.folders.first { $0.root == root }, look = kept?.look, going = of(root).all.filter { ids.contains($0.id) }
        if let kept, look != nil {
            await kept.settle(await Looking.inBackground { Set(Answer.rows(going, look, in: root).filter { $0.answer?.state.coversFile == true }.map(\.path)) })
        }
        change(root) { $0.settle(ids) }
    }

    /// Once after the start, and then once a day.
    func tidyDaily() async {
        while !Task.isCancelled {
            await tidy()
            await Looking.shared.tidy()
            try? await Task.sleep(for: .seconds(24 * 3_600))
        }
    }

    /// Takes away what nobody spoke about for a long time, and what is about folders that are long gone.
    func tidy(now: Date = .now) async {
        for root in roots {
            let ids = of(root).expired(now).subtracting(held.values)
            guard !ids.isEmpty else { continue }
            await settle(ids, in: root)
            // Nobody leaves the answers here, which would end the round.
            if of(root).listed.isEmpty { Looking.shared.folders.first { $0.root == root }?.forget(asked: [], ends: true) }
        }
        for root in byRoot.keys where AwaySubject(root) != nil { change(root) { $0.remove($0.expired(now).subtracting(held.values)) } }
        guard let store else { return }
        for root in await Self.onDisk({ store.overdue(now: now) }) where Set(of(root).all.map(\.id)).isDisjoint(with: held.values) { change(root) { $0 = ReviewComments() } }
    }

    /// FXer quits: everything typed is saved, and everything saved is on the disk.
    func finish() {
        NotificationCenter.default.post(name: Self.finishWriting, object: nil)
        Self.disk.sync {}
    }

    #if DEBUG || FXER_TOOLS
    /// For the self-test, which has to leave everything as it was.
    func close() { finish(); store = nil }
    #endif

    /// Everything to say about the files in there, as one message.
    /// - Returns: whether they are given to an agent for the first time, too.
    func handOver(_ root: String) -> (comments: [ReviewComment], prompt: String, isNew: Bool)? {
        var given: (comments: [ReviewComment], isNew: Bool)?
        change(root) { given = $0.handOver() }
        return given.map { ($0.comments, ReviewComment.prompt($0.comments, in: root), $0.isNew) }
    }

    /// The bubble for what somebody says about a whole file.
    func edit(file path: String, in root: String, at place: NSRect, of view: NSView) {
        let there = of(root).all.first { $0.path == path && $0.isAboutFile }
        if let there, there.number != nil { return CommentEditor.reply(to: there, in: root, at: place, of: view) }
        CommentEditor.show(there, about: "The whole file", isAway: AwaySubject(root) != nil, at: place, of: view) { text, isQuestion in
            Self.shared.change(root) { comments in
                if let there { comments.change(there.id, to: text, isQuestion: isQuestion) } else if let new = ReviewComment(path: path, text: text, isQuestion: isQuestion) { comments.add(new) }
            }
        }
    }
}

/// A few words about some lines, in a bubble beside them. Clicking elsewhere keeps what was typed; only Escape and Delete don't.
final class CommentEditor: NSViewController, NSPopoverDelegate, NSTextFieldDelegate {
    private let field = NSTextField(wrappingLabelWithString: "")
    private let question = NSButton(checkboxWithTitle: "Just asking, change nothing", target: nil, action: nil)
    private let discarding = BarButton()
    private let isNew: Bool
    /// What a reply is about: the agent's last words, or else the person's.
    private let context: String?
    private let before: (text: String, isQuestion: Bool)
    /// Nil when nothing should change.
    private var answer: String?
    private var onEnd: ((String, Bool) -> Void)?
    /// Nil where the lines can't be discarded.
    private let onDiscard: (() -> Void)?
    private weak var popover: NSPopover?

    /// - Parameters:
    ///   - comment: the one to change, if there is one already.
    ///   - isAway: it isn't about files in the folder.
    ///   - discard: the title of the button that discards the lines instead, and what it does.
    ///   - onEnd: gets the words and whether they are only a question. Without words, the comment goes. Not called when nothing should change.
    static func show(_ comment: ReviewComment?, about lines: String, isAway: Bool = false, at rect: NSRect, of view: NSView, discard: (title: String, run: () -> Void)? = nil, onEnd: @escaping (String, Bool) -> Void) {
        guard let window = view.window, window.isVisible else { return }
        let editor = CommentEditor(comment, about: lines, discard: discard, onEnd: onEnd)
        // No agent gets it from here, so nothing would come of the tick.
        if isAway { (editor.question.isHidden, editor.field.placeholderString) = (true, "What do you want to say about it?") }
        editor.show(at: rect, of: view)
    }

    /// Where no card is on show that has a field for it. The first words stay as an agent got them.
    static func reply(to comment: ReviewComment, in root: String, at rect: NSRect, of view: NSView, discard: (title: String, run: () -> Void)? = nil) {
        guard let window = view.window, window.isVisible else { return }
        replying(to: comment, in: root, discard: discard).show(at: rect, of: view)
    }

    private static func replying(to comment: ReviewComment, in root: String, discard: (title: String, run: () -> Void)?) -> CommentEditor {
        let editor = CommentEditor(comment, about: "Reply to comment \(comment.number ?? 0)", replies: true, discard: discard) { text, _ in Comments.shared.reply(to: comment.id, text, in: root) }
        Comments.shared.hold(comment.id, by: editor)
        return editor
    }

    private func show(at rect: NSRect, of view: NSView) {
        let editor = self, popover = NSPopover()
        popover.contentViewController = editor
        popover.behavior = .transient
        popover.delegate = editor
        editor.popover = popover
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        editor.view.window?.makeFirstResponder(editor.field)
        editor.field.currentEditor()?.moveToEndOfDocument(nil)
    }

    private init(_ comment: ReviewComment?, about lines: String, replies: Bool = false, discard: (title: String, run: () -> Void)? = nil, onEnd: @escaping (String, Bool) -> Void) {
        let old = replies ? comment?.isWaiting == true ? comment?.reply : nil : comment?.text
        isNew = old == nil
        context = replies ? comment.map { $0.talk?.last { !$0.isMine }.map { "Your agent: " + $0.text } ?? "“\($0.text)”" } : nil
        before = (old ?? "", !replies && comment?.isQuestion == true)
        self.onEnd = onEnd
        onDiscard = discard?.run
        super.init(nibName: nil, bundle: nil)
        field.isEditable = true
        field.isSelectable = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.font = Theme.font(12.5)
        field.stringValue = before.text
        question.state = before.isQuestion ? .on : .off
        question.font = Theme.font(12)
        field.placeholderString = replies ? "What do you want to say?" : "What should your agent change here?"
        field.setAccessibilityLabel(replies ? lines : "Comment on \(lines)")
        field.delegate = self
        title = lines
        guard let discard else { return }
        discarding.set(discard.title, symbol: Theme.Icon.discard)
        discarding.surface = .filled
        discarding.toolTip = "Puts these lines back as they were. You can undo it"
        discarding.onClick = { [weak self] in self?.discardLines() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let heading = NSTextField(labelWithString: title ?? ""), hint = NSTextField(labelWithString: "↩ saves, ⌥↩ starts a new line")
        heading.font = Theme.font(12, .semibold)
        hint.font = Theme.font(11)
        hint.textColor = Theme.secondary
        hint.setContentCompressionResistancePriority(.init(300), for: .horizontal)
        let saving = NSButton(title: "Save", target: self, action: #selector(save)), leaving = NSButton(title: isNew ? "Cancel" : "Delete", target: self, action: #selector(leave))
        for button in [saving, leaving] { button.controlSize = .small }
        saving.bezelColor = Theme.accent
        let gap = NSView()
        gap.setContentHuggingPriority(.init(1), for: .horizontal)
        let foot = NSStackView(views: [hint, gap, leaving, saving])
        let space = NSView()
        space.setContentHuggingPriority(.init(1), for: .horizontal)
        // Away from Save, which is about the words.
        let head = NSStackView(views: onDiscard == nil ? [heading, space] : [heading, space, discarding])
        let said = NSTextField(wrappingLabelWithString: context ?? "")
        said.font = Theme.font(12)
        said.textColor = Theme.secondary
        said.maximumNumberOfLines = 4
        said.cell?.truncatesLastVisibleLine = true
        said.isSelectable = false
        said.toolTip = context
        said.widthAnchor.constraint(equalToConstant: 316).isActive = true
        let all = NSStackView(views: context == nil ? [head, field, question, foot] : [head, said, field, foot])
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 8
        all.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        NSLayoutConstraint.activate([
            all.widthAnchor.constraint(equalToConstant: 340), field.widthAnchor.constraint(equalToConstant: 316), foot.widthAnchor.constraint(equalToConstant: 316), head.widthAnchor.constraint(equalToConstant: 316),
            field.heightAnchor.constraint(greaterThanOrEqualToConstant: 56),
        ])
        view = all
    }

    private func end(_ answer: String?) {
        self.answer = answer
        isAnswered = true
        popover?.performClose(nil)
    }
    private var isAnswered = false

    /// A comment that was there already stays, and so does what became of it.
    private func discardLines() {
        end(nil)
        onDiscard?()
    }

    @objc private func save() { end(field.stringValue) }
    @objc private func leave() { end(isNew ? nil : "") }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): save()
        case #selector(NSResponder.cancelOperation(_:)): end(nil)
        default: return false
        }
        return true
    }

    func popoverDidClose(_ notification: Notification) {
        // Clicking elsewhere is no answer when nothing was typed or ticked: that would ask again, for one.
        let isTouched = field.stringValue != before.text || (question.state == .on) != before.isQuestion
        if let text = isAnswered ? answer : isTouched ? field.stringValue : nil { onEnd?(text, question.state == .on) }
        onEnd = nil
        Comments.shared.hold(nil, by: self)
    }

    #if DEBUG || FXER_TOOLS
    /// The bubble without its popover, for a picture: only a window on the screen can show that.
    static func windowForPicture(about lines: String, discard: String) -> NSWindow {
        let window = NSWindow(contentViewController: CommentEditor(nil, about: lines, discard: (discard, {})) { _, _ in })
        window.isReleasedWhenClosed = false
        window.layoutIfNeeded()
        return window
    }

    static func replyForTest(_ comment: ReviewComment, typing text: String, in root: String) {
        let editor = replying(to: comment, in: root, discard: nil)
        editor.field.stringValue = text
        editor.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
    }

    /// What is said when the bubble closes, which a hidden window can't show. Nil when nothing should change.
    static func forTest(_ comment: ReviewComment, typing text: String? = nil, saves: Bool) -> String? {
        var said: String?
        let editor = CommentEditor(comment, about: "Line") { words, _ in said = words }
        if let text { editor.field.stringValue = text }
        if saves { editor.save() }
        editor.popoverDidClose(Notification(name: NSPopover.didCloseNotification))
        return said
    }
    #endif
}
