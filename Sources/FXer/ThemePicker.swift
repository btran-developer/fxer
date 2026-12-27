import AppKit
import FXCore
import SwiftUI

/// What the sky shows and the colours of everything, chosen by its picture.
struct ThemePicker: View {
    // As in `SceneryPicker`: `body` reads only its own state.
    @State private var theme = Settings.theme
    @State private var scenery = Settings.scenery

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Theme").accessibilityHidden(true)
            Choice(theme: theme, scenery: scenery).frame(width: ThemeChoice.size.width, height: ThemeChoice.size.height)
        }
        // The menu has both, too.
        .onReceive(NotificationCenter.default.publisher(for: Settings.themeDidChange)) { _ in theme = Settings.theme }
        .onReceive(NotificationCenter.default.publisher(for: Settings.sceneryDidChange)) { _ in scenery = Settings.scenery }
    }

    private struct Choice: NSViewRepresentable {
        let theme: WindowTheme, scenery: Scenery
        func makeNSView(context: Context) -> ThemeChoice { ThemeChoice(theme, scenery) }
        func updateNSView(_ view: ThemeChoice, context: Context) { view.show(theme, scenery) }
    }
}

/// Three radio buttons beside each other. AppKit takes those with one action in one view for a group: the arrow keys go from one to the next.
final class ThemeChoice: NSView {
    static let size = NSSize(width: 452, height: 118)
    let buttons = WindowTheme.allCases.map { ThemeButton($0) }

    init(_ theme: WindowTheme, _ scenery: Scenery) {
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        let width = ThemeButton.picture.width + 2 * ThemeButton.ring, gap = (Self.size.width - width * CGFloat(buttons.count)) / CGFloat(buttons.count - 1)
        for (index, button) in buttons.enumerated() {
            button.frame = NSRect(x: (CGFloat(index) * (width + gap)).rounded(), y: 0, width: width, height: Self.size.height)
            button.target = self
            button.action = #selector(pick)
            addSubview(button)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
        setAccessibilityLabel("Theme")
        show(theme, scenery)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { Self.size }

    func show(_ theme: WindowTheme, _ scenery: Scenery) {
        for button in buttons {
            button.state = button.theme == theme ? .on : .off
            button.scenery = scenery
        }
    }

    @objc private func pick(_ sender: ThemeButton) { Settings.theme = sender.theme }
}

/// A small window as it looks in that theme, and the name below it.
final class ThemeButton: NSButton {
    nonisolated static let picture = CGSize(width: 138, height: 90)
    static let ring: CGFloat = 4
    let theme: WindowTheme
    var scenery = Scenery.full { didSet { if scenery != oldValue { load() } } }
    private var shown: ThemePicture?
    /// Nil until it is painted.
    private(set) var painted: CGImage?

    init(_ theme: WindowTheme) {
        self.theme = theme
        super.init(frame: .zero)
        setButtonType(.radio)
        title = theme.title
        isBordered = false
        setAccessibilityRole(.radioButton)
        setAccessibilityLabel(theme.title)
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// AppKit takes a click on a radio button only where it would draw its own ring and title: a strip in the middle of the picture, as long as the name.
    private final class Whole: NSButtonCell {
        override func hitTest(for event: NSEvent, in cellFrame: NSRect, of controlView: NSView) -> NSCell.HitResult {
            cellFrame.contains(controlView.convert(event.locationInWindow, from: nil)) ? [.contentArea, .trackableArea] : []
        }
    }
    override class var cellClass: AnyClass? { get { Whole.self } set {} }

    override var isFlipped: Bool { true }
    override var state: NSControl.StateValue { didSet { needsDisplay = true } }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); load() }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); load() }

    private func load() {
        let wanted = ThemePicture(theme: theme, night: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, scenery: scenery)
        needsDisplay = true
        guard wanted != shown else { return }
        shown = wanted
        Task {
            let made = await wanted.image()
            guard shown == wanted else { return }
            painted = made
            needsDisplay = true
        }
    }

    private var place: NSRect { NSRect(origin: NSPoint(x: Self.ring, y: Self.ring), size: Self.picture) }

    override func draw(_ dirtyRect: NSRect) {
        let corner = Theme.tileCorner, shape = NSBezierPath(roundedRect: place, xRadius: corner, yRadius: corner), isChosen = state == .on
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        Theme.colour(Theme.plainSky, in: theme).setFill()
        place.fill()
        if let painted { NSImage(cgImage: painted, size: Self.picture).draw(in: place, from: .zero, operation: .sourceOver, fraction: isHighlighted ? 0.85 : 1, respectFlipped: true, hints: nil) }
        NSGraphicsContext.restoreGraphicsState()
        // The chosen one has a ring, with a little air between it and the picture.
        let outline = isChosen ? NSBezierPath(roundedRect: place.insetBy(dx: -3, dy: -3), xRadius: corner + 3, yRadius: corner + 3) : shape
        outline.lineWidth = isChosen ? 2 : 1
        (isChosen ? Theme.accentLine : Theme.line).setStroke()
        outline.stroke()
        let words = NSAttributedString(string: title, attributes: [.font: Theme.font(12, isChosen ? .bold : .regular), .foregroundColor: Theme.text]), size = words.size()
        words.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: place.maxY + 5))
    }

    override var focusRingMaskBounds: NSRect { place }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: place, xRadius: Theme.tileCorner, yRadius: Theme.tileCorner).fill() }
}

