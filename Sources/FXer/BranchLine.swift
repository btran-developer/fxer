import AppKit
import FXCore

/// `fix/tide ⌄ into origin/main ⌄  4 commits.` Both names are buttons that open the list of branches.
/// Beside the list they are on one line. In the narrow form each has a line of its own, and the words are below.
final class BranchLine: NSView {
    let branch = NameButton(), target = NameButton()
    let into = NSTextField(labelWithString: "into"), words = YieldingLabel(labelWithString: "")
    var isNarrow = false { didSet { if isNarrow != oldValue { words.maximumNumberOfLines = isNarrow ? 3 : 1; words.lineBreakMode = isNarrow ? .byWordWrapping : .byTruncatingTail; words.cell?.wraps = isNarrow; needsLayout = true } } }
    private static let gap: CGFloat = 8

    init() {
        super.init(frame: .zero)
        for label in [into, words] {
            label.font = Theme.font(11.5)
            label.textColor = Theme.secondary
        }
        words.lineBreakMode = .byTruncatingTail
        for view in [branch, into, target, words] { addSubview(view) }
        setContentHuggingPriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: Theme.buttonHeight) }

    /// - Parameter found: nil while git is asked for the first time.
    func show(_ found: BranchLook.Found?, words text: String) {
        branch.show(found?.branchTitle, role: "Branch", help: "Choose another branch")
        target.show(found?.targetTitle, role: "Goes into", help: "Choose another branch that it goes into")
        words.stringValue = text
        words.toolTip = text
        needsLayout = true
    }

    override func layout() {
        super.layout()
        if isNarrow { _ = height(in: bounds.width, places: true) } else { placeInLine() }
    }

    private func placeInLine() {
        let height = Theme.buttonHeight, y = ((bounds.height - height) / 2).rounded(), middle = into.intrinsicContentSize.width.rounded(.up)
        // How many commits is worth more than the last letters of a long name.
        let least = words.stringValue.isEmpty ? 0 : min(words.intrinsicContentSize.width.rounded(.up), 130) + 12
        let room = max(0, bounds.width - middle - 2 * Self.gap - least)
        var (first, second) = (branch.full, target.full)
        if first + second > room {
            // The shorter one keeps its words where it can.
            let half = room / 2
            (first, second) = first < half ? (first, room - first) : second < half ? (room - second, second) : (half.rounded(.down), half.rounded(.down))
        }
        branch.frame = NSRect(x: 0, y: y, width: first, height: height)
        put(into, at: first + Self.gap, width: middle, y: y, height: height)
        target.frame = NSRect(x: first + middle + 2 * Self.gap, y: y, width: second, height: height)
        let start = target.frame.maxX + 12
        put(words, at: start, width: max(0, bounds.width - start), y: y, height: height)
    }

    private func put(_ label: NSTextField, at x: CGFloat, width: CGFloat, y: CGFloat, height: CGFloat) {
        let size = label.intrinsicContentSize.height
        label.frame = label.frame(forAlignmentRect: NSRect(x: x, y: y + ((height - size) / 2).rounded(), width: width, height: size))
    }

    /// For the narrow form: how high it is at this width.
    func height(in width: CGFloat, places: Bool = false) -> CGFloat {
        let height = Theme.buttonHeight, middle = into.intrinsicContentSize.width.rounded(.up), start = middle + Self.gap
        let text = words.stringValue.isEmpty || width <= 0 ? 0 : (words.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width + 4, height: 1_000)).height ?? 0).rounded(.up)
        if places {
            branch.frame = NSRect(x: 0, y: 0, width: min(width, branch.full), height: height)
            put(into, at: 0, width: middle, y: height + 6, height: height)
            target.frame = NSRect(x: start, y: height + 6, width: max(0, min(width - start, target.full)), height: height)
            words.frame = NSRect(x: -2, y: 2 * height + 12, width: width + 4, height: text)
        }
        return 2 * height + 6 + (text == 0 ? 0 : 6 + text)
    }
}

/// A name with an arrow. A long one loses its middle here, and not by AppKit, which would first let it grow over the rounded ends.
final class NameButton: NSView {
    let button = BarButton()
    /// The width with all of the name.
    private(set) var full: CGFloat = 0
    private var name = "", shown = ""
    private static let air = "\u{2009}"
    var onClick: (() -> Void)? { get { button.onClick } set { button.onClick = newValue } }

    init() {
        super.init(frame: .zero)
        button.surface = .outlined
        button.imagePosition = .imageTrailing
        addSubview(button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - text: nil while there is none.
    ///   - role: what it is, for VoiceOver.
    func show(_ text: String?, role: String, help: String) {
        name = text ?? "…"
        write(name)
        full = button.intrinsicContentSize.width.rounded(.up)
        button.toolTip = text.map { $0 + "\n" + help } ?? help
        button.setAccessibilityLabel(role + ": " + (text ?? "none"))
        needsLayout = true
    }

    /// With a little air before the arrow.
    private func write(_ text: String) {
        guard text != shown else { return }
        let label = button.accessibilityLabel()
        button.set(text + Self.air, symbol: Theme.Icon.menu, colour: Theme.secondary)
        button.setAccessibilityLabel(label)
        shown = text
    }

    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); needsLayout = true }

    override func layout() {
        super.layout()
        var most = name.count
        write(name)
        // By how much too wide, until it fits: two or three steps.
        while most > 3, button.intrinsicContentSize.width > bounds.width + 1 {
            most = max(3, min(most - 1, Int(CGFloat(most) * bounds.width / button.intrinsicContentSize.width)))
            write(PathFormats.shortened(name, to: most))
        }
        button.frame = bounds
    }
}
