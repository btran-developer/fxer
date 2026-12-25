import AppKit
import FXCore

/// The painted sky that fills the window behind everything else.
///
/// Every cloud is drawn once for each kind of weather, and from then on only moved. Nothing here runs on its own.
final class SkyView: NSView {
    private(set) var weather = Weather.still
    /// Where text ends, measured from the top and from the left. Clouds and rain make way for it.
    var sidebarTextEnd: CGFloat = 0 { didSet { if sidebarTextEnd != oldValue { needsLayout = true } } }
    var titleEnd: CGFloat = 0 { didSet { if titleEnd != oldValue { needsLayout = true } } }
    private let gradient = CAGradientLayer()
    private let art = CALayer()
    private let rays = CAShapeLayer(), sun = CAShapeLayer(), rain = CAShapeLayer()
    private var topClouds: [(cloud: Artwork.Cloud, layer: CALayer)] = []
    private var lowClouds: [(cloud: Artwork.Cloud, layer: CALayer)] = []
    private var isWindowActive = true

    /// Rays of light over the clouds that rained: the first launch.
    private let isAfterRain: Bool

    init(weather: Weather = .still, isAfterRain: Bool = false) {
        self.weather = weather
        self.isAfterRain = isAfterRain
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        setAccessibilityElement(false)
        gradient.locations = [0, 0.55, 1]
        // The view is flipped, and with it all of its layers: y counts from the top.
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        rain.lineWidth = 1.2
        rain.lineCap = .round
        rain.fillColor = nil
        layer?.masksToBounds = true
        layer?.addSublayer(gradient)
        layer?.addSublayer(art)
        for shape in [rays, sun] { art.addSublayer(shape) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sceneryDidChange), name: Settings.sceneryDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sceneryDidChange), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        rebuild()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    // MARK: Weather

