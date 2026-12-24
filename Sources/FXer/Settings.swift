import Foundation
import FXCore

/// The few choices FXer remembers between launches.
enum Settings {
    /// Set by the developer tools so that a test run never changes the user's choices.
    static var isEphemeral = false

    static var showsHidden: Bool = UserDefaults.standard.bool(forKey: "showsHidden") {
        didSet { if !isEphemeral { UserDefaults.standard.set(showsHidden, forKey: "showsHidden") } }
    }

    /// Finder's habit. FXer's own is that Return opens.
    static var returnRenames: Bool = UserDefaults.standard.bool(forKey: "returnRenames") {
        didSet { if !isEphemeral { UserDefaults.standard.set(returnRenames, forKey: "returnRenames") } }
    }

    static var lastFolder: String? {
        get { isEphemeral ? nil : UserDefaults.standard.string(forKey: "lastFolder") }
        set { if !isEphemeral { UserDefaults.standard.set(newValue, forKey: "lastFolder") } }
    }

    static var windowFrame: NSRect? {
        get { isEphemeral ? nil : UserDefaults.standard.string(forKey: "windowFrame").map(NSRectFromString) }
        set { if !isEphemeral { UserDefaults.standard.set(newValue.map(NSStringFromRect), forKey: "windowFrame") } }
    }

    static var order: ItemOrder = {
        let column = UserDefaults.standard.string(forKey: "sortColumn").flatMap(ItemOrder.Column.init) ?? .name
        return ItemOrder(column, ascending: !UserDefaults.standard.bool(forKey: "sortDescending"))
    }() {
        didSet {
            guard !isEphemeral else { return }
            UserDefaults.standard.set(order.column.rawValue, forKey: "sortColumn")
            UserDefaults.standard.set(!order.ascending, forKey: "sortDescending")
        }
    }
}
