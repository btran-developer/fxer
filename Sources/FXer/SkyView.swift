import AppKit
import FXCore
import ImageIO

/// The painted sky that fills the window behind everything else.
///
/// Every cloud gets its colours once for each kind of weather, and from then on is only moved. Nothing here runs on its own.
/// After the rain is made of clouds, light and streaks. The other themes have three pictures for each weather, which follow the same rules.
final class SkyView: NSView {
    private(set) var weather = Weather.still
    /// Where text ends, measured from the top and from the left. Clouds and rain make way for it.
    var sidebarTextEnd: CGFloat = 0 { didSet { if sidebarTextEnd != oldValue { needsLayout = true } } }
    var titleEnd: CGFloat = 0 { didSet { if titleEnd != oldValue { needsLayout = true } } }
    /// Where this view is in a sky that is larger than it, from the top left.
    struct Part: Equatable { var whole: CGSize, offset: CGPoint }
    /// Nil when it shows all of it.
    var part: Part? { didSet { if part != oldValue { needsLayout = true } } }
    /// The window that says whether this one is in use, when it isn't the view's own.
    weak var subject: NSWindow? { didSet { watch() } }
    private let gradient = CAGradientLayer()
    private let art = CALayer()
    private let sun = CAShapeLayer(), rain = CAShapeLayer()
    private var beams: [(beam: Artwork.Beam, layer: CAGradientLayer)] = []
    private var topClouds: [(cloud: Artwork.Cloud, layer: CALayer)] = []
    private var lowClouds: [(cloud: Artwork.Cloud, layer: CALayer)] = []
    private var isWindowActive = true

    /// Along the bottom, as often as the window is wide.
    private var strips: [CALayer] = []
    /// Only at the first launch, where the right side shows, too.
    private var rightCloud: CALayer?

    /// The first launch: nothing at the top, and the best of what the theme has.
    private let isWelcome: Bool
    private var theme: WindowTheme { Settings.theme }
    /// Rays of light over the clouds that rained.
    private var isAfterRain: Bool { isWelcome && theme == .rain }
    private var painted: Weather { isWelcome && theme != .rain ? .clear : weather }

