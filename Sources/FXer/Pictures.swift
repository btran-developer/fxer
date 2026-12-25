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

    /// A cloud with a ray of light, where there is nothing to list.
    static let clearSkies: NSImage = NSImage(size: NSSize(width: 132, height: 78), flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        for ray in [[(100, 0), (124, 0), (62, 78), (24, 78)], [(84, 0), (91, 0), (14, 70), (2, 70)]] as [[(CGFloat, CGFloat)]] {
            context.addLines(between: ray.map { CGPoint(x: $0.0, y: $0.1) })
            context.closePath()
        }
        context.setFillColor(Theme.messageRay.cgColor)
        context.fillPath()
        guard let cloud = CloudPictures.colour(Artwork.stillTop, Theme.messageCloud) else { return true }
        let size = Artwork.stillTop.bounds.size
        // Pictures count y upwards.
        context.translateBy(x: 0, y: 78)
        context.scaleBy(x: 1, y: -1)
        context.draw(cloud, in: CGRect(x: 66 - size.width / 2, y: 34 - size.height / 2, width: size.width, height: size.height))
        return true
    }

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

    override var intrinsicContentSize: NSSize { NSSize(width: 180, height: 6) }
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
