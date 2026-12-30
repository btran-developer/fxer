import Foundation

/// Whether a folder that FXer keeps something about is still there. In doubt it is unknown, and then nothing about it goes.
enum FolderPresence {
    case here, gone, unknown

    /// How long FXer keeps what belongs to a folder that is gone. Somebody may bring it back from the Trash or a backup.
    static let patience: TimeInterval = 30 * 24 * 3_600

    /// Gone is only what its own disk says is not there.
    /// - Parameter disk: the one that the folder was on, by `disk(of:)`.
    static func of(_ root: String, disk: String?) -> FolderPresence {
        var info = stat()
        if lstat(root, &info) == 0 { return .here }
        guard errno == ENOENT || errno == ENOTDIR else { return .unknown }
        var folder = root
        while let above = PathTools.parent(of: folder) {
            folder = above
            if lstat(folder, &info) == 0 { break }
            if errno != ENOENT, errno != ENOTDIR { return .unknown }
        }
        // Without its disk, what is left of the path is on another one.
        guard let disk else { return root.hasPrefix("/Volumes/") ? .unknown : .gone }
        return self.disk(of: folder) == disk ? .gone : .unknown
    }

    static func disk(of path: String) -> String? { (try? URL(filePath: path).resourceValues(forKeys: [.volumeUUIDStringKey]))?.volumeUUIDString }
}
