#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Whether the window can be taken by its edges.
///
/// `--edges` never shows a window: it hands events to one that stays hidden. That proves where the zones are and what dragging does,
/// not that macOS brings the pointer there. `--edges-on-screen` moves the real pointer, so nobody should be using the Mac.
enum EdgeCheck {
    private static var failures = 0, count = 0

    private static func check(_ name: String, _ isRight: Bool) {
        count += 1
        if !isRight { failures += 1 }
        print("\(isRight ? "ok  " : "FAIL") \(name)")
    }

    private static func event(_ type: NSEvent.EventType, _ screen: NSPoint, in window: NSWindow, _ flags: NSEvent.ModifierFlags = [], clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: screen), modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    private static let places: [(name: String, edges: WindowEdges, x: CGFloat, y: CGFloat)] = [
        ("left", .left, 0, 0.5), ("right", .right, 1, 0.5), ("bottom", .bottom, 0.5, 0), ("top", .top, 0.5, 1), ("lower left", [.left, .bottom], 0, 0), ("lower right", [.right, .bottom], 1, 0),
        ("upper left", [.left, .top], 0, 1), ("upper right", [.right, .top], 1, 1),
    ]

    /// On the screen, so many points inside the frame.
    private static func point(_ place: (name: String, edges: WindowEdges, x: CGFloat, y: CGFloat), _ depth: CGFloat, of frame: NSRect) -> NSPoint {
        let inner = frame.insetBy(dx: depth, dy: depth)
        return NSPoint(x: inner.minX + inner.width * place.x, y: inner.minY + inner.height * place.y)
    }

    static func hidden(_ folder: String) async -> Never {
        NSApp.setActivationPolicy(.prohibited)
        let area = NSScreen.main!.visibleFrame
        let start = NSRect(x: area.minX + 300, y: area.minY + 250, width: 1000, height: 640)
        for kind in ["list", "columns", "icons", "list with preview", "all buttons and preview"] {
            Settings.showsPreview = kind.hasSuffix("preview")
            let browser = BrowserWindowController(path: folder, style: kind == "columns" ? .columns : kind == "icons" ? .icons : .list)
            let window = browser.window as! BrowserWindow
            window.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            // The bar of Since You Looked has the most to fit in.
            if kind.hasPrefix("all") { browser.list.changesBar.show(.sinceLooked, status: "1,234 files", count: 1234, marked: 1234) }
            drags(kind, window, window.edges, from: start)
            await pointers(kind, window, window.edges, from: start)
        }
        let panel = PreviewPanel()
        panel.setFrame(start, display: true)
        drags("preview", panel, panel.edges, from: start)
        await pointers("preview", panel, panel.edges, from: start)
        panel.contentView = nil
        print("\(count - failures) of \(count) right, with windows that were never shown")
        exit(failures == 0 ? 0 : 1)
    }

