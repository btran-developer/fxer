import AppKit

/// Where somebody writes a reply: two lines high, and higher as the words need it.
final class ReplyField: NSTextField, NSTextFieldDelegate {
    static let height: ClosedRange<CGFloat> = 46...120
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?

    init() {
        super.init(frame: .zero)
        isEditable = true
        isSelectable = true
        isBezeled = true
        bezelStyle = .roundedBezel
        font = Theme.font(12.5)
        cell?.wraps = true
        cell?.isScrollable = false
        placeholderString = "What do you want to say?"
        setAccessibilityLabel("Your reply")
        delegate = self
        setContentCompressionResistancePriority(.init(200), for: .horizontal)
        setContentHuggingPriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Also while somebody types.
    var words: String { get { currentEditor()?.string ?? stringValue } set { stringValue = newValue; invalidateIntrinsicContentSize() } }

    override var intrinsicContentSize: NSSize {
        guard let cell = cell?.copy() as? NSTextFieldCell, bounds.width > 0 else { return NSSize(width: NSView.noIntrinsicMetric, height: Self.height.lowerBound) }
        cell.stringValue = words + (words.hasSuffix("\n") ? " " : "")
        let wanted = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: bounds.width, height: 10_000)).height
        return NSSize(width: NSView.noIntrinsicMetric, height: min(max(ceil(wanted), Self.height.lowerBound), Self.height.upperBound))
    }

    override func setFrameSize(_ size: NSSize) {
        let isWider = size.width != frame.width
        super.setFrameSize(size)
        if isWider { invalidateIntrinsicContentSize() }
    }

    func controlTextDidChange(_ notification: Notification) { invalidateIntrinsicContentSize() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)): onSave?()
        case #selector(NSResponder.cancelOperation(_:)): onCancel?()
        default: return false
        }
        return true
    }
}
