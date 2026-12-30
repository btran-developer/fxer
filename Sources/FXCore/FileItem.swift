import Foundation

extension Sequence<FileItem> {
    /// Each file once. Among what isn't committed, one that is staged and changed again since has two rows.
    public var eachOnce: [FileItem] {
        var seen: Set<String> = []
        return filter { seen.insert($0.path).inserted }
    }
}

/// One row in a folder. A plain value, so it can cross threads freely.
public struct FileItem: Sendable, Hashable, Identifiable {
    public enum Link: Sendable, Hashable {
        case none
        case valid(target: String)
        case broken(target: String)
    }

    public let path: String
    public let name: String
    /// True for folders the user can step into: real folders and links to them, not packages.
    public let isFolder: Bool
    public let isPackage: Bool
    public let isHidden: Bool
    public let isExecutable: Bool
    public let link: Link
    /// Nil for folders and packages, whose size is not known without walking them.
    public let size: Int64?
    public let modified: Date
    public let kind: String
    /// Set for search results from subfolders: the folder it is in, relative to the one searched.
    public var location: String?

    /// Set among what isn't committed, where one file can be listed twice: staged, and changed again since.
    public var change: ChangedFile?

    /// Listed, but no longer there.
    public var isDeleted: Bool { change?.kind == .deleted }
    /// Looks at the disk: a list can be from just before a file went away.
    public var isMissingNow: Bool {
        var info = stat()
        return lstat(path, &info) != 0 && errno == ENOENT
    }

    /// Only in a branch or an MR that isn't what the folder holds: at this path there is nothing, or another version.
    public var isAway: Bool { change?.branch?.isHere == false }

    /// Tells the rows of one list apart.
    public var key: String {
        let path = location.map { $0 + "/" + name } ?? name
        return change.map { "\($0.section.rawValue):" + path + ($0.answer.map { "#" + $0.comment.id.uuidString } ?? "") } ?? path
    }
    public var id: String { path }
    public var url: URL { URL(filePath: path, directoryHint: isFolder || isPackage ? .isDirectory : .notDirectory) }

    public var isBrokenLink: Bool {
        if case .broken = link { true } else { false }
    }

    public var linkTarget: String? {
        switch link {
        case .none: nil
        case .valid(let target), .broken(let target): target
        }
    }

    public init(
        path: String, name: String, isFolder: Bool = false, isPackage: Bool = false,
        isHidden: Bool = false, isExecutable: Bool = false, link: Link = .none,
        size: Int64? = nil, modified: Date = .distantPast, kind: String = "Document"
    ) {
        self.path = path
        self.name = name
        self.isFolder = isFolder
        self.isPackage = isPackage
        self.isHidden = isHidden
        self.isExecutable = isExecutable
        self.link = link
        self.size = size
        self.modified = modified
        self.kind = kind
    }
}
