#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Whether the window can be taken by its edges.
///
/// `--edges` never shows a window: it hands events to one that stays hidden. That proves where the zones are and what dragging does,
/// not that macOS brings the pointer there. `--edges-on-screen` moves the real pointer, so nobody should be using the Mac.
enum EdgeCheck {
    private static var failures = 0, count = 0
    private static var isOnScreen = false

    private static func check(_ name: String, _ isRight: Bool) {
        if isOnScreen {
            SelfTest.stopInTheDark(after: count, failed: failures)
            if !isRight, !NSApp.isActive {
                print("STOPPED after \(count) checks, \(failures) failed: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "another app") came to the front. Run it again without using the Mac.")
                exit(2)
            }
        }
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
        setlinebuf(stdout)
        let area = NSScreen.main!.visibleFrame
        let start = NSRect(x: area.minX + 300, y: area.minY + 250, width: 1000, height: 640)
        // What the checks need besides, in a place of its own: written into `folder`, it made the second run another one than the first.
        let made = NSTemporaryDirectory() + "fxer-edges-" + UUID().uuidString
        for name in ["some", "empty"] { try? FileManager.default.createDirectory(atPath: made + "/" + name, withIntermediateDirectories: true) }
        for i in 1...60 { FileManager.default.createFile(atPath: made + "/some/file\(i).txt", contents: nil) }
        for kind in ["list", "columns", "icons", "list with preview", "all buttons and preview"] {
            Settings.showsPreview = kind.hasSuffix("preview")
            let browser = BrowserWindowController(path: folder, style: kind == "columns" ? .columns : kind == "icons" ? .icons : .list)
            let window = browser.window as! BrowserWindow
            window.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            // The bar of Review Changes has the most to fit in.
            if kind.hasPrefix("all") { browser.list.changesBar.show(.sinceLooked, of: [(.sinceCommit, 1234), (.sinceLooked, 1234), (.answers, 1234)], note: BrowserModel.ChangeScope.sinceLooked.note, count: 1234, marked: 1234, comments: 1234) }
            drags(kind, window, window.edges, from: start)
            await pointers(kind, window, window.edges, from: start)
        }
        for kind in ["list", "icons", "columns"] {
            Settings.showsPreview = kind != "columns"
            let browser = BrowserWindowController(path: folder, style: kind == "columns" ? .columns : kind == "icons" ? .icons : .list)
            let window = browser.window as! BrowserWindow
            window.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            if kind == "columns" {
                await leftovers("columns, one", browser)
                // The second column comes only from a folder that was opened in the first.
                for path in [made, made + "/some"] {
                    browser.model.open(path)
                    try? await Task.sleep(for: .milliseconds(600))
                }
            }
            await dividers(kind, window)
            await leftovers(kind, browser)
            // The preview's edge was dragged, and that holds for every window.
            Settings.previewShare = nil
            withExtendedLifetime(browser) {}
        }
        // Rows, no rows and no folder: whatever `folder` holds, each is tried in each view. Something else is under the pointer every time.
        for style in FolderStyle.allCases {
            for (name, path) in [("full", made + "/some"), ("empty", made + "/empty"), ("missing", made + "/missing")] {
                Settings.showsPreview = false
                let browser = BrowserWindowController(path: path, style: style)
                browser.window!.setFrame(start, display: true)
                try? await Task.sleep(for: .milliseconds(600))
                let isRight = switch browser.model.phase { case .ready: browser.model.items.count == (name == "full" ? 60 : 0) && name != "missing"; case .failed: name == "missing"; default: false }
                check("\(style), \(name) folder: it shows", isRight)
                await leftovers("\(style), \(name) folder", browser)
                withExtendedLifetime(browser) {}
            }
        }
        do {
            let words = made + "/some/words"
            try? FileManager.default.createDirectory(atPath: words, withIntermediateDirectories: true)
            try? "let words = 1\n".write(toFile: words + "/words.swift", atomically: true, encoding: .utf8)
            Settings.showsPreview = true
            let browser = BrowserWindowController(path: words, style: .list)
            browser.window!.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            browser.showFilter(nil)
            browser.list.selectForTest("words.swift")
            try? await Task.sleep(for: .milliseconds(900))
            await leftovers("words", browser)
            withExtendedLifetime(browser) {}
        }
        for (kind, style) in [("Markdown", FolderStyle.list), ("Markdown in columns", .columns)] {
            Settings.showsPreview = style == .list
            let browser = BrowserWindowController(path: makeProse(in: made), style: style)
            browser.window!.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            browser.list.selectForTest("tides.md")
            try? await Task.sleep(for: .milliseconds(900))
            check("\(kind): it shows", all(browser.window!.contentView!).contains { ($0 as? NSTextView)?.string.hasPrefix("Tides") == true })
            await dividers(kind, browser.window!)
            withExtendedLifetime(browser) {}
        }
        ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
        if let window = ManualWindowController.shared?.window {
            window.setFrame(start, display: true)
            window.layoutIfNeeded()
            await dividers("manual", window)
        }
        let panel = PreviewPanel()
        panel.setFrame(start, display: true)
        drags("preview", panel, panel.edges, from: start)
        await pointers("preview", panel, panel.edges, from: start)
        panel.contentView = nil
        try? FileManager.default.removeItem(atPath: made)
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
        /// macOS can wake FXer late, as when a display goes on, and then this Mac was busy and no arrow stuck. So how late it was is said, and only half a second is a fault.
        func wait(_ name: String, until isDone: () -> Bool) async {
            let begin = ContinuousClock.now
            await look()
            while !isDone(), ContinuousClock.now - begin < .milliseconds(500) { try? await Task.sleep(for: .milliseconds(5)) }
            let took = ContinuousClock.now - begin
            if took > Theme.pointerCheck * 4 { print("late  \(name): after \(took.formatted(.units(allowed: [.milliseconds])))") }
            check(name, isDone())
        }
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
            await wait(from("gone further out, unannounced"), until: isBack)
            arrive(place)
            pointer = point(place, -60, of: start)
            resizer.mouseExited(with: crossing(.mouseExited))
            check(from("gone at once when it leaves quickly"), isBack())
            arrive(place)
            resizer.mouseMoved(with: event(.mouseMoved, point(place, 40, of: start), in: window))
            check(from("gone at once inwards"), isBack())
            arrive(place)
            pointer = middle
            await wait(from("gone after a jump to the middle, unannounced"), until: isBack)
            // As AppKit leaves them, when the pointer jumps from its zone past ours.
            NSCursor.frameResize(position: .left, directions: .all).set()
            resizer.mouseEntered(with: crossing(.mouseEntered))
            check(from("AppKit's own arrows are gone in the middle"), isBack())
        }
        let place = places[5]
        // As it happens: FXer has set the arrow, and macOS still shows the other ones until the rectangles are applied anew.
        var isStuck = true, looks = 0, renewals = 0
        resizer.surroundings.renew = { _ in (isStuck, renewals) = (false, renewals + 1) }
        let stuck = EdgeResizer.Look(EdgeResizer.arrows[0])
        resizer.surroundings.shown = {
            looks += 1
            return isStuck ? stuck : EdgeResizer.Look(.arrow)
        }
        arrive(place)
        pointer = middle
        resizer.mouseMoved(with: event(.mouseMoved, middle, in: window))
        await look()
        check("\(kind), pointer: arrows that macOS kept are taken away, once", renewals == 1 && isBack())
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
            check("\(kind), pointer: nothing is touched when \(name)", NSCursor.current === other && renewals == 1)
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

