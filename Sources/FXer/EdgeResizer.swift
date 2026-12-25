import AppKit
import FXCore

/// Resizing by the window's edges. AppKit's own zone reaches some three points into the window, and at the rounded corners of macOS 26
/// it is mostly outside of what can be seen. This one is wider and all inside, with the pointer that says so.
/// Beyond the window's edge everything stays AppKit's.
final class EdgeResizer: NSResponder {
    private unowned let window: NSWindow
    private var drag: (edges: WindowEdges, frame: NSRect, pointer: NSPoint)?
    private var isShowingPointer = false
    private(set) var edges: WindowEdges = []

    init(_ window: NSWindow) {
        self.window = window
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Once the window has its content.
    func attach() {
        // The pointer changes over windows in the back too, as long as FXer is in front.
        window.contentView?.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    /// Before the window sees it. True when there is nothing left to do.
    func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown:
            let edges = edges(at: event.locationInWindow)
            guard !edges.isEmpty else { return false }
            begin(edges, event)
            return true
        case .leftMouseDragged:
            guard drag != nil else { return false }
            move(event)
            return true
        case .leftMouseUp:
            guard drag != nil else { return false }
            end(event)
            return true
        case .cursorUpdate:
            // The view below would put its own pointer back.
            let edges = edges(at: event.locationInWindow)
            guard drag != nil || !edges.isEmpty else { return false }
            show(drag?.edges ?? edges)
            return true
        default: return false
        }
    }

    /// Of a point in the window. None where macOS or a control comes first.
    func edges(at point: NSPoint) -> WindowEdges {
        guard window.styleMask.contains(.resizable), !window.styleMask.contains(.fullScreen), window.attachedSheet == nil else { return [] }
        let found = WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGrip, corner: Theme.cornerGrip)
        guard !found.isEmpty, let frame = window.contentView?.superview else { return [] }
        switch frame.hitTest(frame.convert(point, from: nil)) {
        // A scroll bar keeps all but what AppKit takes from it anyway.
        case is NSScroller: return WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGripOverScroller, corner: Theme.edgeGripOverScroller)
        case is NSButton, is NSSegmentedControl, is NSTextField: return []
        default: return found
        }
    }

    // MARK: Pointer

    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func cursorUpdate(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) { if drag == nil { edges = []; isShowingPointer = false } }

    private func hover(_ event: NSEvent) {
        guard drag == nil else { return }
        let found = edges(at: event.locationInWindow)
        if !found.isEmpty { return show(found) }
        guard isShowingPointer else { return }
        edges = []
        isShowingPointer = false
        // Back to what the view below wants, which was not told while the pointer was in the zone.
        NSCursor.arrow.set()
        guard let content = window.contentView else { return }
        window.invalidateCursorRects(for: content)
        content.superview?.hitTest(event.locationInWindow)?.cursorUpdate(with: event)
    }

    private func show(_ found: WindowEdges) {
        edges = found
        isShowingPointer = true
        pointer(for: found).set()
    }

    private func pointer(for edges: WindowEdges) -> NSCursor {
        let position: NSCursor.FrameResizePosition = switch edges {
        case .left: .left
        case .right: .right
        case .top: .top
        case .bottom: .bottom
        case [.top, .left]: .topLeft
        case [.top, .right]: .topRight
        case [.bottom, .left]: .bottomLeft
        default: .bottomRight
        }
        // At its smallest there is only one way to go.
        let size = window.frame.size, least = window.minSize
        let isSmallest = (edges.isDisjoint(with: [.left, .right]) || size.width <= least.width) && (edges.isDisjoint(with: [.top, .bottom]) || size.height <= least.height)
        return .frameResize(position: position, directions: isSmallest ? .outward : .all)
    }

    // MARK: Dragging

    /// On the screen, at the time of the event: the window itself moves while its left side is dragged.
    private func place(of event: NSEvent) -> NSPoint {
        // A window that was never shown has no number, and its events no place on the screen.
        guard window.windowNumber > 0, let place = event.cgEvent?.location, let main = NSScreen.screens.first else { return window.convertPoint(toScreen: event.locationInWindow) }
        return NSPoint(x: place.x, y: main.frame.maxY - place.y)
    }

    private func begin(_ edges: WindowEdges, _ event: NSEvent) {
        if window.isVisible, !window.isKeyWindow { window is NSPanel ? window.orderFront(nil) : window.makeKeyAndOrderFront(nil) }
        show(edges)
        if event.clickCount == 2, let area = window.screen?.visibleFrame { return window.setFrame(edges.stretch(window.frame, to: area), display: true) }
        window.disableCursorRects()
        drag = (edges, window.frame, place(of: event))
    }

    private func move(_ event: NSEvent) {
        guard let drag else { return }
        let now = place(of: event)
        let screen = NSScreen.screens.first { $0.frame.contains(now) } ?? window.screen
        let frame = drag.edges.resize(drag.frame, by: CGVector(dx: now.x - drag.pointer.x, dy: now.y - drag.pointer.y), min: window.minSize, max: window.maxSize,
                                      ceiling: screen?.visibleFrame.maxY ?? .greatestFiniteMagnitude, fromCentre: event.modifierFlags.contains(.option))
        if frame != window.frame { window.setFrame(frame, display: true) }
        show(drag.edges)
    }

    private func end(_ event: NSEvent) {
        move(event)
        drag = nil
        window.enableCursorRects()
        hover(event)
    }
}

/// A window with tabs, taken by its edges as `EdgeResizer` says.
final class BrowserWindow: NSWindow {
    private(set) lazy var edges = EdgeResizer(self)

    override func sendEvent(_ event: NSEvent) { if !edges.handle(event) { super.sendEvent(event) } }
}
