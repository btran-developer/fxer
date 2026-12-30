import AppKit
import FXCore

/// Above the list while it shows changes: which ones, in a switch, and below that what they are.
final class ChangesBar: NSView {
    var onClose: (() -> Void)?
    var onScope: ((BrowserModel.ChangeScope) -> Void)?
    var onSeen: (() -> Void)?
    var onKeep: (() -> Void)?
    var onUnsee: (() -> Void)?
    var onComments: (() -> Void)?
    var onSettle: (() -> Void)?
    var onBranch: (() -> Void)?
    var onTarget: (() -> Void)?
    var onFetch: (() -> Void)?
    var onStop: (() -> Void)?
    var onRemove: (() -> Void)?
    /// For comments that no agent answers, so that nothing else takes them away.
    let remove = BarButton()
    /// For a merge request. While it comes, the same button stops it.
    let fetch = BarButton()
    private var isFetching = false
    /// How many comments the button copies.
    private var copied = 0
    let note = YieldingLabel(labelWithString: "")
    /// Only in the narrow form, where the rest of the window is about one file.
    let keep = BarButton()
    /// Beside the switch. In the narrow form it is a round ×, at the top of the column that `fetch` and `remove` belong to.
    let done = BarButton()
    let seen = BarButton(), unsee = BarButton(), comments = BarButton(), settle = BarButton()
    /// Instead of the words about the list, when it is about a branch.
    let branch = BranchLine()
    let choice = NSSegmentedControl(), scopes = NSSegmentedControl(labels: ["Last Hour", "Last Day"], trackingMode: .selectOne, target: nil, action: nil)
    private(set) var choices: [BrowserModel.ChangeScope] = []
    private var titles: [(name: String, count: String)] = []
    private let lineBelowChoice = LineView()
    private let row = NSStackView(), below = NSStackView(), gap = NSView(), gapBelow = NSView()
    private var wide: [NSLayoutConstraint] = [], height: NSLayoutConstraint!
    /// Above the narrow list of the focused layout: the switch and × are beside the preview’s heading, and only what the list needs is below. Each line begins with words, and a round button ends it.
    var isNarrow = false { didSet { if isNarrow != oldValue { arrange() } } }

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
        branch.isHidden = true
        branch.branch.onClick = { [weak self] in self?.onBranch?() }
        branch.target.onClick = { [weak self] in self?.onTarget?() }
        remove.toolTip = "Remove all your comments on it. FXer asks first"
        remove.onClick = { [weak self] in self?.onRemove?() }
        fetch.surface = .outlined
        fetch.isHidden = true
        fetch.onClick = { [weak self] in if let self { isFetching ? onStop?() : onFetch?() } }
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
        // Even while this bar is hidden, what can't get narrower keeps the window wide.
        for (view, priority) in [(unsee, 250), (remove, 260), (seen, 300), (settle, 300), (comments, 310), (fetch, 315), (choice, 320)] as [(NSView, Float)] {
            view.isHidden = view !== choice
            view.setContentCompressionResistancePriority(.init(priority), for: .horizontal)
        }
        keep.surface = .outlined
        keep.set("Keep")
        keep.toolTip = "Keep Change: this file is fine as it is, and leaves the list (⇧⌘M)"
        keep.onClick = { [weak self] in self?.onKeep?() }
        done.surface = .filled
        done.onClick = { [weak self] in self?.onClose?() }
        done.toolTip = "Back to the folder (esc)"
        for view in [gap, gapBelow] { view.setContentHuggingPriority(.init(1), for: .horizontal) }
        // What can be done with the list is beside its explanation, which gives way to it: in a narrow window there is no room for both beside the switch.
        for stack in [row, below] { stack.spacing = 10; stack.distribution = .fill }
        let line = LineView()
        for view in [row, below, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        height = heightAnchor.constraint(equalToConstant: Self.usualHeight)
        wide = [
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            row.centerYAnchor.constraint(equalTo: topAnchor, constant: 20),
            below.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18), below.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            below.centerYAnchor.constraint(equalTo: topAnchor, constant: 50),
        ]
        NSLayoutConstraint.activate([
            height, line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor), line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        arrange()
    }

    private static let copyTip = "Copy all comments as one message, to paste into your agent. A connected agent gets them by itself: say “go through my FXer comments”"
    private static let usualHeight: CGFloat = 68

    /// The same switch and buttons in the one form or the other.
    private func arrange() {
        NSLayoutConstraint.deactivate(wide)
        branch.isNarrow = isNarrow
        let inRow = [choice, gap, done], inBelow = [note, branch, gapBelow, scopes, unsee, remove, fetch, comments, seen, settle]
        for view in inRow + inBelow as [NSView] + [keep, row, below, lineBelowChoice] { view.removeFromSuperview() }
        if isNarrow {
            for view in [choice, lineBelowChoice, scopes, branch, fetch, remove, done] + buttons {
                view.translatesAutoresizingMaskIntoConstraints = true
                addSubview(view)
            }
        } else {
            for view in [row, below] { addSubview(view) }
            inRow.forEach(row.addArrangedSubview)
            inBelow.forEach(below.addArrangedSubview)
            NSLayoutConstraint.activate(wide)
            height.constant = Self.usualHeight
            choice.controlSize = .regular
            choice.font = Theme.font(12)
        }
        symbol(done, "Done", isNarrow ? Theme.Icon.close : nil)
        label()
        fit()
        needsLayout = true
        window?.recalculateKeyViewLoop()
    }

