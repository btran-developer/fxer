import AppKit

/// The file's name and a few facts about it, on one line. When it is tight, the fact that says the most stays, such as how many lines
/// changed, and the name loses its middle. All of it is in the tooltip.
final class PreviewHeading: NSView {
    let title = NSTextField(labelWithString: ""), detail = NSTextField(labelWithString: "")
    /// The second one matters most: how many lines there are, or changed.
    var facts: [String] = [] {
        didSet {
            detail.toolTip = facts.joined(separator: "  ·  ")
            detail.setAccessibilityLabel(detail.toolTip)
            needsLayout = true
        }
    }
    private static let gap: CGFloat = 8

    init() {
        super.init(frame: .zero)
        title.font = Theme.font(12.5, .semibold)
        title.lineBreakMode = .byTruncatingMiddle
        detail.font = Theme.font(11.5)
        detail.textColor = Theme.secondary
        detail.lineBreakMode = .byTruncatingTail
        for label in [title, detail] { addSubview(label) }
        setContentHuggingPriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        func width(_ text: String) -> CGFloat {
            detail.stringValue = text
            return text.isEmpty ? 0 : detail.intrinsicContentSize.width.rounded(.up)
        }
        let all = facts.joined(separator: "  ·  "), short = facts.count > 1 ? facts[1] : facts.first ?? ""
        let name = title.intrinsicContentSize.width.rounded(.up)
        var room: CGFloat = 0
        for (text, least) in [(all, 200), (short, 70), ("", 0)] as [(String, CGFloat)] {
            room = width(text)
            if bounds.width - (room > 0 ? room + Self.gap : 0) >= min(name, least) { break }
        }
        let left = min(name, bounds.width - (room > 0 ? room + Self.gap : 0))
        let size = title.intrinsicContentSize
        let y = ((bounds.height - size.height) / 2).rounded()
        title.frame = title.frame(forAlignmentRect: NSRect(x: 0, y: y, width: max(0, left), height: size.height))
        detail.isHidden = room == 0
        let line = y + title.firstBaselineOffsetFromTop - detail.firstBaselineOffsetFromTop
        detail.frame = detail.frame(forAlignmentRect: NSRect(x: left + Self.gap, y: line, width: room, height: detail.intrinsicContentSize.height))
    }
}
