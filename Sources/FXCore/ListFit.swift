import Foundation

/// Which columns of the list there is room for.
public enum ListFit {
    /// What a name keeps before a column beside it has to go.
    public static let name: CGFloat = 170
    /// The most useful first.
    public static let order: [ItemOrder.Column] = [.modified, .size, .kind]

    public static func shown(_ columns: [(id: ItemOrder.Column, width: CGFloat)], in total: CGFloat) -> Set<ItemOrder.Column> {
        var left = total - name, shown: Set<ItemOrder.Column> = []
        for column in columns {
            left -= column.width
            // A narrower one further on doesn't take its place, or columns would come and go in turns.
            if left < 0 { break }
            shown.insert(column.id)
        }
        return shown
    }
}