    /// Where the pointer is, for windows that are never shown.
    private final class Hand {
        var place = NSPoint.zero, isPressed = false
        weak var top: NSWindow?
    }

    private struct Line {
        let name: String
        let view: NSView
        /// In the window.
        var x: () -> CGFloat
        /// Of the part that a drag to the right makes wider.
        var width: () -> CGFloat
        var heights: [CGFloat]
        /// Which way its part grows, and how far there is room for.
        var by: CGFloat
    }

    private static func all(_ view: NSView) -> [NSView] { view.isHidden ? [] : [view] + view.subviews.flatMap(all) }

    /// With Markdown in the preview, whose text begins right at the divider.
    private static func makeProse(in folder: String) -> String {
        let prose = folder + "/some/prose"
        try? FileManager.default.createDirectory(atPath: prose, withIntermediateDirectories: true)
        try? ("# Tides\n\n" + String(repeating: "The water comes and goes twice a day, and the harbour master writes it down.\n\n", count: 40)).write(toFile: prose + "/tides.md", atomically: true, encoding: .utf8)
        return prose
    }

    private static func lines(in window: NSWindow) -> [Line] {
        let title = window.contentLayoutRect.maxY + 20
        return all(window.contentView!).flatMap { view -> [Line] in
            if let split = view as? NSSplitView, split.arrangedSubviews.count == 2, !split.isSubviewCollapsed(split.arrangedSubviews[0]), !split.isSubviewCollapsed(split.arrangedSubviews[1]) {
                let isSide = split.superview == nil || split.convert(NSPoint.zero, to: nil).x < 100
                return [Line(name: isSide ? "sidebar" : "preview", view: split, x: { split.convert(NSPoint(x: split.arrangedSubviews[0].frame.maxX + split.dividerThickness / 2, y: 0), to: nil).x },
                             width: { split.layoutSubtreeIfNeeded(); return split.arrangedSubviews[0].frame.width }, heights: isSide ? [60, 200, 330, title] : [60, 200, 330], by: isSide ? 40 : -20)]
            }
            if let line = view as? ColumnDivider, let pane = line.superview, line.window != nil, pane.frame.width > 60 {
                return [Line(name: "column at \(Int(pane.convert(pane.bounds, to: nil).minX))", view: line, x: { window.layoutIfNeeded(); return line.convert(NSPoint(x: line.bounds.midX, y: 0), to: nil).x },
                             width: { window.layoutIfNeeded(); return pane.frame.width }, heights: [60, 200, 330], by: 20)]
            }
            return []
        }
    }

    private static func resizer(of window: NSWindow) -> EdgeResizer? { (window as? ResizingWindow)?.edges }

