import AppKit
import FXCore

/// The toolbar of a window of files. It only knows what its buttons send, and to whom; whether one can run is asked of the target, by AppKit.
final class WindowToolbar: NSObject, NSToolbarDelegate {
    struct Actions {
        let toggleSidebar, back, forward, up, pickView: Selector
    }

    let toolbar = NSToolbar(identifier: "browser")
    private let scene: WindowScene
    private weak var target: AnyObject?
    private let actions: Actions
    private var style: FolderStyle
    private weak var viewPicker: NSToolbarItemGroup?
    private weak var gap: PlacesGap?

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
        viewPicker?.selectedIndex = FolderStyle.allCases.firstIndex(of: style)!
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
        static let views = NSToolbarItem.Identifier("views")
        static let places = NSToolbarItem.Identifier("places")
        static let title = NSToolbarItem.Identifier("title")
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Tool.sidebar, Tool.places, Tool.back, Tool.forward, Tool.up, Tool.title, .flexibleSpace, Tool.views]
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
        case Tool.views: viewTool()
        case Tool.places: placesTool()
        case Tool.title: titleTool()
        default: nil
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
        scene.name.follow(places.splitView.bounds.width - start - 318)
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

    private func viewTool() -> NSToolbarItem {
        let images = [(Theme.Icon.icons, "Icons"), (Theme.Icon.list, "List"), (Theme.Icon.columns, "Columns"), (Theme.Icon.storage, "Storage")].map { NSImage(systemSymbolName: $0.0, accessibilityDescription: $0.1)! }
        let group = NSToolbarItemGroup(itemIdentifier: Tool.views, images: images, selectionMode: .selectOne, labels: ["Icons", "List", "Columns", "Storage"], target: target, action: actions.pickView)
        group.label = "View"
        for (item, tip) in zip(group.subitems, ["Icons (⌘1)", "List (⌘2)", "Columns (⌘3)", "Storage (⌘4)"]) { item.toolTip = tip }
        group.selectedIndex = FolderStyle.allCases.firstIndex(of: style)!
        viewPicker = group
        return group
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

extension NSToolbar {
    /// Without words below them, and without macOS's menu that offers those: tooltips say what each does.
    func showsIconsOnly() {
        displayMode = .iconOnly
        allowsDisplayModeCustomization = false
        allowsUserCustomization = false
    }
}
