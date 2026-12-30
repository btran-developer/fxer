import AppKit
import FXCore

/// Below the narrow list: what can be done with it, in words. It has no height while there is nothing to do.
///
/// Keep is always the lowest line, and what comes and goes is above it. So it stays below the pointer while somebody goes through the files, and the files themselves never move.
final class ReviewFoot: NSView {
    /// How many are selected, where nothing else is beside the last line.
    let count = NSTextField(labelWithString: "")
    /// In the lowest line, those above it, and what stands at the right of the first of these.
    private var last: [BarButton] = [], above: [BarButton] = [], remove: BarButton?
    private(set) var height: NSLayoutConstraint!
    static let side: CGFloat = 12, gap: CGFloat = 6
    var onHeight: (() -> Void)?

    init() {
        super.init(frame: .zero)
        count.font = Theme.digits(11)
        count.textColor = Theme.secondary
        addSubview(count)
        height = heightAnchor.constraint(equalToConstant: 0)
        height.isActive = true
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    var isEmpty: Bool { height.constant == 0 }

    /// - Parameters:
    ///   - last: for the lowest line.
    ///   - remove: at the right end of the first of the others, which is about comments.
    func take(last: [BarButton], above: [BarButton], remove: BarButton) {
        (self.last, self.above, self.remove) = (last, above, remove)
        for button in above + [remove] + last {
            button.translatesAutoresizingMaskIntoConstraints = true
            addSubview(button)
        }
        place()
    }

    func empty() {
        for button in last + above + [remove].compactMap(\.self) where button.superview === self { button.removeFromSuperview() }
        (last, above, remove) = ([], [], nil)
        place()
    }

    func show(count text: String) {
        count.stringValue = text
        place()
    }

    override func setFrameSize(_ size: NSSize) {
        let isOther = size.width != frame.width
        super.setFrameSize(size)
        if isOther { place() }
    }

    func place() {
        let room = bounds.width - 2 * Self.side, high = Theme.buttonHeight, last = last.filter { !$0.isHidden }, above = above.filter { !$0.isHidden }, remove = remove.flatMap { $0.isHidden ? nil : $0 }
        guard room > 0 else { return }
        var y: CGFloat = 8, end: CGFloat = 0
        for (index, line) in [above, last].enumerated() where !line.isEmpty {
            // The words of a button without a shape end where the other lines do.
            let beside = index == 0 ? remove.map { $0.intrinsicContentSize.width - BarButton.air + Self.gap } ?? 0 : 0
            let places = ButtonLines.place(line.map(\.intrinsicContentSize.width), height: high, gap: Self.gap, in: room - beside)
            for (button, place) in zip(line, places) {
                button.frame = place.offsetBy(dx: Self.side - (button.surface == .none && place.minX == 0 ? BarButton.air : 0), dy: y)
            }
            if index == 0, let remove { remove.frame = NSRect(x: Self.side + room - beside + Self.gap, y: y, width: remove.intrinsicContentSize.width, height: high) }
            let low = places.map(\.maxY).max() ?? 0
            end = places.filter { $0.maxY == low }.map(\.maxX).max() ?? 0
            if index == 0, let remove, remove.frame.maxY == y + low { end = room }
            y += low + Self.gap
        }
        let isEmpty = y == 8, size = count.intrinsicContentSize
        count.isHidden = isEmpty || end + Self.gap + size.width > room + 0.01
        if !isEmpty { count.frame = count.frame(forAlignmentRect: NSRect(x: Self.side + room - size.width, y: (y - Self.gap - (high + size.height) / 2).rounded(), width: size.width, height: size.height)) }
        let wanted = isEmpty ? 0 : y - Self.gap + 8
        if height.constant != wanted {
            height.constant = wanted
            onHeight?()
        }
    }
}
