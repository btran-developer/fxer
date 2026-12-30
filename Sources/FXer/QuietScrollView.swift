import AppKit

/// Scroll bars only while scrolling, whatever mouse is connected, and a soft fade where there is more to see.
/// Whoever chose "Always" in System Settings gets them always.
final class QuietScrollView: NSScrollView {
    private static var wanted: NSScroller.Style { UserDefaults.standard.string(forKey: "AppleShowScrollBars") == "Always" ? .legacy : .overlay }
    private let fades: [NSRectEdge: EdgeFade] = [.minY: EdgeFade(.minY), .maxY: EdgeFade(.maxY), .minX: EdgeFade(.minX), .maxX: EdgeFade(.maxX)]

    /// What the content fades into.
    var fadeColour: NSColor = Theme.page { didSet { fades.values.forEach { $0.colour = fadeColour } } }

    /// Where the page behind is glass and has no colour of its own, the content itself gets fainter.
    var fadesByMask = false
    fileprivate var mask: CAGradientLayer?

    /// As strong as it gets as soon as anything is hidden there. For a few lines of words, where a weak one leaves a line that looks cut through.
    var fadesAtOnce = false
    /// Of a round shape that it is in, which the fades must not make square.
    var corner: CGFloat = 0 { didSet { fades.values.forEach { $0.corner = corner } } }

    /// Inside another one, which goes on scrolling up and down when the pointer is over this.
    var passesUp = false

    override func scrollWheel(with event: NSEvent) {
        if passesUp, abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) { nextResponder?.scrollWheel(with: event) } else { super.scrollWheel(with: event) }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        hasVerticalScroller = true
        autohidesScrollers = true
        super.scrollerStyle = Self.wanted
        for fade in fades.values { addSubview(fade, positioned: .above, relativeTo: contentView) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// AppKit sets this again when a mouse comes or goes, or the setting changes.
    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = Self.wanted }
    }

    override func tile() {
        super.tile()
        let area = contentView.frame, insets = contentView.contentInsets, size = Theme.fade
        // AppKit may keep some room at the bottom. Content shows there all the same, so the fade goes to the very edge.
        let top = area.minY + insets.top, height = max(0, area.height - insets.top)
        fades[.minY]?.frame = NSRect(x: area.minX, y: top, width: area.width, height: size)
        fades[.maxY]?.frame = NSRect(x: area.minX, y: top + height - size, width: area.width, height: size)
        fades[.minX]?.frame = NSRect(x: area.minX, y: top, width: size, height: height)
        fades[.maxX]?.frame = NSRect(x: area.maxX - size, y: top, width: size, height: height)
        coverHeader()
        updateFades()
    }

    private lazy var cover = HeaderCover()

    /// Behind a table's titles AppKit puts a grey of its own, which at night is a band across the sheet.
    private func coverHeader() {
        guard let titles = (documentView as? NSTableView)?.headerView?.superview, titles.superview === self else {
            // Without titles it would cover the first row.
            if cover.superview != nil { cover.removeFromSuperview() }
            return
        }
        if cover.frame != titles.frame { cover.frame = titles.frame }
        let views = subviews
        if let own = views.firstIndex(of: cover), let index = views.firstIndex(of: titles), own == index - 1 { return }
        addSubview(cover, positioned: .below, relativeTo: titles)
    }

    override func reflectScrolledClipView(_ clip: NSClipView) {
        super.reflectScrolledClipView(clip)
        updateFades()
    }

    /// How much there is beyond each edge.
    var beyond: [NSRectEdge: CGFloat] {
        guard let document = documentView else { return [:] }
        let shown = contentView.bounds, insets = contentView.contentInsets, all = document.frame
        return [.minY: shown.minY + insets.top - all.minY, .maxY: all.maxY - shown.maxY,
                .minX: hasHorizontalScroller ? shown.minX - all.minX : 0, .maxX: hasHorizontalScroller ? all.maxX - shown.maxX : 0]
    }

    /// Of the fade, from 0 to 1.
    func strength(at edge: NSRectEdge) -> CGFloat { fades[edge]?.alphaValue ?? 0 }

    private func updateFades() {
        let beyond = beyond
        if fadesByMask { return updateMask(beyond) }
        for (edge, fade) in fades {
            let hidden = max(0, (beyond[edge] ?? 0) - 1), strength = fadesAtOnce ? (hidden > 0 ? 1 : 0) : min(1, hidden / Theme.fade)
            if fade.alphaValue != strength { fade.alphaValue = strength }
        }
    }
}

extension QuietScrollView {
    fileprivate func updateMask(_ beyond: [NSRectEdge: CGFloat]) {
        wantsLayer = true
        guard let layer, bounds.height > 0 else { return }
        let mask = mask ?? CAGradientLayer()
        self.mask = mask
        let isFlipped = layer.contentsAreFlipped()
        let top = contentView.contentInsets.top / bounds.height, step = Theme.fade / bounds.height
        func colour(_ edge: NSRectEdge) -> CGColor { CGColor(gray: 0, alpha: 1 - min(1, max(0, (beyond[edge] ?? 0) - 1) / Theme.fade)) }
        let solid = CGColor(gray: 0, alpha: 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = layer.bounds
        mask.startPoint = CGPoint(x: 0.5, y: isFlipped ? 0 : 1)
        mask.endPoint = CGPoint(x: 0.5, y: isFlipped ? 1 : 0)
        mask.colors = [colour(.minY), solid, solid, colour(.maxY)]
        mask.locations = [top, top + step, 1 - step, 1].map { NSNumber(value: Double($0)) }
        layer.mask = mask
        CATransaction.commit()
    }
}

private final class HeaderCover: NSView {
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = Theme.page.cgColor }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class EdgeFade: NSView {
    private let edge: NSRectEdge
    var colour = Theme.page { didSet { needsDisplay = true } }
    var corner: CGFloat = 0 { didSet { needsDisplay = true } }

    init(_ edge: NSRectEdge) {
        self.edge = edge
        super.init(frame: .zero)
        alphaValue = 0
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        // From the colour at the edge to nothing further in. Angles are counted as in a view that isn't flipped, so down is up.
        let angle: CGFloat = switch edge {
        case .minY: 90
        case .maxY: -90
        case .minX: 0
        default: 180
        }
        if corner > 0 {
            // Round at its own edge only: the shape goes on beyond the other one.
            let more = 2 * corner
            let whole: NSRect = switch edge {
            case .minY: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height + more)
            case .maxY: NSRect(x: 0, y: -more, width: bounds.width, height: bounds.height + more)
            case .minX: NSRect(x: 0, y: 0, width: bounds.width + more, height: bounds.height)
            default: NSRect(x: -more, y: 0, width: bounds.width + more, height: bounds.height)
            }
            NSBezierPath(roundedRect: whole, xRadius: corner, yRadius: corner).addClip()
        }
        NSGradient(starting: colour, ending: colour.withAlphaComponent(0))?.draw(in: bounds, angle: angle)
    }
}
