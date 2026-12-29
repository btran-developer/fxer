import AppKit
import FXCore

/// A small arrow at the end of each change in a difference, always there, because nobody looks for what can't be seen.
/// It lies over the code and lets everything through but the arrows.
final class DiscardArrows: NSView {
    /// A change, where it shows, and what it lies on.
    struct Change {
        let lines: ClosedRange<Int>
        let top: CGFloat, bottom: CGFloat
        let tint: NSColor
    }

    var onPick: ((ClosedRange<Int>) -> Void)?
    /// The change whose arrow the pointer is on.
    var onPoint: ((ClosedRange<Int>?) -> Void)?
    private(set) var arrows: [DiscardArrow] = []

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    /// Those on show. One that stays keeps its button, or the pointer would be on nothing for a moment.
    func show(_ changes: [Change]) {
        var known = Dictionary(arrows.map { ($0.lines, $0) }) { $1 }
        arrows = changes.map { change in
            let arrow = known.removeValue(forKey: change.lines) ?? make(change.lines)
            arrow.lie(on: change.tint)
            place(arrow, change)
            return arrow
        }
        for arrow in known.values {
            if arrow.isPointed { onPoint?(nil) }
            arrow.removeFromSuperview()
        }
    }

    private func make(_ lines: ClosedRange<Int>) -> DiscardArrow {
        let arrow = DiscardArrow(lines)
        arrow.onPick = { [weak self] in self?.onPick?(lines) }
        arrow.onPoint = { [weak self, weak arrow] in
            guard let self, let arrow else { return }
            setPlace(arrow)
            onPoint?(arrow.isPointed ? lines : nil)
        }
        addSubview(arrow)
        return arrow
    }

    /// In the first line, and at the top while that is out of sight.
    private func place(_ arrow: DiscardArrow, _ change: Change) {
        arrow.middle = max(min(max(change.top, 0), change.bottom - CodeView.lineHeight), change.top) + CodeView.lineHeight / 2
        setPlace(arrow)
    }

    private func setPlace(_ arrow: DiscardArrow) {
        let size = arrow.fittingSize, new = NSRect(x: bounds.width - Theme.arrowMargin - size.width, y: (arrow.middle - size.height / 2).rounded(), width: size.width, height: size.height)
        if arrow.frame != new { arrow.frame = new }
    }
}

/// Says what it does as soon as the pointer is on it.
final class DiscardArrow: NSButton, Repaintable {
    let lines: ClosedRange<Int>
    var onPick: (() -> Void)?, onPoint: (() -> Void)?
    fileprivate var middle: CGFloat = 0
    private var tint = Theme.page
    private(set) var isPointed = false

    init(_ lines: ClosedRange<Int>) {
        self.lines = lines
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.cornerRadius = Theme.pillCorner + 1
        imageHugsTitle = true
        // From the keyboard there is the command in the menu. These come and go while somebody scrolls.
        refusesFirstResponder = true
        toolTip = "Discard this change. You can undo it"
        setAccessibilityLabel(lines.count == 1 ? "Discard this change, 1 line" : "Discard this change, \(lines.count) lines")
        target = self
        action = #selector(picked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
        write()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    // In the preview panel, the background moves the window.
    override var mouseDownCanMoveWindow: Bool { false }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    func lie(on colour: NSColor) {
        guard colour !== tint else { return }
        tint = colour
        repaint()
    }

    private func write() {
        image = NSImage(systemSymbolName: Theme.Icon.discard, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold))
        contentTintColor = isPointed ? Theme.text : Theme.secondary
        imagePosition = isPointed ? .imageLeading : .imageOnly
        attributedTitle = NSAttributedString(string: isPointed ? "Discard" : "", attributes: [.font: Theme.font(11, .semibold), .foregroundColor: Theme.text])
        repaint()
    }

    override var fittingSize: NSSize {
        guard isPointed else { return NSSize(width: 20, height: CodeView.lineHeight) }
        return NSSize(width: ceil(attributedTitle.size().width) + 32, height: CodeView.lineHeight + 2)
    }

    /// The code can go on below it, so it is never see-through.
    func repaint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = (isPointed ? Theme.page : tint).cgColor
            layer?.borderWidth = isPointed ? 1 : 0
            layer?.borderColor = Theme.line.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); repaint() }
    override func mouseEntered(with event: NSEvent) { point(true) }
    override func mouseExited(with event: NSEvent) { point(false) }

    func point(_ isPointed: Bool) {
        guard isPointed != self.isPointed else { return }
        self.isPointed = isPointed
        write()
        onPoint?()
    }

    @objc private func picked() { onPick?() }
}
