import AppKit
import FXCore

/// Always at the bottom: where you are, every step clickable, and how many items there are.
final class PathBar: NSView {
    var onPick: ((String) -> Void)? { didSet { steps.onPick = onPick } }

    private let steps = PathSteps()
    private let status = NSTextField(labelWithString: "")
    /// Beside the word that something is done.
    private let sun = NSImageView(image: Pictures.symbol(Theme.Icon.clear, size: 11, [Theme.warm]) ?? NSImage())
    /// How large the pictures are, in the icon view.
    let size = NSSlider(value: Settings.iconSize, minValue: IconLayout.sizes.lowerBound, maxValue: IconLayout.sizes.upperBound, target: nil, action: nil)
    var showsSize = false { didSet { if showsSize != oldValue { size.isHidden = !showsSize; sizeEnd.isActive = false; plainEnd.isActive = false; (showsSize ? sizeEnd : plainEnd).isActive = true } } }
    private var plainEnd: NSLayoutConstraint!, sizeEnd: NSLayoutConstraint!
    private var messageTask: Task<Void, Never>?
    private(set) var countText = ""
    /// What stands there now, which can be a message for a moment.
    var shownText: String { status.stringValue }

    init() {
        super.init(frame: .zero)
        steps.setContentHuggingPriority(.init(1), for: .horizontal)
        status.font = Theme.digits(11)
        status.textColor = Theme.secondary
        status.setContentHuggingPriority(.required, for: .horizontal)
        // Below what holds the dividers and the window's width: a message can name a file, and names can be long. Pushing the preview aside for a moment moves the text in it.
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        status.lineBreakMode = .byTruncatingMiddle
        status.allowsExpansionToolTips = true
        status.wantsLayer = true
        sun.isHidden = true
        sun.setAccessibilityElement(false)

        size.controlSize = .mini
        size.isHidden = true
        size.target = self
        size.action = #selector(sizePicked)
        size.toolTip = "Size of the icons (⌘+ and ⌘−)"
        size.setAccessibilityLabel("Icon size")
        size.trackFillColor = Theme.accentLine
        NotificationCenter.default.addObserver(self, selector: #selector(sizeDidChange), name: Settings.iconSizeDidChange, object: nil)

        let line = LineView()
        for view in [steps, sun, status, size, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        plainEnd = status.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14)
        sizeEnd = status.trailingAnchor.constraint(equalTo: size.leadingAnchor, constant: -12)
        NSLayoutConstraint.activate([
            plainEnd, size.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), size.centerYAnchor.constraint(equalTo: centerYAnchor), size.widthAnchor.constraint(equalToConstant: 88),
            heightAnchor.constraint(equalToConstant: 30),
            line.topAnchor.constraint(equalTo: topAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            steps.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            steps.topAnchor.constraint(equalTo: topAnchor), steps.bottomAnchor.constraint(equalTo: bottomAnchor),
            steps.trailingAnchor.constraint(equalTo: status.leadingAnchor, constant: -30),
            sun.trailingAnchor.constraint(equalTo: status.leadingAnchor, constant: -5),
            sun.centerYAnchor.constraint(equalTo: centerYAnchor),
            status.centerYAnchor.constraint(equalTo: centerYAnchor), status.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.75),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func sizePicked() { Settings.iconSize = size.doubleValue }
    @objc private func sizeDidChange() { if size.doubleValue != Settings.iconSize { size.doubleValue = Settings.iconSize } }

    func show(path: String) { steps.show(PathTools.crumbs(for: path)) }

    func show(counts text: String) {
        countText = text
        if messageTask == nil { status.stringValue = text }
    }

    /// A short confirmation in place of the counts, also spoken by VoiceOver.
    /// - Parameter isGood: something that took a while is done, and the sun is out.
    func flash(_ message: String, isGood: Bool = false) {
        Motion.fadeText(of: status)
        status.stringValue = message
        sun.isHidden = !isGood
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        messageTask?.cancel()
        messageTask = Task {
            try? await Task.sleep(for: .seconds(isGood ? 3 : 1.8))
            guard !Task.isCancelled else { return }
            messageTask = nil
            Motion.fadeText(of: status)
            sun.isHidden = true
            status.stringValue = countText
        }
    }
}

/// The folders on the way here, with drops of rain between them, or what another theme has in their place.
private final class PathSteps: NSView, Repaintable {
    var onPick: ((String) -> Void)?
    private var crumbs: [PathTools.Crumb] = []
    /// Kept and used again, so that going somewhere makes no new views.
    private var buttons: [NSButton] = [], drops: [NSImageView] = []
    /// What each button on show leads to.
    private var paths: [String] = []
    private static let gap: CGFloat = 15

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Path")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ new: [PathTools.Crumb]) {
        crumbs = new
        needsLayout = true
    }

    private func write(_ text: String, on button: NSButton, isLast: Bool) {
        button.attributedTitle = NSAttributedString(string: text, attributes: [.font: Theme.font(11.5), .foregroundColor: isLast ? Theme.text : Theme.secondary])
        button.setAccessibilityLabel(text)
    }

    override func layout() {
        super.layout()
        guard !crumbs.isEmpty, bounds.width > 0 else { return }
        func width(_ text: String) -> CGFloat { ((text as NSString).size(withAttributes: [.font: Theme.font(11.5)]).width + 4).rounded(.up) }
        let names = crumbs.map { SmallFile.displayable($0.name) }
        // From the end: the nearest folders matter most. "…" stands for the rest, and leads to the nearest of them.
        var first = names.count - 1, used = min(width(names[first]), bounds.width)
        while first > 0 {
            let next = min(width(names[first - 1]), 180) + Self.gap
            let reserve = first > 1 ? width("…") + Self.gap : 0
            if used + next + reserve > bounds.width { break }
            used += next
            first -= 1
        }
        var shown = (first..<names.count).map { (text: names[$0], path: crumbs[$0].path) }
        if first > 0 { shown.insert(("…", crumbs[first - 1].path), at: 0) }
        while buttons.count < shown.count { buttons.append(makeButton()) }
        while drops.count < shown.count - 1 { drops.append(makeDrop()) }
        paths = shown.map(\.path)
        var x: CGFloat = 0
        for (index, button) in buttons.enumerated() {
            button.isHidden = index >= shown.count
            guard index < shown.count else { continue }
            let isLast = index == shown.count - 1
            write(shown[index].text, on: button, isLast: isLast)
            button.toolTip = shown[index].path
            let wanted = width(shown[index].text)
            button.frame = NSRect(x: x, y: 0, width: isLast ? min(wanted, max(20, bounds.width - x)) : min(wanted, 180), height: bounds.height)
            x = button.frame.maxX + Self.gap
        }
        for (index, drop) in drops.enumerated() {
            drop.isHidden = index >= shown.count - 1
            if !drop.isHidden { drop.frame = NSRect(x: buttons[index].frame.maxX + 2.5, y: (bounds.height - 10) / 2, width: 10, height: 10) }
        }
    }

    private func makeButton() -> NSButton {
        let button = NSButton(title: "", target: self, action: #selector(pick))
        button.isBordered = false
        button.lineBreakMode = .byTruncatingMiddle
        button.focusRingType = .none
        button.refusesFirstResponder = true
        addSubview(button)
        return button
    }

    private func makeDrop() -> NSImageView {
        let drop = NSImageView(image: Pictures.inside)
        drop.symbolConfiguration = .init(pointSize: 7, weight: .regular)
        drop.contentTintColor = Theme.mark
        drop.setAccessibilityElement(false)
        addSubview(drop)
        return drop
    }

    func repaint() { for drop in drops { drop.image = Pictures.inside } }

    @objc private func pick(_ sender: NSButton) {
        if let index = buttons.firstIndex(of: sender), index < paths.count { onPick?(paths[index]) }
    }
}

/// Between two parts of the sheet.
final class LineView: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 1) }
    override func draw(_ dirtyRect: NSRect) {
        Theme.line.setFill()
        bounds.fill()
    }
}