    /// The arrows show exactly where a press resizes. "Shown" is the pointer that FXer asks for; what macOS makes of it only the screen can say.
    private static func dividers(_ kind: String, _ window: NSWindow) async {
        guard let resizer = resizer(of: window), let frame = window.contentView?.superview else { return check("\(kind): has the rule for dividers", false) }
        let hand = Hand()
        hand.top = window
        resizer.surroundings = .init(pointer: { hand.place }, isPressed: { hand.isPressed }, isInUse: { _ in true }, window: { _ in hand.top }, shown: { .init(.arrow) })
        defer { resizer.surroundings = .init() }
        func screen(_ x: CGFloat, _ y: CGFloat) -> NSPoint { window.convertPoint(toScreen: NSPoint(x: x, y: y)) }
        func hit(_ x: CGFloat, _ y: CGFloat) -> NSView? { frame.hitTest(frame.convert(NSPoint(x: x, y: y), from: nil)) }
        func shows() -> Bool { NSCursor.current === NSCursor.resizeLeftRight }
        func move(_ x: CGFloat, _ y: CGFloat) {
            hand.place = screen(x, y)
            resizer.mouseMoved(with: event(.mouseMoved, hand.place, in: window))
        }
        /// As the window does it, which does nothing itself as long as it was never shown. The rest of the drag waits in the queue.
        func drag(_ x: CGFloat, _ y: CGFloat, by distance: CGFloat) async {
            // From the run loop, as a real press comes. AppKit's loop inside a task of Swift's upsets its bookkeeping, and closing the window crashes.
            await withCheckedContinuation { done in
                RunLoop.main.perform { MainActor.assumeIsolated { press(x, y, by: distance) }; done.resume() }
            }
        }
        func press(_ x: CGFloat, _ y: CGFloat, by distance: CGFloat) {
            let target = hit(x, y), from = screen(x, y), to = screen(x + distance, y)
            let down = event(.leftMouseDown, from, in: window)
            guard !resizer.handle(down), let target else { return }
            if target is ColumnDivider {
                target.mouseDown(with: down)
                target.mouseDragged(with: event(.leftMouseDragged, to, in: window))
            } else {
                for type in [NSEvent.EventType.leftMouseDragged, .leftMouseDragged, .leftMouseUp] { NSApp.postEvent(event(type, to, in: window), atStart: false) }
                target.mouseDown(with: down)
                while NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: nil, inMode: .eventTracking, dequeue: true) != nil {}
            }
            hand.place = to
            resizer.didSend(event(.leftMouseUp, to, in: window))
        }
        for text in all(window.contentView!).compactMap({ $0 as? NSTextView }) where !text.isFieldEditor {
            guard let manager = text.layoutManager, let container = text.textContainer, text.visibleRect.width > 0 else { continue }
            manager.ensureLayout(for: container)
            let used = manager.usedRect(for: container), place = text.convert(NSPoint(x: text.textContainerOrigin.x + used.minX, y: 0), to: nil)
            print("     \(kind): \(type(of: text)) begins at \(place.x), \(container.size.width) wide, \(used.height) high")
        }
        let found = lines(in: window)
        check("\(kind): dividers found: \(found.map(\.name).joined(separator: ", "))", found.count >= (kind == "manual" ? 1 : kind == "columns" ? 3 : 2))
        for line in found {
            let name = "\(kind), \(line.name)"
            for y in line.heights {
                var wrong: [String] = [], reach: [CGFloat] = [], bars = 0
                let isInToolbar = y > window.contentLayoutRect.maxY
                for offset in stride(from: CGFloat(-14), through: 14, by: 0.5) {
                    let x = line.x()
                    // From the line itself, so that arrows that stay on are found.
                    move(x, y)
                    let onLine = shows()
                    move(x + offset, y)
                    let view = hit(x + offset, y), takes = view === line.view || isInToolbar && (view is PlacesGap || view.map { "\(type(of: $0))".contains("Separator") } ?? false)
                    if takes { reach.append(offset) }
                    // A scroll bar beside the divider keeps its clicks, so the grip ends there.
                    if view is NSScroller, (-4.5...4).contains(offset) { bars += 1 }
                    if !onLine || shows() != takes { wrong.append("\(offset): \(shows() ? "arrows" : "none") over \(view.map { "\(type(of: $0))" } ?? "nothing")") }
                    // AppKit says that the pointer is over something else by this event alone.
                    NSCursor.resizeLeftRight.set()
                    if !takes {
                        move(x, y)
                        hand.place = screen(x + offset, y)
                        resizer.cursorUpdate(with: NSEvent.enterExitEvent(with: .cursorUpdate, location: NSPoint(x: x + offset, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                                           context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
                        if shows() { wrong.append("\(offset): arrows stay on") }
                    }
                }
                check("\(name), height \(Int(y)): arrows exactly where it takes the click (\(reach.first ?? 0) to \(reach.last ?? 0))", wrong.isEmpty)
                check("\(name), height \(Int(y)): the grip is nine points wide (\(CGFloat(reach.count) / 2)\(bars > 0 ? ", and \(CGFloat(bars) / 2) of a scroll bar" : ""))",
                      reach.count + bars == 18 && bars <= 2 && reach.last! - reach.first! == CGFloat(reach.count - 1) / 2)
                if !wrong.isEmpty { print("     \(wrong.count) wrong: \(wrong.prefix(4).joined(separator: "; "))") }
                // Text hears of the pointer by itself, and after us: its own area then sets its own pointer.
                var texts = Set<String>()
                all(window.contentView!).compactMap { $0 as? NSTextView }.forEach { $0.updateTrackingAreas() }
                for offset in reach {
                    let x = line.x() + offset
                    move(x, y)
                    for text in all(window.contentView!).compactMap({ $0 as? NSTextView }) where text.trackingAreas.contains(where: { $0.owner === text }) && text.convert(text.visibleRect, to: nil).contains(NSPoint(x: x, y: y)) {
                        // What its area sends when the pointer comes in. In a window that is never shown, text does nothing about a move alone.
                        text.cursorUpdate(with: NSEvent.enterExitEvent(with: .cursorUpdate, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                                       context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)!)
                        if !shows() { texts.insert("\(type(of: text)) at \(offset)") }
                    }
                }
                check("\(name), height \(Int(y)): no text takes the pointer on the grip\(texts.isEmpty ? "" : ": \(texts.sorted().prefix(3)), \(texts.count) places")", texts.isEmpty)
                // Another divider may be right there, with arrows of its own.
                let far = [200, 170, 230].map { line.x() + $0 * (line.x() > 500 ? -1 : 1) }.first { !(hit($0, y) is any Dividing) }
                if let far { move(far, y) }
                check("\(name), height \(Int(y)): no arrows far away", far != nil && !shows())
                /// The toolbar's gap follows the sidebar a turn of the run loop later: AppKit ignores a new width during layout. A hand is slower than that, this check isn't.
                func follow() async {
                    guard isInToolbar else { return }
                    let start = ContinuousClock.now
                    while !(hit(line.x(), y) is PlacesGap && hit(line.x() + 4, y) is PlacesGap && !(hit(line.x() + 14, y) is PlacesGap)), start.duration(to: .now) < .seconds(1) { try? await Task.sleep(for: .milliseconds(5)) }
                    let late = start.duration(to: .now)
                    if late > .milliseconds(100) { check("\(name), height \(Int(y)): the toolbar follows at once (\(late))", false) }
                }
                for offset in [reach.first, 0, reach.last].compactMap({ $0 }) where !isInToolbar || kind != "manual" {
                    let before = line.width(), x = line.x()
                    move(x + offset, y)
                    await drag(x + offset, y, by: line.by)
                    let after = line.width()
                    await follow()
                    check("\(name), height \(Int(y)): a press at \(offset) resizes, \(Int(before)) to \(Int(after))", abs(after - before - line.by) < 1.5)
                    move(x + offset + line.by * 4, y)
                    check("\(name), height \(Int(y)): no arrows after that drag", !shows() && !resizer.isOnDivider && window.isMovable)
                    move(line.x(), y)
                    await drag(line.x(), y, by: before - after)
                    await follow()
                    if isInToolbar { check("\(name), height \(Int(y)): and back again, \(Int(line.width()))", abs(line.width() - before) < 1.5) }
                }
            }
            // The button stays down and the pointer runs ahead, past where the divider can go.
            let x = line.x(), y: CGFloat = 200
            move(x, y)
            hand.isPressed = true
            _ = resizer.handle(event(.leftMouseDown, screen(x, y), in: window))
            hand.place = screen(x + 60, y)
            try? await Task.sleep(for: Theme.pointerCheck * 3)
            check("\(name): arrows all through a drag", shows())
            hand.isPressed = false
            resizer.didSend(event(.leftMouseUp, hand.place, in: window))
            check("\(name): none once the button is up elsewhere", !shows())
            for (how, place, other) in [("jumps out of the window", NSPoint(x: -300, y: y), window as NSWindow?), ("goes over another window", NSPoint(x: x, y: y), nil)] {
                hand.top = window
                move(x, y)
                let had = shows()
                hand.top = other
                hand.place = window.convertPoint(toScreen: place)
                try? await Task.sleep(for: Theme.pointerCheck * 3)
                check("\(name): gone when the pointer \(how), unannounced", had && !shows())
            }
            move(x, y)
            check("\(name): none where another window covers it", !shows())
            hand.top = window
            if line.name == "preview", let split = line.view as? NSSplitView {
                let bar = NSScroller(frame: NSRect(x: split.arrangedSubviews[0].bounds.maxX - 15, y: 0, width: 15, height: 400))
                split.arrangedSubviews[0].addSubview(bar)
                let edge = line.x() - 0.5
                check("\(name): a scroll bar beside it keeps its clicks", hit(edge - 3, y) is NSScroller && hit(edge - 12, y) is NSScroller && hit(edge - 1, y) === split)
                move(edge - 3, y)
                check("\(name): and has no arrows", !shows())
                bar.removeFromSuperview()
            }
            if line.name == "sidebar", kind == "columns", let split = line.view as? NSSplitView {
                for (to, width, isHidden) in [(CGFloat(700), CGFloat(320), false), (150, 184, false), (20, 184, true)] {
                    await drag(line.x(), y, by: to - line.x())
                    split.layoutSubtreeIfNeeded()
                    check("\(name): dragged to \(Int(to)) it is \(isHidden ? "hidden" : "\(Int(width)) wide") (\(split.arrangedSubviews[0].frame.width))", split.isSubviewCollapsed(split.arrangedSubviews[0]) == isHidden && (isHidden || split.arrangedSubviews[0].frame.width == width))
                }
                var wrong = 0
                for y in line.heights { for x in stride(from: CGFloat(6), through: 260, by: 1) {
                    move(x, y)
                    let view = hit(x, y), takes = view is any Dividing || view.map { "\(type(of: $0))".contains("Separator") } ?? false
                    if shows() != takes { wrong += 1 }
                    if takes, !(view is ColumnDivider), x.truncatingRemainder(dividingBy: 4) == 0 { print("     hidden sidebar: \(view.map { "\(type(of: $0))" } ?? "") takes clicks at \(x), \(y)") }
                } }
                check("\(name): hidden, the arrows still agree with the clicks", wrong == 0)
            }
        }
        // Straight from an arrow to text: the text says which pointer it wants.
        if kind == "manual", let page = ManualWindowController.shared?.page, let line = found.first {
            let y: CGFloat = 200, x = page.convert(NSPoint(x: page.bounds.midX, y: 0), to: nil).x
            check("\(kind): there is text to go to", hit(x, y) === page)
            move(line.x(), y)
            move(x, y)
            check("\(kind): from the divider to text, the pointer is the text's", NSCursor.current === NSCursor.iBeam)
        }
        NSCursor.arrow.set()
    }

    /// Pointers of something else, when the pointer has gone on to something without one.
    private static func leftovers(_ kind: String, _ browser: BrowserWindowController) async {
        let window = browser.window as! BrowserWindow, resizer = window.edges, frame = window.contentView!.superview!, hand = Hand()
        hand.top = window
        resizer.surroundings = .init(pointer: { hand.place }, isPressed: { hand.isPressed }, isInUse: { _ in true }, window: { _ in hand.top }, shown: { .init(.arrow) })
        defer { resizer.surroundings = .init(); NSCursor.arrow.set() }
        window.layoutIfNeeded()
        func hit(_ point: NSPoint) -> NSView? { frame.hitTest(frame.convert(point, from: nil)) }
        func tell(_ isMove: Bool, _ point: NSPoint) {
            hand.place = window.convertPoint(toScreen: point)
            if isMove { return resizer.mouseMoved(with: event(.mouseMoved, hand.place, in: window)) }
            resizer.cursorUpdate(with: NSEvent.enterExitEvent(with: .cursorUpdate, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                               trackingNumber: 0, userData: nil)!)
        }
        let pointers: [(String, NSCursor)] = [("the text pointer", .iBeam), ("the hand", .pointingHand), ("a title's arrows", .columnResize), ("a divider's arrows", .resizeLeftRight), ("an edge's arrows", EdgeResizer.arrows[0])]
        let keyboard = browser.list.keyboardView, area = keyboard.convert(keyboard.visibleRect, to: nil), sidebar = browser.sidebar.view.convert(browser.sidebar.view.bounds, to: nil)
        let row = NSPoint(x: area.midX, y: area.maxY - 40)
        for (name, point) in [("the rows", row), ("the empty part below them", NSPoint(x: area.midX, y: area.minY + 30)), ("the places", NSPoint(x: sidebar.midX, y: sidebar.midY))] {
            for (what, cursor) in pointers {
                cursor.set()
                tell(false, point)
                check("\(kind): \(what) goes when macOS says that it is over \(name) (\(hit(point).map { "\(type(of: $0))" } ?? "nothing"))", NSCursor.current === NSCursor.arrow)
                guard cursor !== EdgeResizer.arrows[0] else { continue }
                cursor.set()
                tell(true, point)
                check("\(kind): \(what) goes when it only moves over \(name)", NSCursor.current === NSCursor.arrow)
            }
        }
        hand.top = nil
        NSCursor.iBeam.set()
        tell(false, row)
        check("\(kind): nothing is touched under another window", NSCursor.current === NSCursor.iBeam)
        hand.top = window
        hand.isPressed = true
        NSCursor.columnResize.set()
        tell(false, row)
        tell(true, row)
        check("\(kind): a title's arrows stay while the button is down", NSCursor.current === NSCursor.columnResize)
        hand.isPressed = false
        resizer.didSend(event(.leftMouseDown, hand.place, in: window))
        check("\(kind): and go once it is up", NSCursor.current === NSCursor.arrow)
        if kind == "words" || kind == "list", let titles = browser.list.table.headerView, !titles.isHidden {
            var wrong: [String] = []
            for column in 0..<browser.list.table.numberOfColumns {
                let border = titles.headerRect(ofColumn: column).maxX, isLast = column == browser.list.table.numberOfColumns - 1
                for offset in stride(from: isLast ? -5 : -3, through: isLast ? 3 : 1.5, by: 0.5) as StrideThrough<CGFloat> {
                    let point = titles.convert(NSPoint(x: border + offset, y: titles.bounds.midY), to: nil)
                    guard hit(point) === titles else { continue }
                    for isMove in [true, false] {
                        NSCursor.columnResize.set()
                        tell(isMove, point)
                        if NSCursor.current !== NSCursor.columnResize { wrong.append("\(column) at \(offset)") }
                    }
                }
            }
            check("\(kind): arrows stay on the borders between the titles", wrong.isEmpty)
            if !wrong.isEmpty { print("     \(wrong.prefix(6))") }
            let name = titles.headerRect(ofColumn: 0)
            NSCursor.columnResize.set()
            tell(false, titles.convert(NSPoint(x: name.midX, y: name.midY), to: nil))
            check("\(kind): and go in the middle of a title", NSCursor.current === NSCursor.arrow)
        }
        if kind == "words" {
            func all(_ view: NSView) -> [NSView] { view.isHidden ? [] : [view] + view.subviews.flatMap(all) }
            let field = browser.list.filterBar.field, text = field.convert(NSPoint(x: field.searchTextBounds.midX, y: field.bounds.midY), to: nil)
            let code = all(browser.sidePreview).compactMap { $0 as? NSTextView }.first
            let inCode = code.map { $0.convert(NSPoint(x: $0.visibleRect.midX, y: $0.visibleRect.midY), to: nil) }
            check("words: there is a preview's text", inCode != nil)
            for (name, point) in [("the filter field, being edited", text), ("the preview's text", inCode ?? .zero)] {
                for isMove in [true, false] {
                    NSCursor.iBeam.set()
                    tell(isMove, point)
                    check("words: the text pointer stays in \(name) (\(hit(point).map { "\(type(of: $0))" } ?? "nothing"))", NSCursor.current === NSCursor.iBeam)
                }
            }
            browser.list.selectForTest("words.swift")
            window.makeFirstResponder(browser.list.table)
            browser.list.beginRename()
            let editor = window.firstResponder as? NSTextView
            check("words: a name is being edited", editor != nil)
            if let editor {
                let name = editor.convert(NSPoint(x: editor.visibleRect.minX + 20, y: editor.visibleRect.midY), to: nil)
                for isMove in [true, false] {
                    NSCursor.iBeam.set()
                    tell(isMove, name)
                    check("words: the text pointer stays in the name being edited (\(hit(name).map { "\(type(of: $0))" } ?? "nothing"))", NSCursor.current === NSCursor.iBeam)
                }
                editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            }
            window.makeFirstResponder(browser.list.table)
            NSCursor.iBeam.set()
            tell(false, text)
            check("words: and in the filter field without the keyboard (\(hit(text).map { "\(type(of: $0))" } ?? "nothing"))", NSCursor.current === NSCursor.iBeam)
        }
        NSCursor.arrow.set()
        let clock = ContinuousClock(), move = event(.mouseMoved, window.convertPoint(toScreen: row), in: window)
        let time = clock.measure { for _ in 0..<2000 { resizer.mouseMoved(with: move) } } / 2000
        check("\(kind): moving over the rows costs little (\(time))", time < .microseconds(200))
    }

    /// From the borders of the titles, and from text, down to the rows.
    private static func leftoversOnScreen(_ folder: String, _ start: NSRect, canPost: Bool) async {
        let words = folder + "/some/words"
        try? FileManager.default.createDirectory(atPath: words, withIntermediateDirectories: true)
        try? "let words = 1\n".write(toFile: words + "/words.swift", atomically: true, encoding: .utf8)
        Settings.showsPreview = true
        Settings.style = .list
        // The preview's edge was dragged before, and with that share there would be no room for the size and the kind.
        Settings.previewShare = nil
        let browser = AppDelegate.shared.openWindow(at: words)
        guard let window = browser.window, let main = NSScreen.screens.first else { return check("words: opens", false) }
        // Wide enough for all four titles beside the preview.
        window.setFrame(NSRect(x: start.minX - 200, y: start.minY, width: 1300, height: start.height), display: true)
        try? await Task.sleep(for: .milliseconds(600))
        browser.showFilter(nil)
        browser.list.selectForTest("words.swift")
        try? await Task.sleep(for: .milliseconds(1000))
        func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func send(_ type: CGEventType, _ point: NSPoint) {
            let place = window.convertPoint(toScreen: point), global = CGPoint(x: place.x, y: main.frame.maxY - place.y)
            if canPost { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: global, mouseButton: .left)?.post(tap: .cghidEventTap); return }
            CGWarpMouseCursorPosition(global)
            let made: NSEvent.EventType = switch type { case .leftMouseDown: .leftMouseDown; case .leftMouseDragged: .leftMouseDragged; case .leftMouseUp: .leftMouseUp; default: .mouseMoved }
            NSApp.postEvent(event(made, place, in: window), atStart: false)
        }
        func isShown(_ pointer: NSCursor) -> Bool { NSCursor.currentSystem.map { EdgeResizer.Look($0) == EdgeResizer.Look(pointer) } ?? false }
        let table = browser.list.table
        let rows = table.convert(NSPoint(x: table.visibleRect.midX, y: table.visibleRect.midY), to: nil)
        func leave(_ name: String, _ from: NSPoint, _ pointer: NSCursor, _ isSlow: Bool) async {
            let to = NSPoint(x: rows.x, y: rows.y)
            if isSlow { for step in 1...20 { send(.mouseMoved, NSPoint(x: from.x + (to.x - from.x) * CGFloat(step) / 20, y: from.y + (to.y - from.y) * CGFloat(step) / 20)); await pause(16) } } else { send(.mouseMoved, to) }
            var seen: [Bool] = []
            for wait in [60, 90, 350, 1000] { await pause(wait); seen.append(isShown(pointer)) }
            check("\(name): gone 60, 150, 500 and 1500 ms later", !seen.contains(true))
            if seen.contains(true) { print("     \(seen.map { $0 ? "still" : "-" }.joined(separator: " ")), for FXer \(NSCursor.current.image.size), at \(NSEvent.mouseLocation)") }
        }
        // Lines has no title here: only the list of a branch's changes shows it.
        let shown = table.tableColumns.indices.filter { !table.tableColumns[$0].isHidden }
        check("words: all four titles are there", shown.map { table.tableColumns[$0].identifier.rawValue } == ["name", "modified", "size", "kind"])
        if let titles = table.headerView {
            for column in shown {
                for isDragged in [false, true] {
                    for isSlow in [true, false] {
                        let name = "border after \(table.tableColumns[column].title), \(isDragged ? "dragged" : "only touched"), then \(isSlow ? "slowly" : "in one jump") to the rows"
                        func border() -> NSPoint { titles.convert(NSPoint(x: titles.headerRect(ofColumn: column).maxX - 1, y: titles.bounds.midY), to: nil) }
                        let from = border()
                        for step in 0...6 { send(.mouseMoved, NSPoint(x: from.x - 30 + 5 * CGFloat(step), y: from.y)); await pause(16) }
                        await pause(150)
                        check("\(name): arrows before", isShown(.columnResize))
                        guard isDragged else { await leave(name, from, .columnResize, isSlow); continue }
                        let widths = table.tableColumns.map(\.width), before = widths[column], to = NSPoint(x: from.x - 20, y: from.y)
                        send(.leftMouseDown, from)
                        for part in [0.5, 1, 0.6, 1] as [CGFloat] { send(.leftMouseDragged, NSPoint(x: from.x - 20 * part, y: from.y)); if canPost { await pause(30) } }
                        send(.leftMouseUp, to)
                        await pause(120)
                        check("\(name): the drag resizes, \(Int(before)) to \(Int(table.tableColumns[column].width))", abs(before - table.tableColumns[column].width - 20) < 2)
                        await leave(name, to, .columnResize, isSlow)
                        // All of them, because AppKit gave the room to another, and the last border would end up behind the preview.
                        for (column, width) in zip(table.tableColumns, widths) { column.width = width }
                        await pause(60)
                        check("\(name): put back", table.tableColumns.map(\.width) == widths && titles.headerRect(ofColumn: table.numberOfColumns - 1).maxX <= titles.visibleRect.maxX)
                    }
                }
            }
        }
        let field = browser.list.filterBar.field
        var texts = [("the filter field", field.convert(NSPoint(x: field.searchTextBounds.midX, y: field.bounds.midY), to: nil))]
        if let code = all(browser.sidePreview).compactMap({ $0 as? NSTextView }).first { texts.append(("the preview's text", code.convert(NSPoint(x: code.visibleRect.midX, y: code.visibleRect.midY), to: nil))) }
        check("words: both texts are there", texts.count == 2)
        for (name, from) in texts {
            for isSlow in [true, false] {
                send(.mouseMoved, NSPoint(x: from.x - 6, y: from.y)); await pause(60)
                send(.mouseMoved, from); await pause(200)
                let how = "from \(name) \(isSlow ? "slowly" : "in one jump") to the rows"
                check("\(how): the text pointer before", isShown(.iBeam))
                await leave(how, from, .iBeam, isSlow)
            }
        }
        window.close()
    }

    /// Dragging each divider, letting go, and moving away slowly, fast, or not at all once there. Judged by what macOS shows.
    private static func dividersOnScreen(_ kind: String, _ folder: String, _ start: NSRect, canPost: Bool) async {
        Settings.showsPreview = kind != "columns"
        Settings.style = kind == "columns" ? .columns : kind == "icons" ? .icons : .list
        var window: NSWindow
        if kind == "manual" {
            ManualWindowController.prepareForCheck(await ManualLibrary.loading.value)
            guard let own = ManualWindowController.shared?.window else { return check("manual: opens", false) }
            own.makeKeyAndOrderFront(nil)
            window = own
        } else {
            let browser = AppDelegate.shared.openWindow(at: kind == "Markdown" ? makeProse(in: folder) : folder)
            window = browser.window!
            try? await Task.sleep(for: .milliseconds(600))
            if kind == "Markdown" { browser.list.selectForTest("tides.md") }
            if kind == "columns" { browser.model.open(folder + "/some") }
        }
        window.setFrame(start, display: true)
        try? await Task.sleep(for: .milliseconds(800))
        guard let resizer = resizer(of: window), let main = NSScreen.screens.first else { return check("\(kind): has the rule for dividers", false) }
        func warp(_ place: NSPoint) { CGWarpMouseCursorPosition(CGPoint(x: place.x, y: main.frame.maxY - place.y)) }
        func screen(_ x: CGFloat, _ y: CGFloat) -> NSPoint { window.convertPoint(toScreen: NSPoint(x: x, y: y)) }
        func send(_ type: CGEventType, _ place: NSPoint) {
            if canPost { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: place.x, y: main.frame.maxY - place.y), mouseButton: .left)?.post(tap: .cghidEventTap); return }
            warp(place)
            let made: NSEvent.EventType = switch type { case .leftMouseDown: .leftMouseDown; case .leftMouseDragged: .leftMouseDragged; case .leftMouseUp: .leftMouseUp; default: .mouseMoved }
            NSApp.postEvent(event(made, place, in: window), atStart: false)
        }
        func pause(_ milliseconds: Int) async { try? await Task.sleep(for: .milliseconds(milliseconds)) }
        func isShown() -> Bool { NSCursor.currentSystem.map { EdgeResizer.Look($0) == EdgeResizer.Look(.resizeLeftRight) } ?? false }
        func reach(of line: Line) -> [CGFloat] {
            let frame = window.contentView!.superview!, x = line.x()
            return stride(from: CGFloat(-14), through: 14, by: 0.5).filter { frame.hitTest(frame.convert(NSPoint(x: x + $0, y: 200), from: nil)) === line.view }
        }
        /// A scroll bar keeps its clicks, as in `dividers`.
        func barsBeside(_ line: Line) -> Int {
            let frame = window.contentView!.superview!, x = line.x()
            return stride(from: CGFloat(-4.5), through: 4, by: 0.5).count { frame.hitTest(frame.convert(NSPoint(x: x + $0, y: 200), from: nil)) is NSScroller }
        }
        for line in lines(in: window) {
            // What lies beside a divider is often the same in another view: the places on the left, the list beside them with one file more or less,
            // and the preview with nothing in it.
            if kind == "Markdown", line.name == "sidebar" { continue }
            let sides: [CGFloat] = (kind == "icons" || kind == "columns") && line.name == "sidebar" ? [1] : kind == "icons" && line.name == "preview" ? [-1] : [1, -1]
            for side in sides {
                for isSlow in [true, false] {
                    let grip = reach(of: line), bars = barsBeside(line)
                    check("\(kind), \(line.name): the grip is nine points wide", grip.count + bars == 18 && bars <= 2)
                    // macOS tells where the real pointer is in whole points. On a Retina display a divider can be half a point beside them, and its outermost place then counts as outside.
                    let middle = screen(line.x(), 0).x
                    let ends = (grip.first.map { (middle + $0).rounded(.up) - middle }, grip.last.map { (middle + $0).rounded(.down) - middle })
                    for offset in [ends.0, 0, ends.1].compactMap({ $0 }) {
                        let name = "\(kind), \(line.name), taken at \(offset), then \(isSlow ? "slowly" : "in one jump") to the \(side > 0 ? "right" : "left")"
                        let y: CGFloat = 200, x = line.x()
                        // In from the side, step by step.
                        for step in 0...8 { send(.mouseMoved, screen(x + offset - 40 + 5 * CGFloat(step), y)); await pause(16) }
                        await pause(150)
                        let had = isShown(), before = line.width()
                        // Back and forth, as a hand does. The first events wait in the queue, where AppKit's own loop finds them.
                        send(.leftMouseDown, screen(x + offset, y))
                        for part in [0.5, 1, 0.6, 1] as [CGFloat] {
                            send(.leftMouseDragged, screen(x + offset + line.by * part, y))
                            if canPost { await pause(30) }
                        }
                        send(.leftMouseUp, screen(x + offset + line.by, y))
                        await pause(120)
                        check("\(name): arrows before, and the drag resizes, \(Int(before)) to \(Int(line.width()))", had && abs(line.width() - before - line.by) < 2)
                        let from = x + offset + line.by
                        if isSlow { for step in 1...20 { send(.mouseMoved, screen(from + side * 4 * CGFloat(step), y)); await pause(16) } } else { send(.mouseMoved, screen(from + side * 80, y)) }
                        var seen: [Bool] = []
                        for wait in [60, 90, 350, 1000] { await pause(wait); seen.append(isShown()) }
                        check("\(name): no arrows 60, 150, 500 and 1500 ms later", !seen.contains(true))
                        if seen.contains(true) { print("     \(seen.map { $0 ? "arrows" : "-" }.joined(separator: " ")), for FXer \(NSCursor.current.image.size), on divider \(resizer.isOnDivider), at \(NSEvent.mouseLocation)") }
                        // And back to where it was.
                        let now = line.x()
                        send(.mouseMoved, screen(now, y)); await pause(60)
                        send(.leftMouseDown, screen(now, y)); send(.leftMouseDragged, screen(now - line.by, y)); send(.leftMouseUp, screen(now - line.by, y)); await pause(120)
                    }
                }
            }
        }
        window.close()
    }

    /// Needs a Mac that nobody is using. Without the permission to post events, which this never asks for, it moves the pointer
    /// itself and tells the window where it came in, but not that it left. Drags are then handed to the window as well.
    static func onScreen(_ folder: String) async -> Never {
        isOnScreen = true
        SelfTest.stopInTheDark(after: 0, failed: 0)
        let browser = AppDelegate.shared.openWindow(at: folder)
        guard let window = browser.window as? BrowserWindow, let main = NSScreen.screens.first else { exit(1) }
        NSApp.activate()
        let area = NSScreen.main!.visibleFrame, start = NSRect(x: area.minX + 300, y: area.minY + 250, width: 1000, height: 640)
        let before = NSEvent.mouseLocation
        func global(_ point: NSPoint) -> CGPoint { CGPoint(x: point.x, y: main.frame.maxY - point.y) }
        let canPost = CGPreflightPostEventAccess()
        print("displays: \(NSScreen.screens.map { "\(Int($0.frame.width)) x \(Int($0.frame.height)) at \($0.backingScaleFactor)" }.joined(separator: ", "))")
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
        // First those where text begins at the divider.
        for kind in ["manual", "Markdown"] { await dividersOnScreen(kind, folder, start, canPost: canPost) }
        window.makeKeyAndOrderFront(nil)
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
        window.close()
        for kind in ["list", "icons", "columns"] { await dividersOnScreen(kind, folder, start, canPost: canPost) }
        await leftoversOnScreen(folder, start, canPost: canPost)
        await post(.mouseMoved, before)
        print("\(count - failures) of \(count) right, with the real pointer\(canPost ? "" : " but events only from here")")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
