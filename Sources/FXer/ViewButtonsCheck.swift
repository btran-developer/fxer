#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// The four buttons for the view, looked at and clicked as a person does.
extension SelfTest {
    static func viewButtons(_ window: NSWindow) -> [NSButton] { FolderStyle.allCases.compactMap { controls(window)["view.\($0)"] as? NSButton } }

    /// Where each is, in the window that has the toolbar, and the views they are drawn by.
    private static func drawing(of buttons: [NSButton]) -> (places: [NSRect], drawn: [NSView]) {
        (buttons.map { $0.convert($0.bounds, to: nil) }, buttons.compactMap { sequence(first: $0 as NSView, next: \.superview).first { "\(Swift.type(of: $0))".contains("ToolbarItemViewer") } })
    }

    /// How much is drawn at a point, from 0 to 1, without the glass, which only the window server can draw.
    private static func ink(_ drawn: [NSView]) -> (NSPoint) -> CGFloat {
        let colour = colour(drawn)
        return { colour($0)?.alphaComponent ?? 0 }
    }

    private static func colour(_ drawn: [NSView]) -> (NSPoint) -> NSColor? {
        let pictures = drawn.compactMap { view -> (NSRect, NSBitmapImageRep)? in
            guard let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
            view.cacheDisplay(in: view.bounds, to: picture)
            return (view.convert(view.bounds, to: nil), picture)
        }
        return { point in
            pictures.compactMap { place, picture in
                guard place.contains(point) else { return nil }
                let x = (point.x - place.minX) / place.width * CGFloat(picture.pixelsWide), y = (place.maxY - point.y) / place.height * CGFloat(picture.pixelsHigh)
                return picture.colorAt(x: Int(x), y: Int(y))?.usingColorSpace(.deviceRGB)
            }.max { $0.alphaComponent < $1.alphaComponent }
        }
    }

    /// A click anywhere on one chooses it, the mark follows whoever changes the view, and VoiceOver hears one choice of four.
    static func viewButtonsWork(_ browser: BrowserWindowController) async {
        guard let window = browser.window else { return }
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        window.layoutIfNeeded()
        let buttons = viewButtons(window), places = drawing(of: buttons).places, before = browser.list.style
        defer { browser.setStyle(before) }
        guard buttons.count == 4, let frame = buttons[0].window?.contentView?.superview else { return _ = await check("view buttons: there are four", { false }) }
        func on() -> [Int] { buttons.indices.filter { buttons[$0].state == .on } }
        await check("view buttons: side by side without a gap, as wide and high as each other: \(places.map { "\($0.minX) to \($0.maxX)" })") {
            zip(places, places.dropFirst()).allSatisfy { abs($1.minX - $0.maxX) <= 1 } && places.allSatisfy { $0.width == places[0].width && $0.height == places[0].height && $0.height == controls(window)["back"]?.bounds.height }
        }
        await check("view buttons: on one glass, and nothing else on it") {
            let glasses = all(frame).filter { "\(Swift.type(of: $0))".hasSuffix("GlassEffectView") && !$0.isHiddenOrHasHiddenAncestor }.map { $0.convert($0.bounds, to: nil) }.filter { glass in places.contains { glass.intersects($0) } }
            return glasses.count == 1 && glasses[0].minX >= places[0].minX - 6 && glasses[0].maxX <= places[3].maxX + 6
        }
        // Every two points from end to end, and closer around the borders, where AppKit's half points overlap or leave one over: one of the two neighbours has to take it.
        let borders = zip(places, places.dropFirst()).map { ($0.maxX + $1.minX) / 2 }
        let across = stride(from: places[0].minX + 1, to: places[3].maxX, by: 2).map(\.self) + borders.flatMap { border in stride(from: border - 1.5, through: border + 1.5, by: 0.5) }
        var dead: [String] = []
        for x in across {
            for y in [places[0].minY + 1, places[0].midY, places[0].maxY - 1] {
                // The window's corner is for resizing it.
                guard x < window.frame.width - Theme.cornerGrip - 1 || y < window.frame.height - Theme.cornerGrip else { continue }
                let wanted = borders.filter { $0 < x }.count, other = FolderStyle.allCases[wanted == 1 ? 0 : 1]
                browser.setStyle(other)
                click(at: NSPoint(x: x, y: y), in: buttons[0].window!)
                let near = borders.indices.first { abs(borders[$0] - x) <= 1.5 }.map { [$0, $0 + 1] } ?? [wanted]
                if on().count != 1 || !near.contains(on()[0]) || browser.list.style != FolderStyle.allCases[on()[0]] || (near.count == 1 && browser.list.style == other) { dead.append("(\(x), \(y)) chose \(on())") }
            }
        }
        await check("view buttons: \(across.count) places across them, at three heights, each choose a view, and the right one\(dead.isEmpty ? "" : ", but \(dead.count) don’t: \(dead.prefix(20))")") { dead.isEmpty }
        browser.setStyle(.columns)
        click(buttons[2])
        await check("view buttons: another click on the chosen one changes nothing") { on() == [2] && browser.list.style == .columns }
        for (index, style) in FolderStyle.allCases.enumerated() {
            browser.setStyle(style)
            await check("view buttons: the mark follows ⌘\(index + 1)") { on() == [index] }
            await check("view buttons: VoiceOver hears one choice of four, with \(style) chosen") {
                buttons.map { $0.accessibilityRole() } == Array(repeating: .radioButton, count: 4) && buttons.map { $0.accessibilityLabel() } == ["Icons", "List", "Columns", "Storage"]
                    && buttons.map { ($0.accessibilityValue() as? NSNumber)?.intValue } == buttons.indices.map { $0 == index ? 1 : 0 } && buttons.allSatisfy { $0.accessibilityLinkedUIElements()?.count == 4 && $0.isAccessibilityElement() }
            }
        }
        browser.setStyle(.list)
        await check("view buttons: VoiceOver can choose, too") { (browser.list.style == .icons || buttons[0].accessibilityPerformPress()) && browser.list.style == .icons && on() == [0] }
    }

