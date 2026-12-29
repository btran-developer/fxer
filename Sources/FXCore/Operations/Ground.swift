#if DEBUG || FXER_TOOLS
import Foundation

/// The folder that the app's own checks may change, and nothing beyond it. Not in a release.
/// Every change of files is a request or a record, whether a key, a click or a call asked for it, so this looks at those.
public struct Ground: Sendable {
    public let path: String

    public init(_ path: String) { self.path = PathTools.realPath(path) ?? PathTools.normalize(path) }

    /// What a request would change somewhere else. Reading there, as Copy does, is no change.
    public func outside(_ request: Request) -> [String] {
        switch request {
        case .copy(_, let folder): outside([], into: [folder])
        case .move(let items, let folder): outside(items, into: [folder])
        case .duplicate(let items), .trash(let items), .compress(let items), .setLocked(let items, _), .setPermissions(let items, _): outside(items)
        case .rename(let item, let name): outside([item, Disk.join(PathTools.parent(of: item) ?? "/", name)])
        case .newFolder(let folder): outside([], into: [folder])
        case .create(let typed, let folder): outside([typed.hasPrefix("/") ? typed : Disk.join(folder, typed)], into: [folder])
        case .extract(let archives, let folder): folder.map { outside([], into: [$0]) } ?? outside(archives)
        case .setOpener(let item, _): outside([item])
        case .putBack(let items): outside(items.map(\.full))
        case .discardLines(let lines): outside([lines.path])
        }
    }

    /// What taking a record back would change somewhere else, the Trash of the checks included.
    public func outside(_ record: OperationRecord) -> [String] {
        outside(record.steps.flatMap { step in
            switch step {
            case .appeared(let path, _), .adjusted(let path, _, _, _), .opener(let path, _, _, _): [path]
            case .trashed(let path, let inTrash, _): [path, inTrash]
            case .moved(let from, let to, _): [from, to]
            }
        })
    }

    public func holds(_ folder: String) -> Bool { isBelow(Self.resolved(folder)) }

    /// An item is changed where it is, also when it is a link. A folder that something goes into is wherever a link leads.
    private func outside(_ items: [String], into folders: [String] = []) -> [String] {
        items.filter { item in
            let item = PathTools.normalize(item)
            return !isBelow(Self.resolved(PathTools.parent(of: item) ?? "/")) || Self.resolved(item) == path
        } + folders.filter { !holds($0) }
    }

    private func isBelow(_ folder: String) -> Bool { folder == path || folder.hasPrefix(path + "/") }

    /// With what is no longer there, or not yet, below the last folder that is.
    private static func resolved(_ path: String) -> String {
        var there = PathTools.normalize(path), rest: [String] = []
        while true {
            if let real = PathTools.realPath(there) { return PathTools.normalize(([real] + rest).joined(separator: "/")) }
            guard let parent = PathTools.parent(of: there) else { return PathTools.normalize(path) }
            rest.insert(PathTools.name(of: there), at: 0)
            there = parent
        }
    }
}
#endif
