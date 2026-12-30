import AppKit
import FXCore

/// Slides in above the path bar when an operation takes longer than a moment.
final class ProgressStrip: NSView {
    private let label = NSTextField(labelWithString: "")
    /// Apart from the name, which may have to be shortened.
    private let amount = NSTextField(labelWithString: "")
    private let bar = RoundBar()
    private let stop = NSButton()
    private var height: NSLayoutConstraint!
    private var shown: OperationCenter.Active?

    init() {
        super.init(frame: .zero)
        label.font = Theme.digits(11)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(290), for: .horizontal)
        label.allowsExpansionToolTips = true
        label.textColor = Theme.text
        amount.font = Theme.digits(11)
        amount.textColor = Theme.text
        amount.setContentCompressionResistancePriority(.init(480), for: .horizontal)
        stop.contentTintColor = Theme.secondary
        stop.image = NSImage(systemSymbolName: Theme.Icon.stop, accessibilityDescription: "Cancel")
        stop.isBordered = false
        stop.toolTip = "Cancel"
        stop.target = self
        stop.action = #selector(cancel)
        for view in [label, amount, bar, stop] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        height = heightAnchor.constraint(equalToConstant: 0)
        let wide = bar.widthAnchor.constraint(equalToConstant: 180)
        // Below what keeps the list narrow in the focused layout, because it counts even while all of this is hidden.
        wide.priority = .init(200)
        NSLayoutConstraint.activate([
            height, wide,
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            amount.leadingAnchor.constraint(equalTo: label.trailingAnchor), amount.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: amount.trailingAnchor, constant: 12),
            bar.widthAnchor.constraint(greaterThanOrEqualToConstant: 60), bar.widthAnchor.constraint(lessThanOrEqualToConstant: 180),
            bar.centerYAnchor.constraint(equalTo: centerYAnchor),
            stop.leadingAnchor.constraint(equalTo: bar.trailingAnchor, constant: 8),
            stop.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            stop.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: OperationCenter.didChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc private func update() {
        let visible = OperationCenter.shared.visible
        shown = visible.first
        isHidden = shown == nil
        height.constant = shown == nil ? 0 : 30
        guard let shown else { return }
        let progress = shown.control.progress
        var text = ""
        if progress.total > 0, !shown.control.isCancelled {
            text += " · \(progress.done.formatted(.byteCount(style: .file))) of \(progress.total.formatted(.byteCount(style: .file)))"
        }
        if visible.count > 1 { text += " · \(visible.count - 1) more" }
        label.stringValue = shown.control.isCancelled ? "Cancelling…" : shown.title
        amount.stringValue = text
        stop.setAccessibilityLabel("Cancel \(shown.title)")
        stop.isEnabled = !shown.control.isCancelled
        stop.isHidden = !shown.canStop
        // Working out how much there is, or finishing up.
        bar.fraction = progress.fraction.flatMap { $0 < 1 ? $0 : nil }
    }

    @objc private func cancel() { shown?.control.cancel() }
}
