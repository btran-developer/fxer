import AppKit
import FXCore

/// Beside the toolbar's buttons, on the sky: the project and the folder on show, as one button with the project's menu. Outside of projects only the
/// folder's name, and no button. The window has its title as well, for tabs, the Window menu and VoiceOver.
final class FolderHeader: NSView {
    /// Made when it opens.
    var makeMenu: (() -> NSMenu?)?
    var onLayout: (() -> Void)?
    /// To another window, or to none.
    var onMove: (() -> Void)?

    /// Below the words, as wide as all of them. In full screen the toolbar's window never has the keyboard, and the pointer lights it up there, too.
    let button = BarButton(.activeInActiveApp)
    let words = HeaderWords()
    private(set) var steps: HeaderSteps?
    private var room = widest
    private static let widest: CGFloat = 560, narrowest: CGFloat = 60, height: CGFloat = 28

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 60, height: Self.height))
        button.onClick = { [weak self] in self.map { $0.button.open($0.makeMenu?()) } }
        button.set("")
        button.imagePosition = .noImage
        button.setAccessibilityHelp("Opens a menu: the project’s folder, and its worktrees")
        addSubview(button)
        addSubview(words)
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            setContentHuggingPriority(.required, for: axis)
            setContentCompressionResistancePriority(.init(740), for: axis)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// - Parameter facts: what else there is to say about the project, for whoever points at it or can't see it.
    func show(_ new: HeaderSteps, path: String, facts: [String]) {
        toolTip = path
        button.toolTip = ([path] + facts).joined(separator: "\n")
        let project = new.project.map { SmallFile.displayable($0) }, folder = new.folder.map { SmallFile.displayable($0) }
        button.setAccessibilityLabel(([folder.map { "\($0), in \(project ?? "")" } ?? project ?? ""] + facts).joined(separator: ", "))
        guard new != steps else { return }
        steps = new
        button.isHidden = project == nil
        words.show(project: folder == nil ? nil : project, isDeep: new.isDeep, folder: folder ?? project ?? "", hasMenu: project != nil)
        words.room = room - 2 * Theme.headerEnd
        invalidateIntrinsicContentSize()
    }

    /// AppKit shortens nothing in a toolbar, so it is told how much room there is.
    func follow(_ given: CGFloat) {
        let wanted = min(max(given, Self.narrowest), Self.widest)
        guard room != wanted else { return }
        room = wanted
        words.room = room - 2 * Theme.headerEnd
        // Not at once: during layout AppKit goes on with the old width.
        RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.invalidateIntrinsicContentSize() } }
    }

    private var wanted: CGFloat { ceil(words.width + 2 * Theme.headerEnd) }
    override var intrinsicContentSize: NSSize { NSSize(width: wanted, height: Self.height) }

    override func layout() {
        super.layout()
        button.frame = NSRect(x: 0, y: 0, width: wanted, height: bounds.height)
        words.frame = bounds
        onLayout?()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // The window's own style is only right once AppKit is through with moving things.
        if window != nil { RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.onMove?() } } }
    }

    // Without a menu it moves the window, as everywhere on the sky.
    override var mouseDownCanMoveWindow: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil || button.isHidden ? nil : button }
}

/// The names in the header, with the lines between them. Drawn here and not by labels: those are moved to whole points, and count the empty space
/// beside a letter, so that a slash was nearer to one name than to the other. Each name is a text of its own, so that one that reads from right to left
/// doesn't change their order.
final class HeaderWords: NSView {
    private struct Name {
        let text: String, colour: NSColor, font: NSFont
        let line: CTLine
        /// Where the letters begin, and how wide they are.
        let start: CGFloat, width: CGFloat

        private init(_ text: String, _ colour: NSColor, _ font: NSFont, _ line: CTLine) {
            (self.text, self.colour, self.font, self.line) = (text, colour, font, line)
            let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            (start, width) = ink.isEmpty || ink.isInfinite ? (0, CTLineGetTypographicBounds(line, nil, nil, nil)) : (ink.minX, ink.width)
        }

