import AppKit

/// Sits above the list while filtering: the text, how many match, and whether to look in subfolders.
final class FilterBar: NSView, NSSearchFieldDelegate {
    var onChange: ((_ text: String, _ subfolders: Bool) -> Void)?
    var onClose: (() -> Void)?
    var onOpen: (() -> Void)?
    var onMoveDown: (() -> Void)?

    let field = NSSearchField()
    let subfolders = NSButton(checkboxWithTitle: "Subfolders", target: nil, action: nil)
    let status = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private var usual: NSLayoutConstraint!, least: NSLayoutConstraint!
    /// Beside the code in the focused layout there is no room for what the field would like.
    var isNarrow = false {
        didSet {
            (usual.priority, least.constant) = isNarrow ? (.init(150), 80) : (.init(600), 140)
            // There are only changes to filter. Even while the whole bar is hidden, it would hold the list wide.
            if isNarrow { subfolders.isHidden = true }
        }
    }

    init() {
        super.init(frame: .zero)
        field.placeholderString = "Filter by name"
        field.delegate = self
        field.sendsSearchStringImmediately = true
        field.setAccessibilityLabel("Filter by name")
        subfolders.target = self
        subfolders.action = #selector(changed)
        subfolders.controlSize = .small
        subfolders.font = Theme.font(11)
        subfolders.toolTip = "Also look inside the folders below this one"
        status.font = Theme.digits(11)
        status.textColor = Theme.secondary
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        let line = LineView()
        let stack = NSStackView(views: [field, subfolders, status, spinner])
        stack.spacing = 12
        stack.setCustomSpacing(14, after: subfolders)
        for view in [stack, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        usual = field.widthAnchor.constraint(equalToConstant: 260)
        usual.priority = .init(600)
        least = field.widthAnchor.constraint(greaterThanOrEqualToConstant: 140)
        NSLayoutConstraint.activate([
            usual, least,
            heightAnchor.constraint(equalToConstant: 40),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -14),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            line.leadingAnchor.constraint(equalTo: leadingAnchor),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func reset() {
        field.stringValue = ""
        subfolders.state = .off
        show("", isBusy: false)
    }

    func show(_ text: String, isBusy: Bool) {
        status.stringValue = text
        status.toolTip = text
        if isBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    @objc private func changed() { onChange?(field.stringValue, subfolders.state == .on) }

    func controlTextDidChange(_ notification: Notification) { changed() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): onOpen?()
        case #selector(NSResponder.cancelOperation(_:)): onClose?()
        case #selector(NSResponder.moveDown(_:)): onMoveDown?()
        default: return false
        }
        return true
    }
}
