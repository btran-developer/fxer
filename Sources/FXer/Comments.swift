import AppKit
import FXCore

/// Comments on lines, kept until an agent gets them, also when FXer is closed meanwhile.
final class Comments {
    static let shared = Comments()
    static let didChange = Notification.Name("Comments.didChange")

    private var byRoot = Settings.comments {
        didSet {
            Settings.comments = byRoot
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    /// The folders with comments on what is in them.
    var roots: [String] { Array(byRoot.keys) }

    func of(_ root: String) -> ReviewComments { byRoot[root] ?? ReviewComments() }

    func change(_ root: String, _ work: (inout ReviewComments) -> Void) {
        let before = of(root)
        var comments = before
        work(&comments)
        if let branch = Repository.branch(in: root) { comments.note(branch, forAllBut: Set(before.all.map(\.id))) }
        guard comments != before else { return }
        byRoot[root] = comments.isEmpty ? nil : comments
        // The copies that belonged to those that are gone.
        Looking.shared.folders.first { $0.root == root }?.forget(asked: Set(before.asked.map(\.id)).subtracting(comments.all.map(\.id)))
    }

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
        CommentEditor.show(there, about: "The whole file", at: place, of: view) { text, isQuestion in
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
    private let isNew: Bool
    private let before: (text: String, isQuestion: Bool)
    /// Nil when nothing should change.
    private var answer: String?
    private var onEnd: ((String, Bool) -> Void)?
    private weak var popover: NSPopover?

    /// - Parameters:
    ///   - comment: the one to change, if there is one already.
    ///   - onEnd: gets the words and whether they are only a question. Without words, the comment goes. Not called when nothing should change.
    static func show(_ comment: ReviewComment?, about lines: String, at rect: NSRect, of view: NSView, onEnd: @escaping (String, Bool) -> Void) {
        guard let window = view.window, window.isVisible else { return }
        let editor = CommentEditor(comment, about: lines, onEnd: onEnd), popover = NSPopover()
        popover.contentViewController = editor
        popover.behavior = .transient
        popover.delegate = editor
        editor.popover = popover
        popover.show(relativeTo: rect, of: view, preferredEdge: .maxY)
        editor.view.window?.makeFirstResponder(editor.field)
        editor.field.currentEditor()?.moveToEndOfDocument(nil)
    }

    private init(_ comment: ReviewComment?, about lines: String, onEnd: @escaping (String, Bool) -> Void) {
        isNew = comment == nil
        before = (comment?.text ?? "", comment?.isQuestion == true)
        self.onEnd = onEnd
        super.init(nibName: nil, bundle: nil)
        field.isEditable = true
        field.isSelectable = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.font = Theme.font(12.5)
        field.stringValue = comment?.text ?? ""
        question.state = comment?.isQuestion == true ? .on : .off
        question.font = Theme.font(12)
        field.placeholderString = "What should your agent change here?"
        field.setAccessibilityLabel("Comment on \(lines)")
        field.delegate = self
        title = lines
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
        let all = NSStackView(views: [heading, field, question, foot])
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 8
        all.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        NSLayoutConstraint.activate([
            all.widthAnchor.constraint(equalToConstant: 340), field.widthAnchor.constraint(equalToConstant: 316), foot.widthAnchor.constraint(equalToConstant: 316),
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
    }

    #if DEBUG || FXER_TOOLS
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