    private static func drags(_ kind: String, _ window: NSWindow, _ resizer: EdgeResizer, from start: NSRect) {
        for place in places {
            for depth in [1, 4] as [CGFloat] {
                let from = point(place, depth, of: start)
                check("\(kind): \(depth) points inside, \(place.name)", resizer.edges(at: window.convertPoint(fromScreen: from)) == place.edges)
            }
            // Outwards by 30, then far inwards: it must stop at the smallest size, with the other side in its place.
            let from = point(place, 3, of: start), out = NSPoint(x: from.x + (place.x - 0.5) * 60, y: from.y + (place.y - 0.5) * 60)
            window.sendEvent(event(.leftMouseDown, from, in: window))
            window.sendEvent(event(.leftMouseDragged, out, in: window))
            let isWide = place.x != 0.5, isHigh = place.y != 0.5
            check("\(kind): \(place.name) grows by 30", window.frame.width == start.width + (isWide ? 30 : 0) && window.frame.height == start.height + (isHigh ? 30 : 0))
            let far = NSPoint(x: from.x - (place.x - 0.5) * 6000, y: from.y - (place.y - 0.5) * 6000)
            window.sendEvent(event(.leftMouseDragged, far, in: window))
            let small = window.frame
            check("\(kind): \(place.name) stops at the smallest size (\(Int(small.width)) × \(Int(small.height)))",
                  (isWide ? small.width == window.minSize.width : small.width == start.width) && (isHigh ? small.height == window.minSize.height : small.height == start.height))
            check("\(kind): the other side of \(place.name) stays", (place.x == 0 ? small.maxX == start.maxX : small.minX == start.minX) && (place.y == 0 ? small.maxY == start.maxY : small.minY == start.minY))
            window.sendEvent(event(.leftMouseUp, from, in: window))
            check("\(kind): \(place.name) and back", window.frame == start)
        }
        for (name, at) in [("the middle", NSPoint(x: 0.5, y: 0.5)), ("the toolbar", NSPoint(x: 0.5, y: 0.96))] {
            check("\(kind): \(name) is not an edge", resizer.edges(at: NSPoint(x: start.width * at.x, y: start.height * at.y)).isEmpty)
        }
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(button), !button.isHidden else { continue }
            let area = button.convert(button.bounds, to: nil)
            let corners = [NSPoint(x: area.minX, y: area.minY), NSPoint(x: area.minX, y: area.maxY), NSPoint(x: area.maxX, y: area.maxY), NSPoint(x: area.midX, y: area.midY)]
            check("\(kind): a button of the title bar keeps its clicks", corners.allSatisfy { resizer.edges(at: $0).isEmpty })
        }
        func scrollers(_ view: NSView) -> [NSScroller] { (view as? NSScroller).map { [$0] } ?? view.subviews.flatMap(scrollers) }
        for scroller in scrollers(window.contentView!) where !scroller.isHiddenOrHasHiddenAncestor && scroller.bounds.height > scroller.bounds.width {
            let inside = scroller.convert(NSPoint(x: scroller.bounds.maxX - 4.5, y: scroller.bounds.midY), to: nil)
            let frame = window.contentView!.superview!, isHit = frame.hitTest(frame.convert(inside, from: nil)) is NSScroller
            print("     \(kind): scroll bar \(NSStringFromRect(scroller.convert(scroller.bounds, to: nil))), style \(scroller.scrollerStyle.rawValue), \(isHit ? "takes clicks now" : "takes none now")")
            if isHit { check("\(kind): the scroll bar keeps its clicks", resizer.edges(at: inside).isEmpty) }
        }
    }

    private static var showsArrows: Bool { EdgeResizer.arrows.contains { $0 === NSCursor.current } }

    /// The arrows go as soon as the pointer is out of the zone, whether or not anybody says that it left.
    private static func pointers(_ kind: String, _ window: NSWindow, _ resizer: EdgeResizer, from start: NSRect) async {
        var pointer = NSPoint.zero, isInUse = true, top: NSWindow? = window
        resizer.surroundings = .init(pointer: { pointer }, isInUse: { _ in isInUse }, window: { $0 == pointer && !window.frame.contains($0) ? nil : top })
        defer { resizer.surroundings = .init() }
        let middle = NSPoint(x: start.midX, y: start.midY)
        func look() async { try? await Task.sleep(for: Theme.pointerCheck * 3) }
        func crossing(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.enterExitEvent(with: type, location: window.convertPoint(fromScreen: pointer), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!
        }
        func arrive(_ place: (name: String, edges: WindowEdges, x: CGFloat, y: CGFloat)) {
            pointer = point(place, 2, of: window.frame)
            resizer.mouseMoved(with: event(.mouseMoved, pointer, in: window))
        }
        func isBack() -> Bool { !showsArrows && resizer.edges.isEmpty && window.isMovable }

        window.setFrame(start, display: true)
        for place in places {
            func from(_ name: String) -> String { "\(kind), pointer: \(name), \(place.name)" }
            arrive(place)
            await look()
            check(from("arrows as long as it rests there"), showsArrows && resizer.edges == place.edges && !window.isMovable)
            pointer = point(place, -2, of: start)
            resizer.mouseExited(with: crossing(.mouseExited))
            await look()
            check(from("arrows also in AppKit's zone outside"), showsArrows)
            pointer = point(place, -8, of: start)
            await look()
            check(from("gone further out, unannounced"), isBack())
            arrive(place)
            pointer = point(place, -60, of: start)
            resizer.mouseExited(with: crossing(.mouseExited))
            check(from("gone at once when it leaves quickly"), isBack())
            arrive(place)
            resizer.mouseMoved(with: event(.mouseMoved, point(place, 40, of: start), in: window))
            check(from("gone at once inwards"), isBack())
            arrive(place)
            pointer = middle
            await look()
            check(from("gone after a jump to the middle, unannounced"), isBack())
            // As AppKit leaves them, when the pointer jumps from its zone past ours.
            NSCursor.frameResize(position: .left, directions: .all).set()
            resizer.mouseEntered(with: crossing(.mouseEntered))
            check(from("AppKit's own arrows are gone in the middle"), isBack())
        }
        let place = places[5]
        // As it happens: FXer has set the arrow, and macOS still shows the other ones until something else was set in between.
        var isStuck = true, looks = 0, wasPoked = false
        let stuck = EdgeResizer.Look(EdgeResizer.arrows[0])
        resizer.surroundings.shown = {
            looks += 1
            return isStuck ? stuck : EdgeResizer.Look(.arrow)
        }
        arrive(place)
        pointer = middle
        resizer.mouseMoved(with: event(.mouseMoved, middle, in: window))
        for _ in 0..<200 where isStuck {
            try? await Task.sleep(for: .milliseconds(1))
            if showsArrows { wasPoked = true } else if wasPoked { isStuck = false }
        }
        check("\(kind), pointer: arrows that macOS kept are taken away", wasPoked && !isStuck && isBack())
        try? await Task.sleep(for: Theme.pointerCheck * (Theme.pointerChecksAfter + 6))
        let seen = looks
        await look()
        check("\(kind), pointer: and then it stops looking (\(seen) times)", seen > 0 && looks == seen && isBack())
        isStuck = true
        for (name, inUse, other) in [("another app is in front", false, NSCursor.arrow), ("the pointer is over text", true, .iBeam), ("the pointer is over a divider", true, .resizeLeftRight), ("the pointer is over a link", true, .pointingHand)] {
            arrive(place)
            pointer = middle
            resizer.mouseMoved(with: event(.mouseMoved, middle, in: window))
            other.set()
            isInUse = inUse
            await look()
            check("\(kind), pointer: nothing is touched when \(name)", NSCursor.current === other)
            isInUse = true
        }
        isStuck = false
        arrive(place)
        isInUse = false
        await look()
        check("\(kind), pointer: gone when another app comes in front, or the window goes", isBack())
        isInUse = true
        arrive(place)
        top = nil
        await look()
        check("\(kind), pointer: gone when something covers the edge", isBack())
        top = window
        // Far inwards the window stops at its smallest, and the pointer is somewhere else when it lets go.
        arrive(place)
        window.sendEvent(event(.leftMouseDown, pointer, in: window))
        pointer = NSPoint(x: start.minX + 100, y: start.maxY - 100)
        window.sendEvent(event(.leftMouseDragged, pointer, in: window))
        await look()
        check("\(kind), pointer: arrows all through a drag", showsArrows)
        window.sendEvent(event(.leftMouseUp, pointer, in: window))
        check("\(kind), pointer: gone after a drag that ends elsewhere", isBack())
        window.setFrame(start, display: true)
        arrive(place)
        window.sendEvent(event(.leftMouseDown, pointer, in: window))
        resizer.mouseMoved(with: event(.mouseMoved, middle, in: window))
        check("\(kind), pointer: gone when the end of a drag was lost", isBack())
        window.setFrame(start, display: true)
    }

    /// Needs a Mac that nobody is using. Without the permission to post events, which this never asks for, it moves the pointer
    /// itself and tells the window where it came in, but not that it left. Drags are then handed to the window as well.
    static func onScreen(_ folder: String) async -> Never {
        let browser = AppDelegate.shared.openWindow(at: folder)
        guard let window = browser.window as? BrowserWindow, let main = NSScreen.screens.first else { exit(1) }
        NSApp.activate()
        let area = NSScreen.main!.visibleFrame, start = NSRect(x: area.minX + 300, y: area.minY + 250, width: 1000, height: 640)
        let before = NSEvent.mouseLocation
        func global(_ point: NSPoint) -> CGPoint { CGPoint(x: point.x, y: main.frame.maxY - point.y) }
        let canPost = CGPreflightPostEventAccess()
        print(canPost ? "moving the real pointer" : "moving the real pointer, with events only from here (Privacy & Security > Accessibility)")
        func post(_ type: CGEventType, _ point: NSPoint, pause: Int = 40) async {
            if canPost { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: global(point), mouseButton: .left)?.post(tap: .cghidEventTap) } else {
                CGWarpMouseCursorPosition(global(point))
                switch type {
                case .leftMouseDown: window.sendEvent(event(.leftMouseDown, point, in: window))
                case .leftMouseDragged: window.sendEvent(event(.leftMouseDragged, point, in: window))
                case .leftMouseUp: window.sendEvent(event(.leftMouseUp, point, in: window))
                default: if window.frame.contains(point) { window.edges.mouseMoved(with: event(.mouseMoved, point, in: window)) }
                }
            }
            try? await Task.sleep(for: .milliseconds(pause))
        }
        /// What is really on the screen, whoever set it.
        func shown() -> Data? { NSCursor.currentSystem?.image.tiffRepresentation }
        func pointer(_ name: String, _ isRight: Bool) {
            check(name, isRight)
            if !isRight { print("     at \(NSEvent.mouseLocation), on the screen \(NSCursor.currentSystem?.image.size ?? .zero), for FXer \(NSCursor.current.image.size), edges \(window.edges.edges.rawValue), active \(NSApp.isActive)") }
        }
        window.setFrame(start, display: true)
        try? await Task.sleep(for: .milliseconds(800))
        for place in places {
            let middle = NSPoint(x: start.midX, y: start.midY)
            for (name, depth) in [("inwards", 60), ("outwards", -60)] as [(String, CGFloat)] {
                for isSlow in [true, false] {
                    let how = "\(isSlow ? "slowly" : "in one jump") \(name), \(place.name)"
                    await post(.mouseMoved, middle, pause: 150)
                    let usual = shown()
                    await post(.mouseMoved, point(place, 2, of: start), pause: 150)
                    let arrows = shown()
                    pointer("the screen shows arrows before going \(how)", usual != nil && arrows != nil && arrows != usual)
                    if isSlow { for step in 1...20 { await post(.mouseMoved, point(place, 2 + (depth - 2) * CGFloat(step) / 20, of: start), pause: 16) } } else { await post(.mouseMoved, point(place, depth, of: start)) }
                    try? await Task.sleep(for: .milliseconds(150))
                    pointer("and none after going \(how)", shown() == usual && !showsArrows && window.isMovable)
                }
            }
        }
        for place in places {
            for depth in [1, 4] as [CGFloat] {
                window.setFrame(start, display: true)
                await post(.mouseMoved, NSPoint(x: start.midX, y: start.midY), pause: 150)
                let usual = shown()
                // In steps, as a hand comes.
                let goal = point(place, depth, of: start)
                for step in 1...10 { await post(.mouseMoved, NSPoint(x: start.midX + (goal.x - start.midX) * CGFloat(step) / 10, y: start.midY + (goal.y - start.midY) * CGFloat(step) / 10)) }
                try? await Task.sleep(for: .milliseconds(200))
                check("the pointer says so \(depth) points inside, \(place.name)", window.edges.edges == place.edges && NSCursor.current != .arrow)
                await post(.leftMouseDown, goal)
                let end = NSPoint(x: goal.x + (place.x - 0.5) * 80, y: goal.y + (place.y - 0.5) * 80)
                for step in 1...8 { await post(.leftMouseDragged, NSPoint(x: goal.x + (end.x - goal.x) * CGFloat(step) / 8, y: goal.y + (end.y - goal.y) * CGFloat(step) / 8)) }
                await post(.leftMouseUp, end)
                try? await Task.sleep(for: .milliseconds(150))
                check("dragging \(place.name) resizes", window.frame.width == start.width + (place.x == 0.5 ? 0 : 40) && window.frame.height == start.height + (place.y == 0.5 ? 0 : 40))
                await post(.mouseMoved, NSPoint(x: start.midX, y: start.midY), pause: 150)
                pointer("no arrows after dragging \(place.name) and back to the middle", shown() == usual && !showsArrows)
                await post(.mouseMoved, NSPoint(x: end.x + (place.x - 0.5) * 120, y: end.y + (place.y - 0.5) * 120), pause: 150)
                pointer("no arrows after dragging \(place.name) and going on", shown() == usual && !showsArrows)
            }
        }
        await post(.mouseMoved, before)
        window.close()
        print("\(count - failures) of \(count) right, with the real pointer\(canPost ? "" : " but events only from here")")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