/// All that the small picture depends on.
struct ThemePicture: Hashable {
    let theme: WindowTheme, night: Bool, scenery: Scenery
    private static var made: [ThemePicture: CGImage] = [:]

    /// Colours as numbers, which can go to another thread.
    private struct Colours: Sendable { var sky: [[CGFloat]] = [], sheet: [CGFloat] = [], accent: [CGFloat] = [], words: [CGFloat] = [], streak: [CGFloat] = [] }

    func image() async -> CGImage? {
        if let known = Self.made[self] { return known }
        // After the rain is best known by its clouds. The others show themselves when there is nothing to commit.
        let weather = theme == .rain ? Weather.rain : .clear, sky = Theme.sky(weather, night: night, in: theme)
        let own = { (colour: NSColor) in Theme.colour(colour, in: theme) }
        let behind = scenery == .off ? [own(Theme.plainSky)] : sky.stops, (sheet, accent, words, streak) = (own(Theme.page), own(Theme.accent), own(Theme.secondary), sky.streak)
        var colours = Colours()
        (NSAppearance(named: night ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            func parts(_ colour: NSColor) -> [CGFloat] {
                guard let made = colour.usingColorSpace(.sRGB) else { return [0, 0, 0, 0] }
                return [made.redComponent, made.greenComponent, made.blueComponent, made.alphaComponent]
            }
            colours = Colours(sky: behind.map(parts), sheet: parts(sheet), accent: parts(accent), words: parts(words), streak: parts(streak))
        }
        let art = scenery == .off ? [] : CloudPictures.makers(weather, night: night, theme)
        let image = await Self.paint(colours, art, opacity: scenery == .soft ? CGFloat(Theme.soft) : 1, rains: theme == .rain && scenery != .off)
        Self.made[self] = image
        return image
    }

    @concurrent private static func paint(_ colours: Colours, _ art: [(cloud: Artwork.Cloud, make: @Sendable () -> CGImage?)], opacity: CGFloat, rains: Bool) async -> CGImage? {
        let size = ThemeButton.picture, share: CGFloat = 0.41, space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func colour(_ parts: [CGFloat], _ alpha: CGFloat = 1) -> CGColor { CGColor(colorSpace: space, components: [parts[0], parts[1], parts[2], parts[3] * alpha]) ?? CGColor(gray: 0, alpha: 0) }
        context.interpolationQuality = .high
        context.scaleBy(x: 2, y: 2)
        if colours.sky.count == 3, let gradient = CGGradient(colorsSpace: space, colors: colours.sky.map { colour($0) } as CFArray, locations: [0, 0.55, 1]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: .zero, options: [])
        } else if let plain = colours.sky.first {
            context.setFillColor(colour(plain))
            context.fill(CGRect(origin: .zero, size: size))
        }

        // As in a window of this size, where y counts from the top, only smaller.
        let whole = CGSize(width: size.width / share, height: size.height / share)
        context.saveGState()
        context.scaleBy(x: share, y: share)
        context.setAlpha(opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        for (cloud, make) in art {
            guard let picture = make() else { continue }
            // What belongs to the top right is measured from there.
            let isTop = ["top", "rainTop"].contains(cloud.name), x = isTop ? whole.width + cloud.bounds.minX : cloud.bounds.minX, top = isTop ? cloud.bounds.minY : whole.height + cloud.bounds.minY
            context.saveGState()
            context.setAlpha(CGFloat(cloud.opacity))
            context.draw(picture, in: CGRect(x: x, y: whole.height - top - cloud.bounds.height, width: cloud.bounds.width, height: cloud.bounds.height))
            context.restoreGState()
        }
        if rains {
            for streak in Artwork.rainStreaks {
                context.move(to: CGPoint(x: streak.x, y: -streak.y))
                context.addLine(to: CGPoint(x: streak.x + streak.dx, y: -streak.y - streak.dy))
            }
            context.setLineWidth(1.2)
            context.setLineCap(.round)
            context.setStrokeColor(colour(colours.streak))
            context.strokePath()
        }
        context.endTransparencyLayer()
        context.restoreGState()

        // The sheet, with one chosen row between others.
        func bar(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat, _ fill: CGColor) {
            context.addPath(CGPath(roundedRect: CGRect(x: x, y: size.height - top - height, width: width, height: height), cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.setFillColor(fill)
            context.fillPath()
        }
        bar(60, 16, 72, 69, 5, colour(colours.sheet))
        bar(65, 35, 62, 8, 3, colour(colours.accent))
        for (top, width) in [(25, 30), (51, 42), (62, 34)] as [(CGFloat, CGFloat)] { bar(68, top, width, 3.5, 1.75, colour(colours.words, 0.5)) }
        return context.makeImage()
    }
}