    /// Night follows the Mac, and not this window, which turns dark for a storm by day.
    static var isNight: Bool { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
    private var scenery: Scenery { Settings.shownScenery }
    /// Text on it has to be light.
    var isDark: Bool { scenery == .off ? Self.isNight : Theme.sky(weather, night: Self.isNight).isDark }

    func show(_ new: Weather) {
        guard new != weather else { return }
        weather = new
        crossFade()
        rebuild()
    }

    /// The new picture is there at once. Only the drawing takes a second to follow.
    private func crossFade() {
        guard Motion.isOn, scenery != .off, window?.isVisible == true else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Theme.weatherFade
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer?.add(fade, forKey: "weather")
    }

    @objc private func sceneryDidChange() {
        layer?.removeAnimation(forKey: kCATransition)
        rebuild()
    }

    func appearanceDidChange() { rebuild() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window { center.addObserver(self, selector: #selector(windowDidChange), name: name, object: window) }
        }
        rebuild()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        rebuild()
    }

    @objc private func windowDidChange(_ notification: Notification) {
        isWindowActive = notification.name == NSWindow.didBecomeMainNotification
        without { art.opacity = artOpacity }
    }

    private var artOpacity: Float { (scenery == .soft ? Theme.soft : 1) * (isWindowActive ? 1 : Theme.inactive) }

    // MARK: Layers

    private func without(_ change: @MainActor () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    private func rebuild() {
        without {
            let night = Self.isNight, sky = isAfterRain ? Theme.skyAfterRain(night: night) : Theme.sky(weather, night: night), scale = window?.backingScaleFactor ?? 2
            let appearance = NSAppearance(named: night ? .darkAqua : .aqua)!
            appearance.performAsCurrentDrawingAppearance {
                gradient.colors = scenery == .off ? [Theme.plainSky.cgColor, Theme.plainSky.cgColor, Theme.plainSky.cgColor] : sky.stops.map(\.cgColor)
                rays.fillColor = sky.ray.cgColor
                sun.fillColor = sky.sun?.cgColor
                rain.strokeColor = sky.streak.cgColor
            }
            art.isHidden = scenery == .off
            art.opacity = artOpacity
            rays.isHidden = weather != .clear && !isAfterRain
            sun.isHidden = weather != .clear
            rain.isHidden = isAfterRain || weather != .rain && weather != .storm

            (topClouds + lowClouds).forEach { $0.layer.removeFromSuperlayer() }
            guard scenery != .off else { topClouds = []; lowClouds = []; return }
            @MainActor func layer(_ cloud: Artwork.Cloud, _ opacity: Float) -> (Artwork.Cloud, CALayer) {
                let made = CALayer()
                made.contents = CloudPictures.picture(of: cloud, weather, night: night, scale: scale)
                made.contentsScale = scale
                made.anchorPoint = .zero
                made.bounds = CGRect(origin: .zero, size: cloud.bounds.size)
                made.opacity = opacity
                art.addSublayer(made)
                return (cloud, made)
            }
            switch weather {
            case .clear:
                topClouds = []
                lowClouds = [layer(Artwork.clearLow, 1)]
            case .rain:
                topClouds = isAfterRain ? [] : [layer(Artwork.farTop, 0.75), layer(Artwork.nearTop, 1)]
                lowClouds = [layer(Artwork.farLow, 0.7), layer(Artwork.band, 1)]
            case .storm:
                topClouds = [layer(Artwork.stormTop, 1)]
                lowClouds = [layer(Artwork.stormLow, 1)]
            case .still:
                topClouds = [layer(Artwork.stillTop, 1)]
                lowClouds = [layer(Artwork.stillLow, 1)]
            }
            rain.removeFromSuperlayer()
            art.addSublayer(rain)
            placed = nil
            arrange()
        }
    }

    override func layout() {
        super.layout()
        without { arrange() }
    }

    private struct Place: Equatable { var size: CGSize, sidebar: CGFloat, title: CGFloat }
    private var placed: Place?

    private func arrange() {
        let size = bounds.size, place = Place(size: size, sidebar: sidebarTextEnd, title: titleEnd)
        guard size.width > 0, place != placed else { return }
        placed = place
        gradient.frame = bounds
        art.frame = bounds
        guard scenery != .off else { return }

        // Low clouds sink behind the edge of the window as far as the places above them need the room.
        let top = lowClouds.map { -$0.cloud.bounds.minY }.max() ?? 0
        let sink = max(0, sidebarTextEnd + Theme.cloudGap - (size.height - top))
        for (cloud, layer) in lowClouds { layer.position = CGPoint(x: cloud.bounds.minX, y: size.height + cloud.bounds.minY + sink) }
        repeatAlongTheBottom(sink)

        // Those behind the toolbar move out to the right, or go when that takes too much of them.
        for (cloud, layer) in topClouds {
            let left = size.width + cloud.bounds.minX, over = max(0, titleEnd + Theme.cloudGap - left)
            layer.position = CGPoint(x: left + over, y: cloud.bounds.minY)
            layer.isHidden = over > cloud.bounds.width * 0.6
        }

        for shape in [rays, sun, rain] { shape.frame = bounds }
        if isAfterRain { rays.path = rayPath(size); return }
        switch weather {
        case .clear:
            rays.path = rayPath(size)
            // Beside the view picker with its three buttons.
            let middle = CGPoint(x: size.width - 178, y: 26)
            sun.path = CGPath(ellipseIn: CGRect(x: middle.x - 13, y: middle.y - 13, width: 26, height: 26), transform: nil)
            sun.isHidden = middle.x - 13 < titleEnd + Theme.cloudGap
        case .rain: rain.path = rainPath(size, low: Artwork.rainLow, top: Artwork.rainTop)
        case .storm: rain.path = rainPath(size, low: Artwork.stormRainLow, top: [])
        case .still: break
        }
    }

    /// A strip of sky shows below the sheet, however wide the window is.
    private var repeats: [CALayer] = []
    private func repeatAlongTheBottom(_ sink: CGFloat) {
        repeats.forEach { $0.removeFromSuperlayer() }
        repeats = []
        guard let last = lowClouds.last, sink < -last.cloud.bounds.minY else { return }
        let step = last.cloud.base.width - 30
        var x = last.cloud.bounds.minX + step
        while x < bounds.width {
            let copy = CALayer()
            copy.contents = last.layer.contents
            copy.contentsScale = last.layer.contentsScale
            copy.anchorPoint = .zero
            copy.bounds = last.layer.bounds
            copy.position = CGPoint(x: x, y: last.layer.position.y)
            art.insertSublayer(copy, below: last.layer)
            repeats.append(copy)
            x += step
        }
    }

    /// From beyond the top right corner to the left edge, at the heights of the design.
    private func rayPath(_ size: CGSize) -> CGPath {
        let path = CGMutablePath(), right = size.width, h = size.height / 600
        for ray in [[(right, -20), (right + 30, 60), (-40, 520 * h), (-40, 380 * h)],
                    [(right - 40, -40), (right - 25, -30), (-40, 330 * h), (-40, 290 * h)],
                    [(right + 20, 90), (right + 20, 130), (-40, 640 * h), (-40, 590 * h)]] as [[(CGFloat, CGFloat)]] {
            path.addLines(between: ray.map { CGPoint(x: $0.0, y: $0.1) })
            path.closeSubpath()
        }
        return path
    }

    /// It stands still. Streaks that would cross text are left out.
    private func rainPath(_ size: CGSize, low: [Artwork.Streak], top: [Artwork.Streak]) -> CGPath {
        let path = CGMutablePath()
        func add(_ x: CGFloat, _ y: CGFloat, _ streak: Artwork.Streak) {
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + streak.dx, y: y + streak.dy))
        }
        for streak in low where size.height + streak.y > sidebarTextEnd + 6 { add(streak.x, size.height + streak.y, streak) }
        for streak in top where size.width + streak.x + streak.dx > titleEnd + 6 { add(size.width + streak.x, streak.y, streak) }
        return path
    }

    #if DEBUG || FXER_TOOLS
    /// For the self-test: whether anything moves.
    var isMoving: Bool {
        // By the clock: behind a locked screen, animations that are over are not taken away.
        func isRunning(_ animation: CAAnimation?) -> Bool {
            guard let animation else { return false }
            return animation.beginTime == 0 || CACurrentMediaTime() < animation.beginTime + animation.duration * Double(max(1, animation.repeatCount))
        }
        func moves(_ layer: CALayer) -> Bool { layer.animationKeys()?.contains { isRunning(layer.animation(forKey: $0)) } == true || layer.sublayers?.contains(where: moves) == true }
        return layer.map(moves) ?? false
    }

    /// All that its picture depends on, in words.
    var state: String {
        "\(weather), \(bounds.size), places to \(sidebarTextEnd), title to \(titleEnd), opacity \(art.opacity), \(isWindowActive ? "active" : "not active"), night \(Self.isNight), clouds at \((topClouds + lowClouds).map(\.layer.position)), moving \(isMoving)"
    }

    /// The sky as it is on screen, at twice the size, for measuring and for pictures.
    func picture() -> NSBitmapImageRep? {
        layoutSubtreeIfNeeded()
        guard let layer, bounds.width > 0, let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext else { return nil }
        bitmap.size = bounds.size
        context.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        context.scaleBy(x: 2, y: -2)
        layer.render(in: context)
        return bitmap
    }
    #endif
}

/// Drawn once each, and shared by all windows and tabs.
enum CloudPictures {
    private static let pictures: NSCache<NSString, CGImage> = {
        let cache = NSCache<NSString, CGImage>()
        // Enough for two kinds of weather on two displays.
        cache.countLimit = 12
        return cache
    }()

    static func picture(of cloud: Artwork.Cloud, _ weather: Weather, night: Bool, scale: CGFloat) -> CGImage? {
        let key = "\(cloud.name) \(weather) \(night) \(scale)" as NSString
        if let known = pictures.object(forKey: key) { return known }
        let made = draw(cloud, Theme.sky(weather, night: night).cloud, scale: scale)
        if let made { pictures.setObject(made, forKey: key) }
        return made
    }

    static func draw(_ cloud: Artwork.Cloud, _ colours: [NSColor], scale: CGFloat) -> CGImage? {
        let area = cloud.bounds
        guard let context = CGContext(data: nil, width: Int(area.width * scale), height: Int(area.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // The shapes count y downwards.
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -area.minX, y: -area.minY)
        cloud.draw(in: context, shade: colours[0].cgColor, middle: colours[1].cgColor, light: colours[2].cgColor)
        return context.makeImage()
    }
}
