import AppKit
import FXCore

/// Slides in above the path bar when an operation takes longer than a moment.
final class ProgressStrip: NSView {
    private let label = NSTextField(labelWithString: "")
    private let bar = NSProgressIndicator()
    private let stop = NSButton()
    private var height: NSLayoutConstraint!
    private var shown: OperationCenter.Active?

    init() {
        super.init(frame: .zero)
        label.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        bar.style = .bar
        bar.controlSize = .small
        bar.minValue = 0
        bar.maxValue = 1
        stop.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Cancel")
        stop.isBordered = false
        stop.toolTip = "Cancel"
        stop.target = self
        stop.action = #selector(cancel)
        for view in [label, bar, stop] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        height = heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            height,
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            bar.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 12),
            bar.widthAnchor.constraint(equalToConstant: 180),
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
        var text = shown.control.isCancelled ? "Cancelling…" : shown.title
        if progress.total > 0, !shown.control.isCancelled {
            text += " · \(progress.done.formatted(.byteCount(style: .file))) of \(progress.total.formatted(.byteCount(style: .file)))"
        }
        if visible.count > 1 { text += " · \(visible.count - 1) more" }
        label.stringValue = text
        stop.setAccessibilityLabel("Cancel \(shown.title)")
        stop.isEnabled = !shown.control.isCancelled
        if let fraction = progress.fraction, fraction < 1 {
            bar.isIndeterminate = false
            bar.doubleValue = fraction
        } else {
            bar.isIndeterminate = true
            bar.startAnimation(nil)
        }
    }

    @objc private func cancel() { shown?.control.cancel() }
}
