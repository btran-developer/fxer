import AppKit

/// The menu bar as a list: the one source for the palette's commands and the shortcuts window.
enum MenuCommands {
    struct Command {
        let item: NSMenuItem
        /// `Copy As: Full Path`
        let title: String
        let menu: String
        let keys: String
        /// Why it can't run now, or nil when it can.
        let obstacle: String?
    }

    /// - Parameter browser: asked for what no one else does, as when its window is not in front.
    static func all(for browser: BrowserWindowController? = nil) -> [Command] {
        guard let main = NSApp.mainMenu else { return [] }
        return main.items.flatMap { top in top.submenu.map { collect($0, menu: top.title, prefix: "", browser) } ?? [] }
    }

    private static func collect(_ menu: NSMenu, menu top: String, prefix: String, _ browser: BrowserWindowController?) -> [Command] {
        menu.items.flatMap { item -> [Command] in
            if let submenu = item.submenu { return collect(submenu, menu: top, prefix: item.title + ": ", browser) }
            guard let action = item.action, !item.isSeparatorItem, !item.isHidden,
                  isOurs(item) else { return [] }
            let obstacle = obstacle(to: item, action, browser)
            return [Command(item: item, title: prefix + item.title, menu: top, keys: keys(of: item), obstacle: obstacle)]
        }
    }

    /// Not window titles, nor what else AppKit adds to menus by itself.
    private static func isOurs(_ item: NSMenuItem) -> Bool { item.identifier == MainMenu.ours }

    private static func obstacle(to item: NSMenuItem, _ action: Selector, _ browser: BrowserWindowController?) -> String? {
        let fallback = browser?.responds(to: action) == true ? browser : nil
        guard let target = NSApp.target(forAction: action, to: item.target, from: item) ?? fallback else { return "Not available now" }
        if let browser = target as? BrowserWindowController {
            _ = browser.validateMenuItem(item) // Brings the title up to date: “Undo Move of 3 items”.
            return browser.obstacle(to: action)
        }
        if let app = target as? AppDelegate, let reason = app.obstacle(to: action) { return reason }
        let isValid = (target as? NSMenuItemValidation)?.validateMenuItem(item)
            ?? (target as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? true
        return isValid ? nil : "Not available now"
    }

    /// `⇧⌘C`, in the order macOS writes them.
    static func keys(of item: NSMenuItem) -> String {
        guard let key = item.keyEquivalent.first else { return "" }
        let modifiers = item.keyEquivalentModifierMask
        var text = ""
        // The globe key, which macOS itself gives to Full Screen. Function keys carry the flag without needing it.
        if modifiers.contains(.function), key.isLetter { text += "fn " }
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) || (key.isUppercase && key.isLetter) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        let scalar = Int(key.unicodeScalars.first!.value)
        let name = switch scalar {
        case NSUpArrowFunctionKey: "↑"
        case NSDownArrowFunctionKey: "↓"
        case NSF1FunctionKey...NSF12FunctionKey: "F\(scalar - NSF1FunctionKey + 1)"
        case 8: "⌫"
        case 9: "⇥"
        case 13: "↩"
        case 27: "esc"
        default: key.uppercased()
        }
        return text + name
    }
}
