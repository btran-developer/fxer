import AppKit
import FXCore

/// Resizing by the window's edges. AppKit's own zone reaches some three points into the window, and at the rounded corners of macOS 26
/// it is mostly outside of what can be seen. This one is wider and all inside, with the pointer that says so.
/// Beyond the window's edge everything stays AppKit's.
final class EdgeResizer: NSResponder {
    private unowned let window: NSWindow
    private var drag: (edges: WindowEdges, frame: NSRect, pointer: NSPoint)?
    private(set) var edges: WindowEdges = []
    var surroundings = Surroundings()

    /// What only the screen knows. The checks bring their own, because their windows are never shown.
    struct Surroundings {
        var pointer: () -> NSPoint = { NSEvent.mouseLocation }
        var isInUse: (NSWindow) -> Bool = { NSApp.isActive && $0.isVisible }
        /// FXer's window that a click there would reach. None when that is another app's.
        var window: (NSPoint) -> NSWindow? = { NSApp.window(withWindowNumber: NSWindow.windowNumber(at: $0, belowWindowWithWindowNumber: 0)) }
        /// The pointer that macOS shows, whatever FXer takes it for.
        var shown: () -> Look? = { NSCursor.currentSystem.map { Look($0) } }
    }

    /// Enough to tell the arrows from every other pointer.
    struct Look: Hashable {
        let width, height, x, y: CGFloat
        init(_ pointer: NSCursor) { (width, height, x, y) = (pointer.image.size.width, pointer.image.size.height, pointer.hotSpot.x, pointer.hotSpot.y) }
    }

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
        guard canResize else { return [] }
        let found = WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGrip, corner: Theme.cornerGrip)
        guard !found.isEmpty, let frame = window.contentView?.superview else { return [] }
        switch frame.hitTest(frame.convert(point, from: nil)) {
        // A scroll bar keeps all but what AppKit takes from it anyway.
        case is NSScroller: return WindowEdges.at(point, in: window.frame.size, side: Theme.edgeGripOverScroller, corner: Theme.edgeGripOverScroller)
        case is NSButton, is NSSegmentedControl, is NSTextField: return []
        default: return found
        }
    }

    private var canResize: Bool { window.styleMask.contains(.resizable) && !window.styleMask.contains(.fullScreen) && window.attachedSheet == nil }

    // MARK: Pointer

    override func mouseEntered(with event: NSEvent) { hover(event) }
    override func mouseMoved(with event: NSEvent) { hover(event) }
    override func cursorUpdate(with event: NSEvent) { hover(event) }
    override func mouseExited(with event: NSEvent) { settle(at: surroundings.pointer()) }

    /// The sky and the title bar move the window, and macOS may start that before the app hears of the click.
    private var isShowingPointer = false {
        didSet {
            guard isShowingPointer != oldValue else { return }
            window.isMovable = !isShowingPointer
            isShowingPointer ? watch() : watching?.cancel()
        }
    }

    /// macOS keeps the arrows of the app in front wherever the pointer goes, and does not always say that it has left: not when it jumps,
    /// when another window or app comes in front, or when this one closes. So look, as long as they show.
    private var watching: Task<Void, Never>?
    private func watch() {
        watching?.cancel()
        watching = Task { [weak self] in
            while true {
                try? await Task.sleep(for: Theme.pointerCheck)
                guard !Task.isCancelled else { return }
                guard let self else { return NSCursor.arrow.set() }
                if drag == nil { settle(at: surroundings.pointer()) }
            }
        }
    }

    private func hover(_ event: NSEvent) {
        // The pointer only moves without its button once the drag is over, even if nobody said so.
        if drag != nil, event.type == .mouseMoved { drag = nil }
        guard drag == nil else { return }
        let found = edges(at: event.locationInWindow)
        if !found.isEmpty { return show(found) }
        let place = window.convertPoint(toScreen: event.locationInWindow)
        if isShowingPointer { return settle(at: place) }
        // AppKit's own arrows, when the pointer jumped from its zone past ours.
        if event.type != .mouseMoved, Self.arrows.contains(where: { $0 === NSCursor.current }) { restore(at: place) }
    }

    /// Arrows only where a drag would resize: in our zone, and in AppKit's just outside the edge.
    private func settle(at place: NSPoint) {
        guard drag == nil, isShowingPointer else { return }
        let point = window.convertPoint(fromScreen: place)
        if canResize, surroundings.isInUse(window) {
            let bounds = NSRect(origin: .zero, size: window.frame.size), outer = Theme.edgeGripOutside
            guard bounds.contains(point) else {
                if bounds.insetBy(dx: -outer, dy: -outer).contains(point) { return }
                return letGo(at: place)
            }
            let found = surroundings.window(place) === window ? edges(at: point) : []
            if found == edges, !found.isEmpty { return }
            if !found.isEmpty { return show(found) }
        }
        letGo(at: place)
    }

    private func letGo(at place: NSPoint) {
        edges = []
        isShowingPointer = false
        restore(at: place)
        confirm()
    }

    /// macOS can go on showing the arrows while `NSCursor.current` says they are gone. Asking for the arrow once more is then skipped as done,
    /// so another pointer goes first, and in a step of its own, because only the last one of each step gets to the screen.
    /// It is the one that shows already, so nobody sees that. Text, links and dividers have pointers of their own and are left alone.
    private var confirming: Task<Void, Never>?
    private func confirm() {
        confirming?.cancel()
        confirming = Task { [weak self] in
            for _ in 0..<Theme.pointerChecksAfter {
                try? await Task.sleep(for: Theme.pointerCheck)
                guard !Task.isCancelled, let self, !isShowingPointer, surroundings.isInUse(window), NSCursor.current === NSCursor.arrow else { return }
                guard let shown = surroundings.shown(), let same = Self.arrows.first(where: { Look($0) == shown }) else { continue }
                same.set()
                try? await Task.sleep(for: .milliseconds(1))
                // In the zone again: then they belong there.
                if !isShowingPointer { restore(at: surroundings.pointer()) }
            }
        }
    }

    /// The arrow, or what the view there wants, which was not told while the pointer was in the zone.
    /// Never with `invalidateCursorRects`: macOS then shows the resize arrows again, while `NSCursor.current` says they are gone.
    private func restore(at place: NSPoint) {
        NSCursor.arrow.set()
        guard let below = surroundings.window(place), let frame = below.contentView?.superview else { return }
        let point = below.convertPoint(fromScreen: place)
        guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: below.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0) else { return }
        frame.hitTest(frame.convert(point, from: nil))?.cursorUpdate(with: event)
    }

    private func show(_ found: WindowEdges) {
        edges = found
        isShowingPointer = true
        pointer(for: found).set()
    }

    /// Every pointer that resizes a window. AppKit hands out the same objects each time.
    static let arrows: [NSCursor] = [.left, .right, .top, .bottom, .topLeft, .topRight, .bottomLeft, .bottomRight].flatMap { (position: NSCursor.FrameResizePosition) in
        [.frameResize(position: position, directions: .all), .frameResize(position: position, directions: .outward), .frameResize(position: position, directions: .inward)]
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
        if event.clickCount == 2, let area = window.screen?.visibleFrame {
            window.setFrame(edges.stretch(window.frame, to: area), display: true)
            return settle(at: place(of: event))
        }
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
        let place = place(of: event)
        move(event)
        drag = nil
        settle(at: place)
    }
}