        init(_ text: String, _ colour: NSColor, _ font: NSFont = HeaderWords.font) {
            self.init(text, colour, font, CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true])))
        }

        /// Shortened in the middle, which often takes less than there is.
        func fitting(_ room: CGFloat) -> Name {
            guard room < width - 0.5 else { return self }
            let dots = Name("…", colour, font).line
            return Name(text, colour, font, CTLineCreateTruncatedLine(line, room + start, .middle, dots) ?? dots)
        }
    }

    private static let font = Theme.title(17), quiet = Theme.besideTitle(17)
    private static let slash = NSSize(width: 6, height: 17), sign = NSSize(width: 8, height: 5)
    private var project: Name?, between: Name?, folder = Name("", Theme.onSky), hasMenu = false
    /// For the names and all that belongs to them.
    var room: CGFloat = 0 { didSet { if room != oldValue { needsDisplay = true } } }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(project name: String?, isDeep: Bool, folder current: String, hasMenu menu: Bool) {
        project = name.map { Name($0, Theme.onSkySecondary, Self.quiet) }
        between = isDeep ? Name("…", Theme.onSkySecondary, Self.quiet) : nil
        folder = Name(current, Theme.onSky)
        hasMenu = menu
        needsDisplay = true
    }

    private var signWidth: CGFloat { hasMenu ? Theme.headerSign + Self.sign.width : 0 }
    private var made: HeaderLayout {
        HeaderLayout(.init(project: project?.width ?? 0, between: between?.width ?? 0, folder: folder.width, slash: Self.slash.width + 2 * Theme.headerGap), in: room - signWidth)
    }
    var width: CGFloat { (shown.last?.place.maxX ?? Theme.headerEnd) - Theme.headerEnd + signWidth }

    /// What has room, from left to right, and where.
    private var shown: [(name: Name, place: NSRect)] {
        let made = made
        var x = Theme.headerEnd, all: [(Name, NSRect)] = []
        for (name, width) in [(project, made.project), (between, made.between), (folder, made.folder)] {
            guard let name = name?.fitting(width), width > 0 else { continue }
            all.append((name, NSRect(x: x, y: base, width: name.width, height: Self.font.capHeight)))
            x += name.width + Self.slash.width + 2 * Theme.headerGap
        }
        return all
    }

    /// The middle of the words, between that of small and of capital letters, is on one line with the pictures on the buttons beside them.
    private var base: CGFloat { ((bounds.height / 2 - (Self.font.xHeight + Self.font.capHeight) / 4) * 2).rounded() / 2 }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let shown = shown
        for (index, (name, place)) in shown.enumerated() {
            name.colour.setFill()
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: place.minX - name.start, y: place.minY)
            CTLineDraw(name.line, context)
            if index < shown.count - 1 {
                stroke([NSPoint(x: 0, y: 0), NSPoint(x: 1, y: 1)], in: NSRect(origin: NSPoint(x: place.maxX + Theme.headerGap, y: base + (Self.font.capHeight - Self.slash.height) / 2), size: Self.slash), 1.5, Theme.onSkyLine)
            } else if hasMenu {
                // In the middle of the small letters.
                stroke([NSPoint(x: 0, y: 1), NSPoint(x: 0.5, y: 0), NSPoint(x: 1, y: 1)], in: NSRect(origin: NSPoint(x: place.maxX + Theme.headerSign, y: base + (Self.font.xHeight - Self.sign.height) / 2), size: Self.sign), 1.75, Theme.onSkySecondary)
            }
        }
    }

    private func stroke(_ points: [NSPoint], in place: NSRect, _ thick: CGFloat, _ colour: NSColor) {
        let area = place.insetBy(dx: thick / 2, dy: thick / 2), line = NSBezierPath()
        for (index, point) in points.enumerated() {
            let there = NSPoint(x: area.minX + point.x * area.width, y: area.minY + point.y * area.height)
            index == 0 ? line.move(to: there) : line.line(to: there)
        }
        (line.lineWidth, line.lineCapStyle, line.lineJoinStyle) = (thick, .round, .round)
        colour.setStroke()
        line.stroke()
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }

    #if DEBUG || FXER_TOOLS
    /// As it reads.
    var said: String { shown.map(\.name.text).joined(separator: " / ") + (hasMenu ? " ⌄" : "") }
    /// Each name, its colour and its place.
    var parts: [(text: String, colour: NSColor, place: NSRect)] { shown.map { ($0.name.text, $0.name.colour, $0.place) } }
    #endif
}
