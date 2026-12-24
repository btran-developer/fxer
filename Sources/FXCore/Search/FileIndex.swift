import Foundation
import Synchronization

/// The names of everything below a folder, ready to be searched on every keystroke.
public struct FileIndex: Sendable {
    public struct Entry: Sendable, Equatable {
        public let path: String
        /// `src/utils/date.ts`
        public let relative: String
        public let isFolder: Bool
    }

    /// More than this is not a project but a disk.
    public static let limit = 200_000

    public let root: String
    public let count: Int
    /// False while still reading, or when there was too much to read.
    public let isComplete: Bool
    private let names: FuzzyIndex
    private let folders: [Bool]

    public init(root: String, found: [TreeWalker.Found], isComplete: Bool = true) {
        self.root = root
        self.isComplete = isComplete
        count = found.count
        names = FuzzyIndex(found.map(\.path))
        folders = found.map(\.isFolder)
    }

    /// Blocking. Hands out what it has now and then, so that searching can begin before it is done.
    public static func build(
        root: String, includesHidden: Bool, isCancelled: () -> Bool, progress: (FileIndex) -> Void
    ) {
        var found: [TreeWalker.Found] = []
        let begin = ContinuousClock.now
        var next = Duration.milliseconds(120)
        // Nobody asked for a search here, so it must not make macOS ask about private folders.
        let summary = TreeWalker(root: root, includesHidden: includesHidden, skipsPersonal: true).walk(isCancelled: isCancelled) { batch in
            found += batch
            if ContinuousClock.now - begin > next {
                next = (ContinuousClock.now - begin) * 3
                progress(FileIndex(root: root, found: found, isComplete: false))
            }
            return found.count < limit
        }
        if !isCancelled() { progress(FileIndex(root: root, found: found, isComplete: summary.isComplete)) }
    }

    public func search(_ query: String, limit: Int, isCancelled: @Sendable () -> Bool = { false }) -> [Entry] {
        names.search(query, limit: limit, isCancelled: isCancelled).map { match in
            let relative = names.names[match.index]
            return Entry(path: Disk.join(root, relative), relative: relative, isFolder: folders[match.index])
        }
    }
}

/// Filters everything below a folder by name. Reads the disk once; further letters use what was read.
public final class SubfolderSearch: Sendable {
    public struct Update: Sendable {
        public let items: [FileItem]
        /// Folders not looked into: `.git`, `node_modules`.
        public let skipped: [String]
        public let isFinished: Bool
        /// There were more matches than are shown.
        public let isTruncated: Bool
    }

    public static let limit = 5_000

    private let root: String
    private let includesHidden: Bool
    private let listing = Mutex<(found: [TreeWalker.Found], skipped: [String])?>(nil)

    public init(root: String, includesHidden: Bool) {
        self.root = root
        self.includesHidden = includesHidden
    }

    /// Blocking. Reports matches as they turn up, near ones first, and always once at the end unless cancelled.
    public func run(_ filter: NameFilter, order: ItemOrder, isCancelled: () -> Bool, update: (Update) -> Void) {
        var items: [FileItem] = [], reported = 0, last = ContinuousClock.now

        func add(_ batch: [TreeWalker.Found]) -> Bool {
            for found in batch where filter.matches(PathTools.name(of: found.path)) {
                guard items.count < Self.limit else { return false }
                guard var item = FolderReader.item(at: Disk.join(root, found.path)) else { continue }
                item.location = PathTools.parent(of: found.path).flatMap { $0 == "/" ? nil : String($0.dropFirst()) }
                items.append(item)
            }
            if items.count > reported, ContinuousClock.now - last > .milliseconds(150) {
                reported = items.count
                last = .now
                update(Update(items: order.sorted(items), skipped: [], isFinished: false, isTruncated: false))
            }
            return true
        }

        if let known = listing.withLock({ $0 }) {
            var isWhole = true, start = 0
            while start < known.found.count, isWhole, !isCancelled() {
                isWhole = add(Array(known.found[start..<min(start + 1000, known.found.count)]))
                start += 1000
            }
            if !isCancelled() { update(Update(items: order.sorted(items), skipped: known.skipped, isFinished: true, isTruncated: !isWhole)) }
            return
        }

        var all: [TreeWalker.Found] = [], isWhole = true
        let summary = TreeWalker(root: root, includesHidden: includesHidden, skipsPersonal: false).walk(isCancelled: isCancelled) { batch in
            all += batch
            if isWhole { isWhole = add(batch) }
            return isWhole
        }
        guard !isCancelled() else { return }
        let skipped = summary.skipped.sorted()
        if summary.isComplete { listing.withLock { $0 = (all, skipped) } }
        update(Update(items: order.sorted(items), skipped: skipped, isFinished: true, isTruncated: !isWhole))
    }
}
