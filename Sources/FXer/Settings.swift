import Foundation
import FXCore

/// The few choices FXer remembers between launches.
enum Settings {
    /// Set by the developer tools so that a test run never changes the user's choices.
    static var isEphemeral = false

    static var showsHidden: Bool = UserDefaults.standard.bool(forKey: "showsHidden") {
        didSet { if !isEphemeral { UserDefaults.standard.set(showsHidden, forKey: "showsHidden") } }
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
