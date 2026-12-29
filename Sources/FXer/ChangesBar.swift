import AppKit
import FXCore

/// Above the list while it shows changes: which ones, in a switch, and below that what they are.
final class ChangesBar: NSView {
    var onClose: (() -> Void)?
    var onScope: ((BrowserModel.ChangeScope) -> Void)?
    var onSeen: (() -> Void)?
    var onUnsee: (() -> Void)?
    var onComments: (() -> Void)?
    var onSettle: (() -> Void)?
    let note = YieldingLabel(labelWithString: "")
    let seen = BarButton(), unsee = BarButton(), comments = BarButton(), settle = BarButton()
    let choice = NSSegmentedControl(), scopes = NSSegmentedControl(labels: ["Last Hour", "Last Day"], trackingMode: .selectOne, target: nil, action: nil)
    private(set) var choices: [BrowserModel.ChangeScope] = []

    init() {
        super.init(frame: .zero)
        choice.trackingMode = .selectOne
        choice.font = Theme.font(12)
        choice.setAccessibilityLabel("Which changes")
        choice.action = #selector(choose)
        scopes.controlSize = .small
        scopes.action = #selector(scopeChanged)
        for control in [choice, scopes] {
            control.selectedSegmentBezelColor = Theme.accent
            control.target = self
        }
        note.font = Theme.font(11.5)
        note.textColor = Theme.secondary
        note.lineBreakMode = .byTruncatingTail
        note.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        seen.surface = .outlined
        seen.set("Keep All")
        seen.toolTip = "Everything is fine as it is. The list starts anew"
        seen.onClick = { [weak self] in self?.onSeen?() }
        settle.surface = .outlined
        settle.set("Settle All")
        settle.toolTip = "Every comment that was answered, or whose lines changed, is fine. FXer asks first"
        settle.onClick = { [weak self] in self?.onSettle?() }
        unsee.onClick = { [weak self] in self?.onUnsee?() }
        comments.surface = .filled
        comments.onClick = { [weak self] in self?.onComments?() }
        comments.toolTip = "Copy all comments as one message, to paste into your agent. A connected agent gets them by itself: say “go through my FXer comments”"
        // Even while this bar is hidden, what can't get narrower keeps the window wide.
        for (view, priority) in [(unsee, 250), (seen, 300), (settle, 300), (comments, 310), (choice, 320)] as [(NSView, Float)] {
            view.isHidden = view !== choice
            view.setContentCompressionResistancePriority(.init(priority), for: .horizontal)
        }
        let done = BarButton()
        done.surface = .filled
        done.set("Done")
        done.onClick = { [weak self] in self?.onClose?() }
        done.toolTip = "Back to the folder (esc)"
        let gap = NSView(), gapBelow = NSView()
        for view in [gap, gapBelow] { view.setContentHuggingPriority(.init(1), for: .horizontal) }
        // What can be done with the list is beside its explanation, which gives way to it: in a narrow window there is no room for both beside the switch.
        let row = NSStackView(views: [choice, gap, done]), below = NSStackView(views: [note, gapBelow, scopes, unsee, comments, seen, settle])
        for stack in [row, below] { stack.spacing = 10 }
        let line = LineView()
        for view in [row, below, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 68),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: topAnchor, constant: 20),
            below.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), below.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            below.centerYAnchor.constraint(equalTo: topAnchor, constant: 50),
            line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - all: what the switch offers, each with how many there are, if that is known.
    ///   - marked: how many files the last mark was about, if it can be taken back.
    ///   - open: how many comments wait to be copied.
    ///   - answered: how many can be settled at once.
    func show(_ scope: BrowserModel.ChangeScope, of all: [(BrowserModel.ChangeScope, Int?)], note text: String, count: Int, marked: Int, comments open: Int, answered: Int = 0) {
        choices = all.map(\.0)
        choice.segmentCount = all.count
        for (index, (scope, count)) in all.enumerated() {
            choice.setLabel(scope.title + (count.map { $0 == 0 ? "" : "  \($0.formatted())" } ?? ""), forSegment: index)
            choice.setToolTip(scope.note + (scope.command.map { " " + $0 } ?? ""), forSegment: index)
        }
        choice.selectedSegment = choices.firstIndex(of: scope) ?? -1
        note.stringValue = text
        note.toolTip = text
        comments.isHidden = open == 0
        comments.set(open == 1 ? "Copy 1 Comment" : "Copy \(open.formatted()) Comments", symbol: Theme.Icon.comment, colour: Theme.accentLine)
        seen.isHidden = scope != .sinceLooked || count == 0
        settle.isHidden = scope != .answers || answered < 2
        unsee.isHidden = scope != .sinceLooked || marked == 0
        unsee.set(marked == 1 ? "1 kept. Review again" : "\(marked.formatted()) kept. Review again", colour: Theme.secondary)
        unsee.toolTip = "List again what you kept last"
        scopes.isHidden = scope != .lastHour && scope != .lastDay
        scopes.selectedSegment = scope == .lastDay ? 1 : 0
    }

    @objc private func choose() { if choices.indices.contains(choice.selectedSegment) { onScope?(choices[choice.selectedSegment]) } }
    @objc private func scopeChanged() { onScope?(scopes.selectedSegment == 1 ? .lastDay : .lastHour) }

    #if DEBUG || FXER_TOOLS
    /// As a click on the switch does.
    func chooseForTest(_ scope: BrowserModel.ChangeScope) {
        choice.selectedSegment = choices.firstIndex(of: scope) ?? -1
        choose()
    }
    #endif
}

extension BrowserModel.ChangeScope {
    /// On the switch.
    var title: String {
        switch self {
        case .sinceCommit: "Not Committed"
        case .lastHour, .lastDay: "Recent"
        case .sinceLooked: "To Review"
        case .answers: "Answers"
        }
    }

    /// Below it. Short, because a narrow window has little room beside the buttons.
    var note: String {
        switch self {
        case .sinceCommit: "Everything since your last commit: your own work and your agent’s."
        case .lastHour: "Files modified in the last hour."
        case .lastDay: "Files modified in the last day."
        case .sinceLooked: "What changed since you last chose Keep, whoever did it."
        case .answers: "What became of your comments, and what else changed since then."
        }
    }

    /// The way there without the switch.
    var command: String? {
        switch self {
        case .sinceCommit, .lastHour, .lastDay: nil
        case .sinceLooked: "Review Changes (⌥⌘G)"
        case .answers: "Check the Answers (⌃⌘G)"
        }
    }
}