    /// Those with words, in the order in which somebody needs them.
    private var buttons: [BarButton] { [keep, seen, settle, comments, unsee] }

    override var isFlipped: Bool { true }

    override func layout() {
        if isNarrow { placeNarrow() }
        super.layout()
    }

    private func placeNarrow() {
        let side = Self.side, round = Theme.buttonHeight, room = bounds.width - 2 * side, beside = room - round - Self.gap
        guard beside > 0 else { return }
        /// The right end of each line is one column.
        func end(_ button: BarButton, _ middle: CGFloat) { button.frame = NSRect(x: side + room - round, y: (middle - round / 2).rounded(), width: round, height: round) }
        // With the numbers if they fit, or else smaller, or without them. They are in the tooltips as well.
        for (size, font, hasCounts) in [(.regular, 12, true), (.small, 11, true), (.small, 11, false)] as [(NSControl.ControlSize, CGFloat, Bool)] {
            choice.controlSize = size
            choice.font = Theme.font(font)
            label(withCounts: hasCounts)
            if choice.intrinsicContentSize.width <= beside { break }
        }
        // First the branch gives up its name, so that the others stay as they are for whoever never looks at one. In the very narrowest only the chosen one has room for it.
        let others = choices.indices.filter { $0 != choice.selectedSegment }
        for (without, hasCounts) in [(others.filter { choices[$0] == .branch }, true), (others.filter { choices[$0] == .branch }, false), (others, false)] where choice.intrinsicContentSize.width > beside {
            label(withCounts: hasCounts)
            for index in without {
                choice.setLabel("", forSegment: index)
                choice.setImage(NSImage(systemSymbolName: choices[index].symbol, accessibilityDescription: choices[index].title), forSegment: index)
            }
        }
        // Its line goes on in the one below the preview's heading.
        let first = PreviewView.headingHeight, size = choice.intrinsicContentSize
        choice.frame = NSRect(x: side, y: ((first - size.height) / 2).rounded(), width: beside, height: size.height)
        end(done, choice.frame.midY)
        lineBelowChoice.frame = NSRect(x: 0, y: first, width: bounds.width, height: 1)
        let top = first + 8
        var y = top
        if !scopes.isHidden {
            let size = scopes.intrinsicContentSize
            scopes.frame = NSRect(x: side, y: y, width: min(size.width, room), height: size.height)
            y += size.height + 8
        }
        if !branch.isHidden {
            branch.beside = fetch.isHidden ? 0 : round + Self.gap
            let high = branch.height(in: room)
            branch.frame = NSRect(x: side, y: y, width: room, height: high)
            branch.needsLayout = true
            end(fetch, y + branch.wordsPlace(in: room).midY)
            y += high + 8
        }
        let shown = buttons.filter { !$0.isHidden }, places = ButtonLines.place(shown.map(\.intrinsicContentSize.width), height: round, gap: Self.gap, in: remove.isHidden ? room : beside)
        for (button, place) in zip(shown, places) { button.frame = place.offsetBy(dx: side, dy: y) }
        // It has no shape of its own, so its words begin where the other lines do.
        if unsee.frame.minX == side { unsee.frame.origin.x -= 5 }
        end(remove, comments.frame.midY)
        if let last = places.last { y += last.maxY + 8 }
        // Without anything to do or to say, the list begins right below the switch, and the bar’s own line is the one.
        lineBelowChoice.isHidden = y == top
        let wanted = y == top ? first + 1 : y
        if height.constant != wanted { height.constant = wanted }
    }

    private static let side: CGFloat = 12, gap: CGFloat = 6

