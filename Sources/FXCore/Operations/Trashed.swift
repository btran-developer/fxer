import Foundation

/// Something that FXer moved to the Trash, and what somebody did with it there since, in Finder.
public struct Trashed: Sendable, Equatable, Hashable {
    public let path: String
    public let inTrash: String
    let stamp: Stamp
    /// The same file can go there twice, and gets the same place in the Trash.
    let date: Date

    public enum Whereabouts: Sendable {
        case inTrash
        /// Put back where it was.
        case returned
        /// Deleted for good, or somewhere else by now.
        case gone
        /// macOS doesn't say.
        case unknown
    }

    /// Blocking. By what it is and not by its name, because something else can have that by now.
    public func whereabouts() -> Whereabouts {
        if stamp.isSameItem(as: Stamp(inTrash)) { return .inTrash }
        if stamp.isSameItem(as: Stamp(path)) { return .returned }
        var info = stat()
        return lstat(inTrash, &info) == 0 || errno == ENOENT ? .gone : .unknown
    }
}
