import Foundation

/// What was modified lately, for projects without git.
public enum RecentFiles {
    /// Blocking. Newest first.
    public static func find(in root: String, since date: Date, limit: Int = 2_000, isCancelled: () -> Bool = { false }) -> [ChangedFile] {
        var found: [(path: String, time: timespec)] = []
        _ = TreeWalker(root: root, includesHidden: true, skipsPersonal: true).walk(isCancelled: isCancelled) { batch in
            for file in batch where !file.isFolder {
                var info = stat()
                if lstat(Disk.join(root, file.path), &info) == 0, Double(info.st_mtimespec.tv_sec) >= date.timeIntervalSince1970 { found.append((file.path, info.st_mtimespec)) }
            }
            return true
        }
        return found.sorted { ($0.time.tv_sec, $0.time.tv_nsec, $1.path) > ($1.time.tv_sec, $1.time.tv_nsec, $0.path) }.prefix(limit)
            .map { ChangedFile(path: $0.path, original: nil, kind: .modified, section: .recent) }
    }
}

extension ChangedFile {
    /// Blocking. A row for it, also when the file is gone.
    public func item(in root: String) -> FileItem {
        let full = Disk.join(root, path)
        // Whatever has this name in the folder belongs to another branch.
        let isAway = branch?.isHere == false && kind != .deleted
        var item = isAway ? FileItem(path: full, name: PathTools.name(of: full)) : (kind == .deleted && branch != nil ? nil : FolderReader.item(at: full)) ?? FileItem(path: full, name: PathTools.name(of: full), kind: "Deleted")
        item.location = PathTools.parent(of: path).flatMap { $0 == "/" ? nil : String($0.dropFirst()) }
        item.change = self
        return item
    }
}
