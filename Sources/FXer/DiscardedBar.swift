import AppKit
import FXCore

/// Below a difference, right after some of it was discarded: what happened, and the way back where the eyes are.
final class DiscardedBar: NSView {
    let words = NSTextField(labelWithString: ""), undo = BarButton()
    private var height: NSLayoutConstraint!
    /// Whether this can still be taken back by the next Undo.
    private var isLast: (() -> Bool)?

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        words.font = Theme.font(12, .medium)
        words.textColor = Theme.text
        words.lineBreakMode = .byTruncatingTail
        // Below the 260 with which the preview keeps its width.
        words.setContentCompressionResistancePriority(.init(200), for: .horizontal)
        undo.surface = .filled
        undo.set("Undo  ⌘Z")
        undo.setContentCompressionResistancePriority(.init(250), for: .horizontal)
        let line = LineView()
        for view in [line, words, undo] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        height = heightAnchor.constraint(equalToConstant: 0)
        let end = undo.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10)
        end.priority = .init(999)
        NSLayoutConstraint.activate([
            height, end,
            line.topAnchor.constraint(equalTo: topAnchor), line.leadingAnchor.constraint(equalTo: leadingAnchor), line.trailingAnchor.constraint(equalTo: trailingAnchor),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14), words.centerYAnchor.constraint(equalTo: topAnchor, constant: Theme.noticeBar / 2),
            undo.centerYAnchor.constraint(equalTo: words.centerYAnchor), undo.leadingAnchor.constraint(greaterThanOrEqualTo: words.trailingAnchor, constant: 8),
        ])
        isHidden = true
        NotificationCenter.default.addObserver(self, selector: #selector(lookAgain), name: OperationCenter.didChange, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        Theme.panel.setFill()
        bounds.fill()
    }

    /// - Parameters:
    ///   - isLast: whether the next Undo is about this. Without it there is nothing to take back.
    func show(_ text: String, isLast: (() -> Bool)? = nil, onUndo: (() -> Void)? = nil) {
        words.stringValue = text
        self.isLast = isLast
        undo.onClick = onUndo
        undo.isHidden = onUndo == nil
        (isHidden, height.constant) = (false, Theme.noticeBar)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    func hide() {
        (isHidden, height.constant) = (true, 0)
        isLast = nil
        undo.onClick = nil
    }

    /// Undone, or something else was done since.
    @objc private func lookAgain() { if let isLast, !isLast() { hide() } }
}
