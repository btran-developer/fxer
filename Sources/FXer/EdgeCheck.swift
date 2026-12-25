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
        for kind in ["list", "columns", "icons", "list with preview"] {
            Settings.showsPreview = kind == "list with preview"
            let browser = BrowserWindowController(path: folder, style: kind == "columns" ? .columns : kind == "icons" ? .icons : .list)
            let window = browser.window as! BrowserWindow
            window.setFrame(start, display: true)
            try? await Task.sleep(for: .milliseconds(600))
            drags(kind, window, window.edges, from: start)
        }
        let panel = PreviewPanel()
        panel.setFrame(start, display: true)
        drags("preview", panel, panel.edges, from: start)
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

    /// Needs a Mac that nobody is using.
    static func onScreen(_ folder: String) async -> Never {
        let browser = AppDelegate.shared.openWindow(at: folder)
        guard let window = browser.window as? BrowserWindow, let main = NSScreen.screens.first else { exit(1) }
        NSApp.activate()
        let area = NSScreen.main!.visibleFrame, start = NSRect(x: area.minX + 300, y: area.minY + 250, width: 1000, height: 640)
        let before = NSEvent.mouseLocation
        func global(_ point: NSPoint) -> CGPoint { CGPoint(x: point.x, y: main.frame.maxY - point.y) }
        // Without the permission, which this never asks for, macOS drops such events. Then only a hand can tell.
        let canPost = CGPreflightPostEventAccess()
        print(canPost ? "moving the real pointer" : "STOPPED: this copy may not move the pointer (Privacy & Security > Accessibility). Try by hand.")
        guard canPost else { window.close(); exit(2) }
        func post(_ type: CGEventType, _ point: NSPoint) async {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: global(point), mouseButton: .left)?.post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(40))
        }
        for place in places {
            for depth in [1, 4] as [CGFloat] {
                window.setFrame(start, display: true)
                await post(.mouseMoved, NSPoint(x: start.midX, y: start.midY))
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
            }
        }
        await post(.mouseMoved, before)
        window.close()
        print("\(count - failures) of \(count) right, with the real pointer")
        exit(failures == 0 ? 0 : 1)
    }
}
#endif
