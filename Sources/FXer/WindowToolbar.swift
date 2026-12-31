import AppKit
import FXCore

/// The toolbar of a window of files. It only knows what its buttons send, and to whom; whether one can run is asked of the target, by AppKit.
final class WindowToolbar: NSObject, NSToolbarDelegate {
    struct Actions {
        let toggleSidebar, back, forward, up, pickView, search: Selector
    }

    let toolbar = NSToolbar(identifier: "browser")
    private let scene: WindowScene
    private weak var target: AnyObject?
    private let actions: Actions
    private var style: FolderStyle
    private var viewButtons: [ViewButton] = []
    private weak var gap: PlacesGap?
    private weak var search: NSToolbarItem?

    init(scene: WindowScene, style: FolderStyle, target: AnyObject, actions: Actions) {
        self.scene = scene
        self.style = style
        self.target = target
        self.actions = actions
        super.init()
        toolbar.delegate = self
        toolbar.showsIconsOnly()
    }

    func show(_ style: FolderStyle) {
        self.style = style
        for button in viewButtons { button.state = button.style == style ? .on : .off }
    }

    /// The widths that otherwise come a moment later. Not during layout.
    func settle() {
        gap?.invalidateIntrinsicContentSize()
        scene.name.invalidateIntrinsicContentSize()
    }

    private enum Tool {
        static let sidebar = NSToolbarItem.Identifier("sidebar")
        static let back = NSToolbarItem.Identifier("back")
        static let forward = NSToolbarItem.Identifier("forward")
        static let up = NSToolbarItem.Identifier("up")
        static let views = FolderStyle.allCases.map { NSToolbarItem.Identifier("view." + $0.rawValue) }
        static let places = NSToolbarItem.Identifier("places")
        static let title = NSToolbarItem.Identifier("title")
        static let search = NSToolbarItem.Identifier("search")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        // The space gives the search a glass of its own: it is no fifth view.
        [Tool.sidebar, Tool.places, Tool.back, Tool.forward, Tool.up, Tool.title, .flexibleSpace] + Tool.views + [.space, Tool.search]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier, willBeInsertedIntoToolbar: Bool) -> NSToolbarItem? {
        switch id {
        case Tool.sidebar: sidebarTool()
        case Tool.back: tool(id, "Back", Theme.Icon.back, "⌘[", actions.back)
        case Tool.forward: tool(id, "Forward", Theme.Icon.forward, "⌘]", actions.forward)
        case Tool.up: tool(id, "Enclosing Folder", Theme.Icon.up, "⌘↑", actions.up)
        case Tool.places: placesTool()
        case Tool.title: titleTool()
        case Tool.search: searchTool()
        default: Tool.views.firstIndex(of: id).map { viewTool(id, FolderStyle.allCases[$0]) }
        }
    }

    /// AppKit's own stays grey, because it only looks for AppKit's kind of sidebar. A split view as the target turns it down, too.
    private func sidebarTool() -> NSToolbarItem {
        let item = tool(Tool.sidebar, "Hide Sidebar", Theme.Icon.sidebar, "⌥⌘S", actions.toggleSidebar)
        scene.places.onHide = { [weak self, weak item] in
            guard let self, let item else { return }
            label(item, scene.places.isSidebarHidden ? "Show Sidebar" : "Hide Sidebar", Theme.Icon.sidebar, "⌥⌘S")
        }
        return item
    }

