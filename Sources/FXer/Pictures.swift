import AppKit
import FXCore

/// Small pictures of our own. Each asks for its colours as it is drawn, so it follows light and dark.
enum Pictures {
    /// On a square of 20, like the icons of files.
    static let folder = folder(Theme.folder)
    static let chosenFolder = folder(Theme.chosenFolder)

    private static func folder(_ colours: (back: NSColor, front: NSColor, light: NSColor)) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 20), flipped: true) { area in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.scaleBy(x: area.width / 20, y: area.height / 20)
            context.translateBy(x: 0, y: 1.5)
            let back = CGMutablePath()
            back.addRoundedRect(in: CGRect(x: 1, y: 2, width: 9, height: 8), cornerWidth: 1.5, cornerHeight: 1.5)
            back.addRoundedRect(in: CGRect(x: 1, y: 4, width: 18, height: 10), cornerWidth: 1.5, cornerHeight: 1.5)
            context.addPath(back)
            context.setFillColor(colours.back.cgColor)
            context.fillPath(using: .winding)
            let front = CGPath(roundedRect: CGRect(x: 1, y: 6.5, width: 18, height: 9), cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
            context.addPath(front)
            context.setFillColor(colours.front.cgColor)
            context.fillPath()
            context.addPath(front)
            context.clip()
            context.addLines(between: [CGPoint(x: 11, y: 6.5), CGPoint(x: 16, y: 6.5), CGPoint(x: 9, y: 15.5), CGPoint(x: 4, y: 15.5)])
            context.setFillColor(colours.light.withAlphaComponent(0.75).cgColor)
            context.fillPath()
            return true
        }
        return image
    }

    private static var skies: [WindowTheme: NSImage] = [:]
    /// A cloud with soft light falling through, where there is nothing to list. Another picture in each theme, so that SwiftUI sees the change.
    static var clearSkies: NSImage {
        let theme = Look.shared.theme, made = skies[theme] ?? makeSkies()
        skies[theme] = made
        return made
    }

    private static func makeSkies() -> NSImage { NSImage(size: NSSize(width: 148, height: 88), flipped: false) { area in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        let space = CGColorSpace(name: CGColorSpace.sRGB)!, options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        let ray = Theme.messageRay.usingColorSpace(.sRGB)!
        func gradient(_ strengths: [CGFloat]) -> CGGradient? { CGGradient(colorsSpace: space, colors: strengths.map { ray.withAlphaComponent($0).cgColor } as CFArray, locations: nil) }
        // Two shafts beside each other, across the light, that end softly on all sides.
        if let across = gradient([0, 0.7, 0.7, 0, 0, 1, 1, 1, 0]), let along = gradient([0, 0.9, 1, 0.9, 0]) {
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.drawLinearGradient(across, start: CGPoint(x: 40, y: 72), end: CGPoint(x: 100, y: 12), options: options)
            context.setBlendMode(.destinationIn)
            context.drawLinearGradient(along, start: CGPoint(x: 0, y: area.maxY), end: .zero, options: options)
            context.drawLinearGradient(along, start: .zero, end: CGPoint(x: area.maxX, y: 0), options: options)
            context.endTransparencyLayer()
        }
        let cloud = Artwork.rainNear, size = cloud.bounds.size, share = 0.36
        if let picture = CloudPictures.colour(cloud, Theme.messageCloud) {
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: area.midX - size.width * share / 2, y: area.midY - size.height * share / 2, width: size.width * share, height: size.height * share))
        }
        return true
    } }

    /// With a little air on its right, for a button whose words follow.
    static func beforeWords(_ image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        let made = NSImage(size: NSSize(width: image.size.width + 3, height: image.size.height), flipped: false) { _ in
            image.draw(in: NSRect(origin: .zero, size: image.size))
            return true
        }
        return made
    }

    static func symbol(_ name: String, size: CGFloat, _ colours: [NSColor]) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: .semibold).applying(.init(paletteColors: colours)))
    }
}

/// Progress as a round bar in the colour of a chosen row.
final class RoundBar: NSView {
    /// Nil while there is no telling how far it is.
    var fraction: Double? { didSet { if fraction != oldValue { needsLayout = true; update() } } }
    private let fill = CALayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 3
        layer?.masksToBounds = true
        fill.cornerRadius = 3
        layer?.addSublayer(fill)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
        setAccessibilityLabel("Progress")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 6) }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = Theme.line.cgColor
        fill.backgroundColor = Theme.accentLine.cgColor
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func layout() { super.layout(); update() }
    override func viewDidHide() { super.viewDidHide(); fill.removeAllAnimations() }

    private func update() {
        setAccessibilityValue(fraction.map { NSNumber(value: $0) })
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = CGRect(x: 0, y: 0, width: bounds.width * (fraction.map { max(0.03, $0) } ?? 0.3), height: bounds.height)
        CATransaction.commit()
        if fraction == nil, Motion.isOn, !isHiddenOrHasHiddenAncestor {
            guard fill.animation(forKey: "run") == nil else { return }
            let run = CABasicAnimation(keyPath: "position.x")
            run.byValue = bounds.width * 0.7
            run.duration = 1.1
            run.autoreverses = true
            run.repeatCount = .infinity
            run.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fill.add(run, forKey: "run")
        } else {
            fill.removeAnimation(forKey: "run")
        }
    }
}
