#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Where the faint darker edge below the toolbar comes from, which only a real full screen has: see `docs/later.md`.
///
/// Changes one thing at a time, looks at the edge and puts it back. `scripts/full-screen-edge.sh` runs it, in less than two minutes.
enum FullScreenEdge {
    private struct Look { let colours: [[Int]], below: [Int] }

    /// - Parameter dry: without full screen, only to see that nothing here stops. Then there is no edge.
    static func run(_ browser: BrowserWindowController, dry: Bool) async {
        guard let window = browser.window else { return }
        if !dry {
            if let why = SelfTest.darkness { print("STOPPED: \(why)"); exit(2) }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            window.toggleFullScreen(nil)
            for _ in 0..<50 where browser.scene.fullScreen.strip == nil { await rest(0.2) }
            await rest(3)
        } else {
            let host = SkyCheck.pretendToolbar(over: window, height: 88, isAbove: true)
            host.orderBack(nil)
            // The window lets go of it as soon as it is laid out again, so nothing waits here.
            await rest(1)
            browser.scene.fullScreen.follow(host)
        }
        guard let strip = browser.scene.fullScreen.strip, let host = strip.window, let frame = host.contentView?.superview else { print("no toolbar in a window of its own"); return await leave(window, dry) }
        print("the toolbar's window is \(host.className) \(host.frame), the main one \(window.frame)")

        func seam() -> CGFloat { window.frame.maxY - host.convertToScreen(strip.convert(strip.bounds, to: nil)).minY }
        func look() -> Look? {
            guard let picture = DevTools.wholePicture(of: window) else { return nil }
            let scale = CGFloat(picture.pixelsHigh) / window.frame.height, seam = seam()
            func colour(_ y: CGFloat) -> [Int] { picture.colorAt(x: Int(5 * scale), y: Int((seam + y) * scale)).map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Int(($0 * 255).rounded()) } } ?? [0, 0, 0] }
            let below = colour(3)
            // All black is no sky of ours: nothing of this window was on the screen.
            guard below != [0, 0, 0] else { return nil }
            return Look(colours: stride(from: CGFloat(-24), to: 0, by: 1).map(colour), below: below)
        }
        /// How much darker than below the edge, in steps of 255 of one colour.
        func depth(_ look: Look?) -> Int? { look.map { look in look.colours.map { zip($0, look.below).map { $1 - $0 }.max() ?? 0 }.max() ?? 0 } }
        func measure(_ what: String) async -> Int? {
            await rest(0.6)
            let depth = depth(look())
            print("\(depth.map { String(format: "%4d", $0) } ?? "   ?")  \(what)")
            return depth
        }
        func describe(_ view: NSView) -> String { "\(type(of: view)) \(view.convert(view.bounds, to: nil).integral)" }

        let usual = await measure("as it is")
        print("      from 24 points above the edge down to it: \(look()?.colours.map { "\($0)" }.joined(separator: " ") ?? "no picture"); below it: \(look().map { "\($0.below)" } ?? "")")
        // What we draw ourselves, without the window server.
        if let own = strip.bitmapImageRepForCachingDisplay(in: strip.bounds) {
            strip.cacheDisplay(in: strip.bounds, to: own)
            let scale = CGFloat(own.pixelsHigh) / max(strip.bounds.height, 1)
            print("      our own sky there, drawn alone: \(stride(from: CGFloat(24), to: 0, by: -4).map { y in "\(own.colorAt(x: Int(5 * scale), y: own.pixelsHigh - Int(y * scale)).map { [$0.redComponent, $0.greenComponent, $0.blueComponent].map { Int(($0 * 255).rounded()) } } ?? [])" }.joined(separator: " "))")
        }

        var found: [(what: String, depth: Int)] = []
        func attempt(_ what: String, _ change: () -> Void, _ back: () -> Void) async {
            change()
            if let depth = await measure(what) { found.append((what, depth)) }
            back()
        }
        // Everything of AppKit's that reaches the last 24 points, unless our sky is inside it.
        let edge = strip.convert(strip.bounds, to: nil).minY
        func reaching(_ view: NSView) -> [NSView] {
            view.subviews.flatMap { sub -> [NSView] in
                let place = sub.convert(sub.bounds, to: nil)
                guard sub !== strip, !sub.isHidden, place.minY < edge + 24, place.maxY > edge else { return [] }
                return strip.isDescendant(of: sub) ? reaching(sub) : [sub] + reaching(sub)
            }
        }
        let views = reaching(frame)
        for view in views {
            let before = view.alphaValue
            await attempt("without \(describe(view))", { view.alphaValue = 0 }, { view.alphaValue = before })
        }
        let separator = (window.titlebarSeparatorStyle, host.titlebarSeparatorStyle)
        await attempt("without macOS's line below the toolbar", { (window.titlebarSeparatorStyle, host.titlebarSeparatorStyle) = (.none, .none) }, { (window.titlebarSeparatorStyle, host.titlebarSeparatorStyle) = separator })
        let shadows = (window.hasShadow, host.hasShadow)
        await attempt("without the toolbar window's shadow", { host.hasShadow = false }, { host.hasShadow = shadows.1 })
        await attempt("without the main window's shadow", { window.hasShadow = false }, { window.hasShadow = shadows.0 })
        // One plain colour instead of our sky. Whatever is still uneven there is laid over it by macOS.
        let colour = host.backgroundColor
        (strip.isHidden, host.backgroundColor) = (true, .white)
        await rest(0.6)
        let plain = look()
        (strip.isHidden, host.backgroundColor) = (false, colour)
        print("      on plain white instead of our sky: \(plain?.colours.map { "\($0[0])" }.joined(separator: " ") ?? "no picture")")

        print("")
        if let usual {
            let causes = found.filter { $0.depth <= usual / 2 }
            if usual < 4 { print("RESULT: there is no edge this time, only \(usual) steps.") }
            else if causes.isEmpty { print("RESULT: the edge is there (\(usual) steps), and nothing tried here takes it away. The line on plain white says whether macOS lays something over it.") }
            else { print("RESULT: the edge is there (\(usual) steps), and it goes \(causes.map { "\($0.what) (\($0.depth))" }.joined(separator: ", or "))") }
        } else { print("RESULT: no picture could be taken") }
        await leave(window, dry)
    }

    private static func rest(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    private static func leave(_ window: NSWindow, _ dry: Bool) async {
        guard !dry, window.styleMask.contains(.fullScreen) else { return }
        window.toggleFullScreen(nil)
        await rest(2)
    }
}
#endif