    private func placesTool() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: Tool.places), gap = PlacesGap(scene.splitView)
        item.view = gap
        self.gap = gap
        item.isBordered = false
        item.visibilityPriority = .high
        // AppKit makes no item narrower than a button, which is too much beside a hidden sidebar.
        scene.places.onResize = { [weak self, weak gap, weak item] in
            guard let self, let item else { return }
            gap?.follow()
            makeRoom()
            if item.isHidden != scene.places.isSidebarHidden { item.isHidden = scene.places.isSidebarHidden }
        }
        return item
    }

    /// For the name, beside the buttons, which always are as wide. With less than this left over, AppKit folds the four views into a menu.
    private func makeRoom() {
        let places = scene.places, start = places.isSidebarHidden ? 136 : places.splitView.arrangedSubviews[0].frame.maxX
        let room = places.splitView.bounds.width - start - 318, isTight = room - Theme.searchRoom < Theme.shortestName
        scene.name.follow(isTight ? room : room - Theme.searchRoom)
        guard search != nil else { return }
        for item in toolbar.items where item === search || item.itemIdentifier == .space { if item.isHidden != isTight { item.isHidden = isTight } }
    }

    /// In a narrow window it goes before the folder's name does, because ⌘K does the same.
    private func searchTool() -> NSToolbarItem {
        let item = tool(Tool.search, "Go to Anything", Theme.Icon.search, "⌘K", actions.search)
        item.visibilityPriority = .high
        search = item
        // The toolbar doesn't have it yet.
        Task { [weak self] in self?.makeRoom() }
        return item
    }

    private func titleTool() -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: Tool.title)
        item.view = scene.name
        item.label = "Folder"
        makeRoom()
        item.isBordered = false
        item.visibilityPriority = .low
        return item
    }

    /// Four buttons like Back and Forward, side by side on one glass, which macOS marks and hovers alike. One `NSSegmentedControl`, as `NSToolbarItemGroup` makes it,
    /// draws a line between any two that aren't chosen, whatever its style.
    private func viewTool(_ id: NSToolbarItem.Identifier, _ style: FolderStyle) -> NSToolbarItem {
        let (name, symbol, keys) = switch style {
        case .icons: ("Icons", Theme.Icon.icons, "⌘1")
        case .list: ("List", Theme.Icon.list, "⌘2")
        case .columns: ("Columns", Theme.Icon.columns, "⌘3")
        case .storage: ("Storage", Theme.Icon.storage, "⌘4")
        }
        let item = NSToolbarItem(itemIdentifier: id), button = ViewButton(style, NSImage(systemSymbolName: symbol, accessibilityDescription: name)!)
        button.target = self
        button.action = #selector(pick)
        button.toolTip = "\(name) (\(keys))"
        button.setAccessibilityLabel(name)
        item.view = button
        item.label = name
        item.toolTip = button.toolTip
        // The name gives way before one of these does.
        item.visibilityPriority = .high
        viewButtons.append(button)
        for button in viewButtons { button.setAccessibilityLinkedUIElements(viewButtons) }
        show(self.style)
        return item
    }

    /// A click turns a button on or off by itself, and another on the chosen one must not turn that off.
    @objc private func pick(_ sender: ViewButton) {
        show(sender.style)
        NSApp.sendAction(actions.pickView, to: target, from: sender)
    }

    private func tool(_ id: NSToolbarItem.Identifier, _ label: String, _ symbol: String, _ keys: String, _ action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: id)
        self.label(item, label, symbol, keys)
        item.isBordered = true
        item.target = target
        item.action = action
        return item
    }

    private func label(_ item: NSToolbarItem, _ label: String, _ symbol: String, _ keys: String) {
        item.label = label
        item.toolTip = "\(label) (\(keys))"
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    }
}

/// One of the choices for the view. Only one of them is on, which VoiceOver says as it does of radio buttons.
final class ViewButton: NSButton {
    let style: FolderStyle

    init(_ style: FolderStyle, _ image: NSImage) {
        self.style = style
        super.init(frame: .zero)
        self.image = image
        imagePosition = .imageOnly
        bezelStyle = .toolbar
        // AppKit marks a chosen button in bright blue while its window is in use. This kind shows no mark at all, and `draw` makes the soft one.
        setButtonType(.toggle)
        setAccessibilityElement(true)
        setAccessibilityRole(.radioButton)
        widthAnchor.constraint(equalToConstant: Theme.viewButton).isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var state: NSControl.StateValue { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        if state == .on {
            effectiveAppearance.performAsCurrentDrawingAppearance {
                Theme.viewMark.setFill()
                let size = Theme.viewMarkSize, area = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2, width: size.width, height: size.height)
                NSBezierPath(roundedRect: area, xRadius: size.height / 2, yRadius: size.height / 2).fill()
            }
        }
        super.draw(dirtyRect)
    }

    /// AppKit leaves one point between the second and the third, whatever their width, where a click did nothing.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) ?? (!isHidden && frame.insetBy(dx: -1, dy: 0).contains(point) ? self : nil) }

    override func mouseDown(with event: NSEvent) {
        // The button itself only answers inside its frame.
        if bounds.insetBy(dx: 0.5, dy: 0).contains(convert(event.locationInWindow, from: nil)) { super.mouseDown(with: event) } else { performClick(nil) }
    }

    override func accessibilityValue() -> Any? { NSNumber(value: state == .on) }
}

extension NSToolbar {
    /// Without words below them, and without macOS's menu that offers those: tooltips say what each does.
    func showsIconsOnly() {
        displayMode = .iconOnly
        allowsDisplayModeCustomization = false
        allowsUserCustomization = false
    }
}