    static func viewButtonsLook(_ browser: BrowserWindowController) async {
        guard let window = browser.window else { return }
        let before = (Settings.theme, NSApp.appearance, browser.list.style)
        defer {
            (Settings.theme, NSApp.appearance) = (before.0, before.1)
            browser.setStyle(before.2)
            drawnInUse(window, false)
        }
        for theme in WindowTheme.allCases {
            for look in [NSAppearance.Name.aqua, .darkAqua] {
                (Settings.theme, NSApp.appearance) = (theme, NSAppearance(named: look))
                var lines: [String] = [], unmarked: [String] = [], blank: [String] = [], loud: [String] = []
                for (chosen, style) in FolderStyle.allCases.enumerated() {
                    browser.setStyle(style)
                    try? await Task.sleep(for: .milliseconds(80))
                    window.layoutIfNeeded()
                    let (places, drawn) = drawing(of: viewButtons(window))
                    guard places.count == 4 else { return _ = await check("view buttons: there are four", { false }) }
                    let area = places.reduce(places[0]) { $0.union($1) }, ink = ink(drawn)
                    // In a window in use AppKit's own mark is bright blue with a white symbol, which no other picture of these buttons showed.
                    drawnInUse(window, true)
                    let live = colour(drawn)
                    func symbol(_ place: NSRect) -> NSColor? { stride(from: place.midX - 9, to: place.midX + 9, by: 0.5).flatMap { x in stride(from: place.midY - 8, to: place.midY + 8, by: 0.5).compactMap { live(NSPoint(x: x, y: $0)) } }.max { $0.alphaComponent < $1.alphaComponent } }
                    let mark = live(NSPoint(x: places[chosen].midX, y: places[chosen].midY + 11.5)), ours = symbol(places[chosen]), others = symbol(places[chosen == 0 ? 1 : 0])
                    if let mark, let ours, let others {
                        if mark.saturationComponent > 0.1 || mark.alphaComponent > 0.4 || mark.alphaComponent < 0.02 { loud.append("the mark of \(chosen) is \(mark)") }
                        if abs(ours.brightnessComponent - others.brightnessComponent) > 0.15 || ours.alphaComponent < 0.5 { loud.append("the symbol of \(chosen) is \(ours), and another \(others)") }
                    } else { loud.append("nothing drawn with \(chosen) chosen") }
                    drawnInUse(window, false)
                    let heights = Array(stride(from: area.minY + 1, to: area.maxY, by: 0.5))
                    for (index, place) in places.enumerated() {
                        // Two points above the symbol, only the mark reaches.
                        let mark = ink(NSPoint(x: place.midX, y: place.midY + 11.5))
                        if (mark > 0.02) != (index == chosen) { unmarked.append("\(index) with \(chosen) chosen: \(mark)") }
                        if !heights.contains(where: { y in stride(from: place.midX - 9, to: place.midX + 9, by: 0.5).contains { ink(NSPoint(x: $0, y: y)) > 0.1 } }) { blank.append("\(index)") }
                        guard index > 0 else { continue }
                        // Between two that aren't chosen nothing may be drawn. The mark comes close to its neighbour, but not to the border itself.
                        let border = (places[index - 1].maxX + place.minX) / 2, reach: CGFloat = [index, index - 1].contains(chosen) ? 0.5 : 3
                        for x in stride(from: border - reach, through: border + reach, by: 0.5) {
                            if let most = heights.map({ ink(NSPoint(x: x, y: $0)) }).max(), most > 0.01 { lines.append("between \(index - 1) and \(index) with \(chosen) chosen: \(most)"); break }
                        }
                    }
                }
                let name = "view buttons: \(theme), \(look == .aqua ? "light" : "dark")"
                await check("\(name): each has its symbol\(blank.isEmpty ? "" : ", but not \(blank)")") { blank.isEmpty }
                await check("\(name): the chosen one has the mark, and only that\(unmarked.isEmpty ? "" : ", but \(unmarked)")") { unmarked.isEmpty }
                await check("\(name): in a window in use the mark is as soft, and the symbol as dark or light as the others\(loud.isEmpty ? "" : ", but \(loud)")") { loud.isEmpty }
                await check("\(name): nothing is drawn between two of them\(lines.isEmpty ? "" : ", but \(lines)")") { lines.isEmpty }
            }
        }
    }
}
#endif
