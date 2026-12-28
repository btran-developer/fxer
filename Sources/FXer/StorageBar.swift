import AppKit
import FXCore

/// How a kind is painted: its colour, or stripes for what FXer didn't look into.
enum KindPaint {
    /// - Parameter strength: less than one while another kind is chosen.
    static func fill(_ kind: StorageKind, _ area: NSRect, corner: CGFloat, strength: CGFloat = 1) {
        let shape = NSBezierPath(roundedRect: area, xRadius: min(corner, area.width / 2), yRadius: min(corner, area.height / 2))
        guard kind == .notLookedInto else {
            Theme.colour(of: kind).withAlphaComponent(strength).setFill()
            return shape.fill()
        }
        Theme.betweenStripes.withAlphaComponent(strength).setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        Theme.colour(of: kind).withAlphaComponent(strength).setStroke()
        let lines = NSBezierPath()
        lines.lineWidth = 1.2
        for x in stride(from: area.minX - area.height, to: area.maxX, by: 4.5) {
            lines.move(to: NSPoint(x: x, y: area.maxY))
            lines.line(to: NSPoint(x: x + area.height, y: area.minY))
        }
        lines.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// The colour of a kind before its name.
final class Swatch: NSView {
    var kind = StorageKind.everythingElse { didSet { if kind != oldValue { needsDisplay = true } } }
    /// On a chosen row it has an outline, because blue on blue would be lost.
    var isOnAccent = false { didSet { if isOnAccent != oldValue { needsDisplay = true } } }

    /// As the large bar is, so that stripes lean the same way.
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if isOnAccent {
            Theme.onAccent.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
        }
        KindPaint.fill(kind, bounds.insetBy(dx: 1.5, dy: 1.5), corner: 3)
    }
}

/// In a row: how large it is beside the largest, in the colours of what is in it.
final class RowBar: NSView {
    private var parts: [(kind: StorageKind, size: Int64)] = []
    private var share = 0.0
    var isOnAccent = false { didSet { if isOnAccent != oldValue { needsDisplay = true } } }

    /// - Parameter share: of the longest there is.
    func show(_ parts: [(kind: StorageKind, size: Int64)], share: Double) {
        (self.parts, self.share) = (parts, share)
        needsDisplay = true
    }

    /// With the room for an outline all around.
    static let edge: CGFloat = 1.5

    override func draw(_ dirtyRect: NSRect) {
        let area = bounds.insetBy(dx: Self.edge, dy: Self.edge)
        let shown = StorageLayout.row(parts, width: area.width * share)
        guard let last = shown.last else { return }
        if isOnAccent {
            Theme.onAccent.setFill()
            let all = NSRect(x: area.minX, y: area.minY, width: last.x + last.width, height: area.height).insetBy(dx: -Self.edge, dy: -Self.edge)
            NSBezierPath(roundedRect: all, xRadius: 3, yRadius: 3).fill()
        }
        for part in shown { KindPaint.fill(part.kind, NSRect(x: area.minX + part.x, y: area.minY, width: part.width, height: area.height), corner: 2) }
    }
}

/// The large bar above the lists: a part for each kind, which can be clicked. What is empty is free, or not counted yet.
final class StorageBar: NSView {
    struct Piece: Equatable {
        /// Nil for what is free.
        let kind: StorageKind?
        let share: Double
        /// For the tooltip and VoiceOver.
        let words: String
    }

    var onPick: ((StorageKind) -> Void)?
    private var pieces: [Piece] = []
    private(set) var parts: [StorageLayout.Part] = []
    private var chosen: StorageKind?
    private(set) var elements: [PartElement] = []

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Space by kind")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    func show(_ new: [Piece], chosen kind: StorageKind?) {
        guard new != pieces || kind != chosen else { return }
        (pieces, chosen) = (new, kind)
        arrange()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        arrange()
    }

    /// Where the free part begins and ends, and whatever else is in the bar.
    func area(of piece: Piece) -> NSRect {
        guard let kind = piece.kind else {
            let from = parts.last.map { $0.x + $0.width + 2 } ?? 0
            return NSRect(x: from, y: 0, width: max(0, bounds.width - from), height: bounds.height)
        }
        return parts.first { $0.kind == kind }.map { NSRect(x: $0.x, y: 0, width: $0.width, height: bounds.height) } ?? .zero
    }

    private func arrange() {
        parts = StorageLayout.bar(pieces.compactMap { piece in piece.kind.map { ($0, piece.share) } }, width: bounds.width)
        removeAllToolTips()
        // The same element for the same part, so that VoiceOver stays where it is while the bar grows.
        let known = elements
        elements = pieces.map { piece in
            let element = known.first { $0.kind == piece.kind } ?? PartElement(piece.kind, in: self)
            let area = area(of: piece)
            element.setAccessibilityLabel(piece.words)
            element.frame = area
            if element.superview == nil { addSubview(element) }
            element.setAccessibilitySelected(piece.kind != nil && piece.kind == chosen)
            if area.width > 0 { addToolTip(area, owner: self, userData: nil) }
            return element
        }
        for old in known where !elements.contains(old) { old.removeFromSuperview() }
        needsDisplay = true
    }

    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String { piece(at: point)?.words ?? "" }

    private func piece(at point: NSPoint) -> Piece? {
        // The gaps belong to the part before them.
        let kind = parts.last { point.x >= $0.x }.flatMap { $0 == parts.last && point.x > $0.x + $0.width + 1 ? nil : $0.kind }
        return pieces.first { $0.kind == kind }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).addClip()
        Theme.page.setFill()
        bounds.fill()
        let from = parts.last.map { $0.x + $0.width + 2 } ?? 0
        Theme.wash.setFill()
        NSBezierPath(roundedRect: NSRect(x: from, y: 0, width: max(0, bounds.width - from), height: bounds.height), xRadius: 2, yRadius: 2).fill()
        for part in parts {
            KindPaint.fill(part.kind, NSRect(x: part.x, y: 0, width: part.width, height: bounds.height), corner: 2, strength: chosen == nil || chosen == part.kind ? 1 : Theme.unchosenKind)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if let kind = piece(at: convert(event.locationInWindow, from: nil))?.kind { onPick?(kind) }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { false }

    /// One part, for VoiceOver. Clicks go through it to the bar.
    final class PartElement: NSView {
        let kind: StorageKind?
        private weak var bar: StorageBar?

        init(_ kind: StorageKind?, in bar: StorageBar) {
            (self.kind, self.bar) = (kind, bar)
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityRole(kind == nil ? .staticText : .button)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func accessibilityPerformPress() -> Bool {
            guard let kind, let bar else { return false }
            bar.onPick?(kind)
            return true
        }
    }
}
