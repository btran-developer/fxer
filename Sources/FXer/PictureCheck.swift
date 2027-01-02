#if DEBUG || FXER_TOOLS
import AppKit
import FXCore
import UniformTypeIdentifiers

/// What a picture of the app has to wait for, because macOS brings it in its own time, and the checks of that.
enum PictureCheck {
    private static func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
    private static func kind(_ view: NSView) -> String { String(describing: type(of: view)) }

    /// macOS makes the symbols on glass white when it takes what is behind the glass for dark, and the glass with them. That goes by what the window server
    /// measures, a moment later, so it depends on the hour. A picture paints the glass itself, in the window's colours, and white symbols can't be seen on it.
    static func settleGlass(in frame: NSView) {
        // Those on it have an appearance of their own, which follows the glass.
        for view in toolbarGlass(in: frame) + all(frame).filter({ kind($0) == "NSToolbarItemViewer" && $0.appearance != nil }) { view.appearance = frame.effectiveAppearance }
        frame.layoutSubtreeIfNeeded()
    }

    /// Those below the buttons of the toolbar, which aren't always around them.
    static func toolbarGlass(in frame: NSView) -> [NSView] {
        let items = all(frame).filter { kind($0) == "NSToolbarItemViewer" }.map { $0.convert($0.bounds, to: nil) }
        return all(frame).filter { view in kind(view).hasSuffix("GlassEffectView") && items.contains { $0.intersects(view.convert(view.bounds, to: nil)) } }
    }

    // MARK: Icons of files

    /// A Mac that is busy, or has just started, gives every kind of file a white page until its own service for icons answers. `IconProvider` keeps what it got.
    /// - Returns: the kinds that still have no icon of their own. Some never have one.
    static func waitForIcons(of names: [String], for limit: Duration = .seconds(5), icon: (String) -> NSImage = { IconProvider.shared.icon(named: $0) }, again: () -> Void = { IconProvider.shared.forget() }) async -> [String] {
        let kinds = Set(names.map { ($0 as NSString).pathExtension.lowercased() }).filter { kind in !kind.isEmpty && UTType(filenameExtension: kind, conformingTo: .data).map { !$0.isDynamic } == true }.sorted()
        let began = ContinuousClock.now
        while true {
            let page = pixels(NSWorkspace.shared.icon(for: .data)), missing = kinds.filter { pixels(icon("a." + $0)) == page }
            if missing.isEmpty || ContinuousClock.now - began > limit { return missing }
            try? await Task.sleep(for: .milliseconds(100))
            again()
        }
    }

    static func pixels(_ image: NSImage) -> Data? {
        let side = 32
        guard let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        var area = NSRect(x: 0, y: 0, width: side, height: side)
        guard let picture = image.cgImage(forProposedRect: &area, context: nil, hints: nil) else { return nil }
        context.draw(picture, in: area)
        return context.data.map { Data(bytes: $0, count: side * side * 4) }
    }
}

extension SelfTest {
    static func pictures(_ browser: BrowserWindowController) async {
        await terminalIcon()
        await iconsThatComeLate()
        guard let frame = browser.window?.contentView?.superview else { return }
        let before = PictureCheck.toolbarGlass(in: frame).map { ($0, $0.appearance) }
        defer { for (glass, appearance) in before { glass.appearance = appearance } }
        await check("pictures: the glass of the toolbar is found") { before.count >= 3 }
        // What macOS does by itself when it takes the sky behind the toolbar for dark, or the other way round.
        let isDark = frame.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        for (glass, _) in before { glass.appearance = NSAppearance(named: isDark ? .aqua : .darkAqua) }
        try? await Task.sleep(for: .milliseconds(100))
        let picture = DevTools.flat(frame)
        func difference(_ button: NSView) -> CGFloat {
            let place = button.convert(button.bounds, to: frame), scale = CGFloat(picture.pixelsWide) / frame.bounds.width
            func light(_ x: CGFloat, _ y: CGFloat) -> CGFloat { picture.colorAt(x: Int(x * scale), y: Int((frame.bounds.height - y) * scale))?.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 0 }
            let inside = stride(from: place.midX - 7, through: place.midX + 7, by: 0.5).flatMap { x in stride(from: place.midY - 7, through: place.midY + 7, by: 0.5).map { light(x, $0) } }
            return (inside.max() ?? 0) - (inside.min() ?? 0)
        }
        let buttons = ["sidebar", "up", "view.icons", "view.list", "view.columns", "view.storage"].compactMap { name in controls(browser.window!)[name].map { (name, difference($0)) } }
        let pale = buttons.filter { $0.1 < 0.15 }.map { "\($0.0) \($0.1)" }
        await check("pictures: the toolbar’s symbols can be seen, whatever macOS made of its glass\(pale.isEmpty ? "" : ", but not \(pale)")") { buttons.count == 6 && pale.isEmpty }
    }

    /// Terminal isn't in /Applications, and something that doesn't exist has the icon of an empty page.
    private static func terminalIcon() async {
        let nothing = PictureCheck.pixels(MainMenu.icon(ofFile: "/Applications/There is no such app.app"))
        func isDrawn(_ app: Launcher.App?) -> Bool { app.map { PictureCheck.pixels(MainMenu.icon(ofFile: $0.path)) != nothing } == true }
        let found = await Launcher.find().first { $0.known.id == "com.apple.Terminal" }
        await check("Open In: Terminal is found with its own icon, at \(found?.path ?? "no place")") { isDrawn(found) }
        await check("Open In: so it is in pictures") { isDrawn(Launcher.shared.apps.first { $0.known.id == "com.apple.Terminal" }) }
    }

    private static func iconsThatComeLate() async {
        var asked = 0
        let missing = await PictureCheck.waitForIcons(of: ["a.json", "b.json", "c", "d.no-such-kind"], icon: { _ in asked += 1; return NSWorkspace.shared.icon(for: asked < 4 ? .data : .folder) }, again: {})
        await check("pictures: an icon that macOS brings late is waited for, and one that never comes isn’t") { missing.isEmpty && asked == 4 }
        let never = await PictureCheck.waitForIcons(of: ["a.json"], for: .milliseconds(150), icon: { _ in NSWorkspace.shared.icon(for: .data) }, again: {})
        await check("pictures: the wait ends, and says which") { never == ["json"] }
    }
}
#endif