    private func label(withCounts: Bool = true) {
        for (index, title) in titles.enumerated() where index < choice.segmentCount {
            choice.setImage(nil, forSegment: index)
            choice.setLabel(title.name + (withCounts ? title.count : ""), forSegment: index)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - all: what the switch offers, each with how many there are, if that is known.
    ///   - marked: how many files the last mark was about, if it can be taken back.
    ///   - open: how many comments wait to be copied.
    ///   - answered: how many can be settled at once.
    ///   - found: the branch, if the list is about one.
    ///   - isAway: the comments aren't about files in the folder.
    func show(_ scope: BrowserModel.ChangeScope, of all: [(BrowserModel.ChangeScope, Int?)], note text: String, count: Int, marked: Int, comments open: Int, answered: Int = 0, branch found: BranchLine.Content? = nil, isAway: Bool = false) {
        choices = all.map(\.0)
        choice.segmentCount = all.count
        titles = all.map { scope, count in (scope.title, count.map { $0 == 0 ? "" : "  \($0.formatted())" } ?? "") }
        label()
        for (index, (scope, count)) in all.enumerated() {
            choice.setToolTip((isNarrow ? "\(scope.title)" + (count.map { ", \($0.formatted()) in all" } ?? "") + ". " : "") + scope.note + (scope.command.map { " " + $0 } ?? ""), forSegment: index)
        }
        choice.selectedSegment = choices.firstIndex(of: scope) ?? -1
        note.stringValue = text
        note.toolTip = text
        if let found { branch.show(found) }
        branch.isHidden = scope != .branch
        isFetching = found?.fetching == .running
        fetch.isHidden = found == nil || found?.fetching == .no
        fetch.toolTip = isFetching ? "Stop fetching. Nothing changes" : "Fetch Again: get the latest version of it from the server"
        // Or both would share the room between them.
        note.isHidden = scope == .branch
        gapBelow.isHidden = scope == .branch
        comments.isHidden = open == 0
        remove.isHidden = open == 0 || !isAway
        comments.toolTip = isAway ? "Copy your comments as one message, to paste where they belong. FXer sends it nowhere" : Self.copyTip
        copied = open
        keep.isHidden = !isNarrow || scope != .sinceLooked || count == 0
        needsLayout = true
        seen.isHidden = scope != .sinceLooked || count == 0
        settle.isHidden = scope != .answers || answered < 2
        unsee.isHidden = scope != .sinceLooked || marked == 0
        unsee.set(marked == 1 ? "1 kept. Review again" : "\(marked.formatted()) kept. Review again", colour: Theme.secondary)
        unsee.toolTip = "List again what you kept last"
        scopes.isHidden = scope != .lastHour && scope != .lastDay
        scopes.selectedSegment = scope == .lastDay ? 1 : 0
        fit()
    }

    /// Beside two names there isn't always room for the words on the buttons. They are in the tooltips as well.
    private func fit() {
        if isNarrow {
            word(0)
            // Beside the trash, in the narrowest list.
            let room = bounds.width - 2 * Self.side - (remove.isHidden ? 0 : Theme.buttonHeight + Self.gap)
            if room > 0, comments.intrinsicContentSize.width > room { word(1) }
            return
        }
        for crowd in 0...2 {
            word(crowd)
            if branch.isHidden || bounds.width == 0 { return }
            let shown = [remove, fetch, comments].filter { !$0.isHidden }.map { $0.intrinsicContentSize.width + 10 }.reduce(0, +)
            if branch.least(withWords: crowd == 0) + shown + 32 <= bounds.width { return }
        }
    }

    /// What the buttons say, less with each step.
    private func word(_ crowd: Int) {
        let words = copied == 1 ? "Copy 1 Comment" : "Copy \(copied.formatted()) Comments"
        comments.set(isNarrow && crowd > 0 ? "Copy " + copied.formatted() : crowd == 2 ? copied.formatted() : words, symbol: Theme.Icon.comment, colour: Theme.accentLine)
        comments.setAccessibilityLabel(words)
        (fetch.surface, remove.surface) = isNarrow ? (.filled, .filled) : (.outlined, .none)
        symbol(fetch, isFetching ? "Stop" : "Fetch Again", isFetching ? (isNarrow ? Theme.Icon.stopFetching : nil) : isNarrow || crowd > 0 ? Theme.Icon.fetch : nil)
        symbol(remove, "Remove…", isNarrow || crowd > 0 ? Theme.Icon.remove : nil)
    }

    /// With a symbol there is no room for the words, which stay for VoiceOver.
    private func symbol(_ button: BarButton, _ text: String, _ symbol: String?) {
        button.isRound = isNarrow && symbol != nil
        button.set(symbol == nil ? text : "", colour: button === remove ? Theme.secondary : Theme.text)
        button.image = symbol.flatMap(BarButton.small)
        button.imagePosition = symbol == nil ? .imageLeading : .imageOnly
        button.contentTintColor = Theme.secondary
        button.setAccessibilityLabel(text)
    }

    override func setFrameSize(_ size: NSSize) {
        let isOther = size.width != frame.width
        super.setFrameSize(size)
        if isOther { fit() }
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
        case .branch: "Branch"
        }
    }

    /// On it, where there is no room for words.
    var symbol: String {
        switch self {
        case .sinceCommit: Theme.Icon.branch
        case .lastHour, .lastDay: Theme.Icon.recent
        case .sinceLooked: Theme.Icon.looked
        case .answers: Theme.Icon.askedComment
        case .branch: Theme.Icon.merge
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
        case .branch: "All that a branch would change in the one it goes into, by its commits."
        }
    }

    /// The way there without the switch.
    var command: String? {
        switch self {
        case .sinceCommit, .lastHour, .lastDay, .branch: nil
        case .sinceLooked: "Review Changes (⌥⌘G)"
        case .answers: "Check the Answers (⌃⌘G)"
        }
    }
}