    init(weather: Weather = .still, isWelcome: Bool = false) {
        self.weather = weather
        self.isWelcome = isWelcome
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
        art.addSublayer(sun)
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sceneryDidChange), name: Settings.sceneryDidChange, object: nil)
        center.addObserver(self, selector: #selector(themeDidChange), name: Settings.themeDidChange, object: nil)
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
    var isDark: Bool { scenery == .off ? Self.isNight : Theme.sky(painted, night: Self.isNight, in: theme).isDark }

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

    /// Like another weather.
    @objc private func themeDidChange() {
        crossFade()
        rebuild()
    }

    func appearanceDidChange() { rebuild() }

    /// The colour that it begins with at the top.
    var topColour: NSColor { scenery == .off ? Theme.plainSky : Theme.sky(painted, night: Self.isNight, in: theme).stops[0] }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        watch()
        rebuild()
    }

    private func watch() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification] {
            center.removeObserver(self, name: name, object: nil)
            if let window = subject ?? window { center.addObserver(self, selector: #selector(windowDidChange), name: name, object: window) }
        }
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
            let night = Self.isNight, sky = isAfterRain ? Theme.skyAfterRain(night: night) : Theme.sky(painted, night: night, in: theme)
            let appearance = NSAppearance(named: night ? .darkAqua : .aqua)!
            var ray = CGColor.clear
            appearance.performAsCurrentDrawingAppearance {
                ray = sky.ray.cgColor
                gradient.colors = scenery == .off ? [Theme.plainSky.cgColor, Theme.plainSky.cgColor, Theme.plainSky.cgColor] : sky.stops.map(\.cgColor)
                sun.fillColor = sky.sun?.cgColor
                rain.strokeColor = sky.streak.cgColor
            }
            art.isHidden = scenery == .off
            art.opacity = artOpacity
            sun.isHidden = theme != .rain || weather != .clear
            rain.isHidden = theme != .rain || isAfterRain || weather != .rain && weather != .storm

            (topClouds.map(\.layer) + lowClouds.map(\.layer) + strips + beams.map(\.layer) + [rightCloud].compactMap { $0 }).forEach { $0.removeFromSuperlayer() }
            (topClouds, lowClouds, strips, beams, rightCloud) = ([], [], [], [], nil)
            guard scenery != .off else { return }

            for beam in theme != .rain ? [] : isAfterRain || weather == .clear ? Artwork.clearBeams : weather == .rain ? Artwork.rainBeams : [] {
                let made = CAGradientLayer()
                // Soft on both sides.
                let strengths: [CGFloat] = [0, 0.5, 1, 1, 0.5, 0]
                made.colors = strengths.map { ray.copy(alpha: ray.alpha * beam.strength * $0)! }
                made.locations = [0, 0.16, 0.32, 0.68, 0.84, 1]
                made.startPoint = CGPoint(x: 0.5, y: 0)
                made.endPoint = CGPoint(x: 0.5, y: 1)
                made.transform = CATransform3DMakeRotation(-Artwork.beamAngle, 0, 0, 1)
                art.insertSublayer(made, at: 0)
                beams.append((beam, made))
            }
            @MainActor func add(_ cloud: Artwork.Cloud) -> (Artwork.Cloud, CALayer) { (cloud, cloudLayer(cloud, night: night)) }
            switch weather {
            case _ where theme != .rain:
                topClouds = isWelcome ? [] : [add(Artwork.sceneTop)]
                lowClouds = [add(Artwork.air)]
            case .clear: lowClouds = [add(Artwork.clearLow)]
            case .rain:
                topClouds = isAfterRain ? [] : [add(Artwork.rainTop)]
                lowClouds = [add(Artwork.rainFar), add(Artwork.rainNear)]
                if isAfterRain { rightCloud = cloudLayer(Artwork.rainNear, night: night) }
            case .storm:
                topClouds = [add(Artwork.stormTop)]
                lowClouds = [add(Artwork.stormFar), add(Artwork.stormNear)]
            case .still:
                topClouds = [add(Artwork.stillTop)]
                lowClouds = [add(Artwork.clearLow)]
            }
            rain.removeFromSuperlayer()
            art.addSublayer(rain)
            placed = nil
            arrange()
        }
    }

    private func cloudLayer(_ cloud: Artwork.Cloud, night: Bool, as weather: Weather? = nil) -> CALayer {
        let made = CALayer()
        made.contents = CloudPictures.picture(of: cloud, weather ?? painted, night: night, theme)
        made.contentsScale = CloudPictures.scale
        made.anchorPoint = .zero
        made.bounds = CGRect(origin: .zero, size: cloud.bounds.size)
        made.opacity = cloud.opacity
        art.addSublayer(made)
        return made
    }

    override func layout() {
        super.layout()
        without { arrange() }
    }

    private struct Place: Equatable { var part: Part, sidebar: CGFloat, title: CGFloat }
    private var placed: Place?

    private func arrange() {
        // Everything below is measured in the whole sky, of which this view may show a part.
        let part = part ?? Part(whole: bounds.size, offset: .zero), size = part.whole
        let sidebarTextEnd = sidebarTextEnd + part.offset.y, titleEnd = titleEnd + part.offset.x
        let place = Place(part: part, sidebar: sidebarTextEnd, title: titleEnd)
        guard size.width > 0, place != placed else { return }
        placed = place
        let whole = CGRect(origin: CGPoint(x: -part.offset.x, y: -part.offset.y), size: size)
        gradient.frame = whole
        art.frame = whole
        guard scenery != .off else { return }

        // Low clouds sink behind the edge of the window as far as the places above them need the room. The large pictures also stay below the header, when there are no places.
        func height(_ cloud: Artwork.Cloud) -> CGFloat { max(size.height + cloud.bounds.minY, sidebarTextEnd + Theme.cloudGap, theme == .rain ? 0 : Artwork.sceneTop.bounds.height) }
        for (cloud, layer) in lowClouds { layer.position = CGPoint(x: cloud.bounds.minX, y: height(cloud)) }
        rightCloud?.position = CGPoint(x: size.width - 150 + Artwork.rainNear.bounds.minX, y: size.height + Artwork.rainNear.bounds.minY + 40)
        arrangeStrips(size.width, height(strip), bottom: size.height)

        // Those behind the toolbar move out to the right, or go when that takes too much of them.
        for (cloud, layer) in topClouds {
            let left = size.width + cloud.bounds.minX, over = max(0, titleEnd + Theme.cloudGap - left)
            layer.position = CGPoint(x: left + over, y: cloud.bounds.minY)
            layer.isHidden = over > cloud.bounds.width * 0.6
        }

        for (beam, layer) in beams {
            layer.bounds = CGRect(x: 0, y: 0, width: (size.width + size.height) * 2, height: beam.width)
            layer.position = CGPoint(x: Artwork.beamCrossing, y: beam.middle * size.height)
        }
        for shape in [sun, rain] { shape.frame = CGRect(origin: .zero, size: size) }
        guard theme == .rain, !isAfterRain else { return }
        switch weather {
        case .clear:
            // Beside the view picker with its three buttons.
            let middle = CGPoint(x: size.width - 178, y: 26)
            sun.path = CGPath(ellipseIn: CGRect(x: middle.x - 13, y: middle.y - 13, width: 26, height: 26), transform: nil)
            sun.isHidden = middle.x - 13 < titleEnd + Theme.cloudGap
        case .rain: rain.path = rainPath(size, low: Artwork.rainStreaks, top: Artwork.rainStreaksTop, sidebarTextEnd, titleEnd)
        case .storm: rain.path = rainPath(size, low: Artwork.stormStreaks, top: [], sidebarTextEnd, titleEnd)
        case .still: break
        }
    }

    private var strip: Artwork.Cloud { theme == .rain ? Artwork.strip : Artwork.ground }

    /// A strip of sky shows below the sheet, however wide the window is.
    private func arrangeStrips(_ width: CGFloat, _ y: CGFloat, bottom: CGFloat) {
        let step = strip.bounds.width, needed = Int((width / step).rounded(.up))
        while strips.count < needed {
            // One door is enough: the meadow goes on without it, as in still weather. Elsewhere the sheet hides where the next would be.
            let made = cloudLayer(strip, night: Self.isNight, as: theme == .door && painted == .clear && !strips.isEmpty ? .still : nil)
            // In front of the clouds, and behind the rain.
            art.insertSublayer(made, below: rain)
            strips.append(made)
        }
        for (index, layer) in strips.enumerated() {
            layer.position = CGPoint(x: CGFloat(index) * step, y: y)
            layer.isHidden = index >= needed || theme == .door && bottom - y < Artwork.doorNeeds
        }
    }

    /// It stands still. Streaks that would cross text are left out.
    private func rainPath(_ size: CGSize, low: [Artwork.Streak], top: [Artwork.Streak], _ sidebarTextEnd: CGFloat, _ titleEnd: CGFloat) -> CGPath {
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
        "\(theme), \(weather), \(bounds.size), places to \(sidebarTextEnd), title to \(titleEnd), opacity \(art.opacity), \(isWindowActive ? "active" : "not active"), night \(Self.isNight), clouds at \((topClouds + lowClouds).map(\.layer.position)), moving \(isMoving)"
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

/// The painted clouds in the colours of the weather. Made once each, away from the main thread, and shared by all windows and tabs.
///
/// Each file is grey and holds its cloud twice: above how light it is, and below how solid it is.
enum CloudPictures {
    /// They are painted at twice the size.
    nonisolated static let scale: CGFloat = 2

    /// A picture on its way. Whoever needs it waits, so no cloud ever comes in late.
    private nonisolated final class Coming: @unchecked Sendable {
        private let done = DispatchGroup()
        private var image: CGImage?

        init(_ make: @escaping @Sendable () -> CGImage?) {
            DispatchQueue.global(qos: .userInteractive).async(group: done) { self.image = make() }
        }

        var picture: CGImage? { done.wait(); return image }
    }

    private struct Sky: Hashable { let theme: WindowTheme, weather: Weather, night: Bool }
    private static var skies: [(sky: Sky, clouds: [String: Coming])] = []

    /// Starts on the first sky a window shows, and on the two that most often follow, before there is a window.
    static func atLaunch() {
        guard Settings.shownScenery != .off else { return }
        for weather in [Weather.still, .rain, .clear] { prepare(weather, night: SkyView.isNight, Settings.theme) }
    }

    /// Starts on all clouds of a sky, side by side.
    static func prepare(_ weather: Weather, night: Bool, _ theme: WindowTheme) {
        let sky = Sky(theme: theme, weather: weather, night: night)
        guard !skies.contains(where: { $0.sky == sky }) else { return }
        // Three are enough to go back and forth. Those on show stay with their windows.
        if skies.count == 3 { skies.removeFirst() }
        skies.append((sky, Dictionary(uniqueKeysWithValues: makers(weather, night: night, theme).map { ($0.cloud.name, Coming($0.make)) })))
    }

    /// How each picture of a sky is made, on whatever thread.
    static func makers(_ weather: Weather, night: Bool, _ theme: WindowTheme) -> [(cloud: Artwork.Cloud, make: @Sendable () -> CGImage?)] {
        let shades = parts(Theme.sky(weather, night: night, in: theme).cloud)
        return Artwork.clouds(in: weather, theme).map { cloud in
            if theme == .rain { return (cloud, { paint(cloud, shades) }) }
            let file = sceneFile(theme, weather, night: night, cloud)
            return (cloud, { scene(file) })
        }
    }

    static func picture(of cloud: Artwork.Cloud, _ weather: Weather, night: Bool, _ theme: WindowTheme) -> CGImage? {
        prepare(weather, night: night, theme)
        return skies.first { $0.sky == Sky(theme: theme, weather: weather, night: night) }?.clouds[cloud.name]?.picture
    }

    static func sceneFile(_ theme: WindowTheme, _ weather: Weather, night: Bool, _ cloud: Artwork.Cloud) -> String {
        "\(theme.rawValue)-\(weather.rawValue)-\(night ? "dark" : "light")-\(cloud.name)"
    }

    /// A picture that has its colours already. Unpacked here, and not when it is first drawn on the main thread.
    nonisolated static func scene(_ file: String) -> CGImage? {
        guard let file = Bundle.main.url(forResource: file, withExtension: "webp", subdirectory: "Scenes"), let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let packed = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let width = packed.width, height = packed.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(packed, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// - Parameter colours: from the deepest shade to the brightest light, at equal distances.
    static func colour(_ cloud: Artwork.Cloud, _ colours: [NSColor]) -> CGImage? { paint(cloud, parts(colours)) }

    /// As the appearance has them right now.
    private static func parts(_ colours: [NSColor]) -> [[Float]] {
        colours.map { colour in
            let made = colour.usingColorSpace(.sRGB)!
            return [made.redComponent, made.greenComponent, made.blueComponent].map { Float($0) * 255 }
        }
    }

    private nonisolated static func paint(_ cloud: Artwork.Cloud, _ parts: [[Float]]) -> CGImage? {
        guard parts.count > 1, let file = Bundle.main.url(forResource: cloud.name, withExtension: "png", subdirectory: "Clouds"),
              let source = CGImageSourceCreateWithURL(file as CFURL, nil), let painted = CGImageSourceCreateImageAtIndex(source, 0, nil),
              painted.bitsPerPixel == 8, let data = painted.dataProvider?.data as Data? else { return nil }
        let width = painted.width, height = painted.height / 2, row = painted.bytesPerRow
        guard data.count >= row * (painted.height - 1) + width else { return nil }

        /// Red, green and blue for each of the 256 shades of grey.
        let table: [Float] = (0..<256).flatMap { grey in
            let at = Float(grey) / 255 * Float(parts.count - 1), low = min(Int(at), parts.count - 2), share = at - Float(low)
            return (0..<3).map { parts[low][$0] * (1 - share) + parts[low + 1][$0] * share }
        }
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            table.withUnsafeBufferPointer { table in
                for y in 0..<height {
                    let light = y * row, solid = (y + height) * row
                    for x in 0..<width {
                        let alpha = bytes[solid + x], from = Int(bytes[light + x]) * 3, to = pixels + (y * width + x) * 4, share = Float(alpha) / 255
                        to[0] = UInt8(table[from] * share + 0.5)
                        to[1] = UInt8(table[from + 1] * share + 0.5)
                        to[2] = UInt8(table[from + 2] * share + 0.5)
                        to[3] = alpha
                    }
                }
            }
        }
        return context.makeImage()
    }
}
