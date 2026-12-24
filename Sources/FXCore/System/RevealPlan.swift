/// What to show when another app asks for some files and folders.
public struct RevealPlan: Equatable, Sendable {
    public let folder: String
    /// Selected in it. None when the folder itself was asked for.
    public let names: Set<String>

    /// Blocking. Folders open. Files, and folders that act as one file, are selected where they are, those of one folder together.
    public static func make(for paths: [String]) -> [RevealPlan] {
        var order: [String] = [], names: [String: Set<String>] = [:]
        for path in paths {
            guard let item = path == "/" ? FileItem(path: "/", name: "/", isFolder: true) : FolderReader.item(at: path) else { continue }
            let folder = item.isFolder ? path : PathTools.parent(of: path) ?? "/"
            if names[folder] == nil { order.append(folder); names[folder] = [] }
            if !item.isFolder { names[folder]!.insert(item.name) }
        }
        return order.map { RevealPlan(folder: $0, names: names[$0]!) }
    }
}
