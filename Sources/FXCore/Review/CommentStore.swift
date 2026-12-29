import CryptoKit
import Foundation

/// The comments and what was said about them, in one file for each folder. Blocking, and for one queue: whoever writes later must come later.
///
/// Only their owner can read them. A file that can't be understood stays as it is, and what is new goes beside it.
public struct CommentStore: Sendable {
    /// What is in a file.
    struct Note: Codable, Equatable {
        var version = 1
        let root: String
        var comments: ReviewComments
        /// Since when FXer knows that the folder is gone.
        var missing: Date?
        /// The disk that the folder is on. While that one isn't here, nobody can tell whether the folder is.
        var disk: String?
    }

    /// How long the comments on a folder that is gone are kept. Somebody may bring it back from the Trash or a backup.
    public static let patience: TimeInterval = 30 * 24 * 3_600
    static let name = "Comments"
    private let folder: String

    /// - Parameter support: FXer's own folder in Application Support.
    public init(in support: String) { folder = Disk.join(support, Self.name) }

    /// From the folder's path, so that a file that can't be read is known all the same.
    private func places(_ root: String) -> (usual: String, beside: String) {
        let name = SHA256.hash(data: Data(root.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return (Disk.join(folder, name + ".json"), Disk.join(folder, name + "-2.json"))
    }

    private enum Found { case nothing, unreadable, note(Note) }

    private func read(_ path: String) -> Found {
        var info = stat()
        if lstat(path, &info) != 0 { return errno == ENOENT ? .nothing : .unreadable }
        guard let data = FileManager.default.contents(atPath: path), let note = try? JSONDecoder().decode(Note.self, from: data) else { return .unreadable }
        return .note(note)
    }

    /// Where a folder's comments go: beside a file that can't be read, never over it.
    private func place(_ root: String) -> (path: String, note: Note?) {
        let places = places(root)
        switch read(places.usual) {
        case .note(let note): return (places.usual, note)
        case .nothing: return (places.usual, nil)
        case .unreadable: if case .note(let note) = read(places.beside) { return (places.beside, note) } else { return (places.beside, nil) }
        }
    }

    private func notes() -> [(path: String, note: Note)] {
        ((try? Disk.children(of: folder)) ?? []).sorted().filter { $0.hasSuffix(".json") }.compactMap { name in
            let path = Disk.join(folder, name)
            guard case .note(let note) = read(path), [places(note.root).usual, places(note.root).beside].contains(path) else { return nil }
            return (path, note)
        }
    }

    public func all() -> [String: ReviewComments] {
        notes().reduce(into: [:]) { all, found in all[found.note.root, default: ReviewComments()].take(in: found.note.comments) }
    }

    /// Without comments, the file goes. False when nothing could be written, and then what was there before still is.
    @discardableResult
    public func save(_ comments: ReviewComments, on root: String) -> Bool {
        let (path, old) = place(root), beside = places(root).beside
        if comments.isEmpty {
            if old != nil { unlink(path) }
            // From a time when the usual one could not be read.
            if path != beside, case .note = read(beside) { unlink(beside) }
            return true
        }
        guard let data = try? JSONEncoder().encode(Note(root: root, comments: comments, missing: old?.missing, disk: Self.disk(of: root) ?? old?.disk)), Disk.writeOwn(data, to: path) else { return false }
        if path != beside, case .note = read(beside) { unlink(beside) }
        return true
    }

    // MARK: From the preferences, where 0.13.0 had them

    /// Moves them one folder at a time, and tells after each what is left there. So nothing is lost when FXer ends halfway, and nothing that was settled since comes back:
    /// where there is a file already, that one is newer.
    /// - Returns: those for which there was no room on the disk.
    public func takeOver(_ data: Data, now: Date = .now, left: (Data?) -> Void) -> [String: ReviewComments] {
        // What can't be understood stays where it is.
        guard var old = try? JSONDecoder().decode([String: ReviewComments].self, from: data) else { return [:] }
        if old.isEmpty { left(nil) }
        for (root, comments) in old.sorted(by: { $0.key < $1.key }) {
            var comments = comments
            comments.beginTime(at: now)
            if place(root).note == nil, !comments.isEmpty {
                guard save(comments, on: root), place(root).note?.comments == comments else { continue }
            }
            old[root] = nil
            guard let rest = old.isEmpty ? .some(nil) : (try? JSONEncoder().encode(old)).map(Optional.some) else { break }
            left(rest)
        }
        return old
    }

    // MARK: Folders that are gone

    enum Presence { case here, gone, unknown }

    /// Notes which folders are gone, and since when.
    /// - Returns: those that have been for too long. Their comments are still there.
    public func overdue(now: Date = .now) -> [String] { overdue(now: now, presence: Self.presence) }

    func overdue(now: Date, presence: (Note) -> Presence) -> [String] {
        var overdue: Set<String> = []
        for (path, old) in notes() {
            var note = old
            switch presence(old) {
            case .here: (note.missing, note.disk) = (nil, Self.disk(of: old.root) ?? old.disk)
            case .gone: note.missing = old.missing ?? now
            case .unknown: continue
            }
            if note != old, let data = try? JSONEncoder().encode(note) { Disk.writeOwn(data, to: path) }
            if let missing = note.missing, now.timeIntervalSince(missing) >= Self.patience { overdue.insert(note.root) }
        }
        return overdue.sorted()
    }

    /// Gone is only what the disk itself says is not there.
    static func presence(_ note: Note) -> Presence {
        var info = stat()
        if lstat(note.root, &info) == 0 { return .here }
        guard errno == ENOENT || errno == ENOTDIR else { return .unknown }
        var folder = note.root
        while let above = PathTools.parent(of: folder) {
            folder = above
            if lstat(folder, &info) == 0 { break }
            if errno != ENOENT, errno != ENOTDIR { return .unknown }
        }
        // Without its disk, what is left of the path is on another one.
        guard let disk = note.disk else { return note.root.hasPrefix("/Volumes/") ? .unknown : .gone }
        return Self.disk(of: folder) == disk ? .gone : .unknown
    }

    private static func disk(of path: String) -> String? { (try? URL(filePath: path).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString }
}
