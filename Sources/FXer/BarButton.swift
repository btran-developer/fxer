import AppKit

/// Plain text until the pointer is over it, then clearly a button.
final class BarButton: NSButton, Repaintable {
    func repaint() { updateLayer() }

    var onClick: (() -> Void)?
    enum Surface { case none, outlined, filled, accent }
    /// What it lies on while the pointer is elsewhere.
    var surface = Surface.none { didSet { updateLayer(); invalidateIntrinsicContentSize() } }
    /// Without a surface: between its edge and its words.
    static let air: CGFloat = 7
    /// A circle with only a symbol in it.
    var isRound = false { didSet { if isRound != oldValue { invalidateIntrinsicContentSize() } } }
    var isOn = false { didSet { updateLayer(); setAccessibilityValue(isOn ? "on" : nil) } }
    private var isHovered = false { didSet { updateLayer() } }

    /// - Parameter active: when it answers to the pointer. In full screen, the toolbar's window never has the keyboard.
    init(_ active: NSTrackingArea.Options = .activeInKeyWindow) {
        super.init(frame: .zero)
        isBordered = false
        wantsLayer = true
        layer?.cornerCurve = .continuous
        font = Theme.font(11.5, .medium)
        imagePosition = .imageLeading
        imageHugsTitle = true
        lineBreakMode = .byTruncatingMiddle
        target = self
        action = #selector(clicked)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, active, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(_ text: String, symbol: String? = nil, colour: NSColor = Theme.text) {
        write(text, surface == .accent ? Theme.onAccent : colour == Theme.secondary || (symbol == nil && colour == Theme.accentLine) ? colour : Theme.text)
        guard let symbol else { return }
        image = Self.small(symbol)
        contentTintColor = colour
    }

    static func small(_ symbol: String) -> NSImage? { NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 9.5, weight: .bold)) }

    func open(_ menu: NSMenu?) {
        menu?.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 5 : -5), in: self)
    }

    /// With a picture that has colours of its own.
    func set(_ text: String, image picture: NSImage?, text colour: NSColor = Theme.text) {
        write(text, colour)
        image = Pictures.beforeWords(picture)
        contentTintColor = nil
    }

    private func write(_ text: String, _ colour: NSColor) {
        title = text
        setAccessibilityLabel(text)
        // AppKit goes by this one, and not by the button's own, as soon as the title has attributes.
        let style = NSMutableParagraphStyle()
        (style.lineBreakMode, style.alignment) = (lineBreakMode, alignment)
        attributedTitle = NSAttributedString(string: text, attributes: [.font: font!, .foregroundColor: colour, .paragraphStyle: style])
    }

    override var intrinsicContentSize: NSSize {
        if isRound { return NSSize(width: Theme.buttonHeight, height: Theme.buttonHeight) }
        let size = super.intrinsicContentSize
        return NSSize(width: size.width + (surface == .none ? 10 : 20), height: Theme.buttonHeight)
    }

    /// AppKit would make a drawn button higher than its neighbours when there is only a picture in it.
    override var alignmentRectInsets: NSEdgeInsets { surface == .none ? super.alignmentRectInsets : NSEdgeInsets() }

    override var wantsUpdateLayer: Bool { false }
    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.cornerRadius = surface == .none ? Theme.buttonCorner : Theme.buttonHeight / 2
            layer?.backgroundColor = (surface == .accent ? Theme.accent : isOn ? Theme.accentLine.withAlphaComponent(0.2) : isHovered ? Theme.text.withAlphaComponent(0.09) : surface == .filled ? Theme.wash : .clear).cgColor
            layer?.borderWidth = surface == .outlined ? 1 : 0
            layer?.borderColor = Theme.line.cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); updateLayer() }
    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    @objc private func clicked() { onClick?() }
}

/// Shows nothing where there is only room for half a letter.
final class YieldingLabel: NSTextField {
    override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); yield() }
    /// A row that is used again can keep its width and get other words.
    override var stringValue: String { didSet { yield() } }
    private func yield() { alphaValue = frame.width < min(60, intrinsicContentSize.width) ? 0 : 1 }
}
