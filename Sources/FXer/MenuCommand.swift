import AppKit

/// One line of the menu bar, as ⌘K and the shortcuts window show it.
struct MenuCommand {
    let item: NSMenuItem
    /// `Copy As: Full Path`
    let title: String
    let menu: String
    let keys: String
    /// Why it can't run now, or nil when it can.
    let obstacle: String?
    /// What ⌘K finds it by besides its title.
    var otherWords = ""

    var searched: String { otherWords.isEmpty ? title : title + " " + otherWords }
}
