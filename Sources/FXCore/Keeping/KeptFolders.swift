import Foundation

/// The folders whose files FXer keeps as they were last seen, because somebody asked for it. Blocking.
public struct KeptFolders: Sendable {
    public struct Entry: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public let root: String
        public let since: Date
        /// Since when FXer knows that the folder is gone, and the disk it was on.
        var missing: Date?
        var disk: String?
        /// When its copies go, for a folder that is gone.
        public var goes: Date? { missing?.addingTimeInterval(FolderPresence.patience) }
    }

    /// Only what is in a folder of this name can be deleted with `Disk.removeKept`.
    static let name = "Kept"
    private let folder: String
    private var file: String { folder + "/folders.json" }

    /// - Parameter support: FXer's own folder in Application Support.
    public init(in support: String) { folder = Disk.join(support, Self.name) }

    /// Reading, changing and writing the list is one step.
    private static let lock = NSLock()

    public func all() -> [Entry] { read() ?? [] }

    /// Nil when there is a list that can't be read. Only one that isn't there is empty.
    private func read() -> [Entry]? {
        if let data = FileManager.default.contents(atPath: file) { return try? JSONDecoder().decode([Entry].self, from: data) }
        var info = stat()
        return lstat(file, &info) != 0 && errno == ENOENT ? [] : nil
    }

    private func change(_ work: ([Entry]) -> [Entry]) throws {
        try Self.lock.withLock {
            guard let entries = read() else { throw KeptCopies.Problem.listUnreadable }
            guard let data = try? JSONEncoder().encode(work(entries)), Disk.writeOwn(data, to: file) else { throw KeptCopies.Problem.diskFull }
        }
    }

    /// Once at the start, before anything is added: deletes copies that no list knows, left by an FXer that ended while it was copying.
    public func tidy() {
        Self.lock.withLock {
            guard let entries = read() else { return }
            let known = Set(entries.map(\.id))
            for name in (try? Disk.children(of: folder)) ?? [] where UUID(uuidString: name) != nil && !known.contains(name) { Disk.removeKept(Disk.join(folder, name)) }
        }
    }

    /// Notes which folders are gone, and since when. Nothing is deleted here.
    /// - Returns: all of them, and those that have been gone for too long.
    public func look(now: Date = .now) -> (all: [Entry], overdue: [Entry]) { look(now: now) { FolderPresence.of($0.root, disk: $0.disk) } }

    func look(now: Date, presence: (Entry) -> FolderPresence) -> (all: [Entry], overdue: [Entry]) {
        Self.lock.withLock {
            // Without a list that can be read there is nothing to go by.
            guard let old = read() else { return ([], []) }
            var known: Set<String> = []
            let new = old.map { entry in
                var entry = entry
                let presence = presence(entry)
                switch presence {
                case .here: (entry.missing, entry.disk) = (nil, FolderPresence.disk(of: entry.root) ?? entry.disk)
                case .gone: entry.missing = entry.missing ?? now
                case .unknown: break
                }
                if presence == .gone { known.insert(entry.id) }
                return entry
            }
            if new != old, let data = try? JSONEncoder().encode(new) { Disk.writeOwn(data, to: file) }
            return (new, new.filter { entry in known.contains(entry.id) && entry.missing.map { now.timeIntervalSince($0) >= FolderPresence.patience } == true })
        }
    }

    public func copies(of entry: Entry) -> KeptCopies { KeptCopies(of: entry.root, in: Disk.join(folder, entry.id)) }

    /// Returns only when everything is copied. If that fails, nothing is left behind.
    public func add(_ root: String, home: String = NSHomeDirectory(), isCancelled: () -> Bool = { false }, progress: (Int, Int) -> Void = { _, _ in }) throws -> Entry {
        let entry = Entry(id: UUID().uuidString, root: root, since: .now, disk: FolderPresence.disk(of: root))
        guard read() != nil else { throw KeptCopies.Problem.listUnreadable }
        do {
            try copies(of: entry).begin(home: home, isCancelled: isCancelled, progress: progress)
            // They share their space with files that are in the backup already, which a backup can't know.
            var url = URL(filePath: folder), values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? url.setResourceValues(values)
            try change { $0.filter { $0.root != root } + [entry] }
        } catch {
            Disk.removeKept(Disk.join(folder, entry.id))
            throw error
        }
        return entry
    }

    /// Deletes the copies. The folder itself is not touched.
    public func remove(_ entry: Entry) -> Bool {
        guard (try? change { $0.filter { $0.id != entry.id } }) != nil else { return false }
        Disk.removeKept(Disk.join(folder, entry.id))
        return true
    }

    /// The closest one that `path` is, or is in.
    public static func around(_ path: String, in entries: [Entry]) -> Entry? {
        entries.filter { path == $0.root || path.hasPrefix($0.root + "/") }.max { $0.root.utf8.count < $1.root.utf8.count }
    }
}

/// One file to put back as it was last seen.
public struct KeptItem: Sendable, Equatable {
    let root: String
    let path: String
    /// Nil when it was not there, so that it goes to the Trash.
    let copy: String?
    var full: String { Disk.join(root, path) }

    /// Nil when there is no copy of what was there.
    public init?(_ change: ChangedFile, in root: String) {
        guard let kept = change.kept, change.kind == .added || kept.copy != nil else { return nil }
        self.root = root
        path = change.path
        copy = change.kind == .added ? nil : kept.copy
    }
}
