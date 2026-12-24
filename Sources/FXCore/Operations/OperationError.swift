import Foundation

/// Why something could not be done, in words for the person who asked for it.
public enum OperationError: Error, Equatable, Sendable {
    case cancelled
    case exists(String)
    case intoItself(String)
    case replacesOwnParent(String)
    case invalidName(String)
    case locked(String)
    case noPermission(String)
    case readOnlyDisk
    case diskFull
    case vanished(String)
    case unsupported(String)
    case isDisk(String)
    case notVerified(String)
    case changed(String)
    case noTrash(String)
    /// A move across disks whose copy is complete, but whose original could not be fully removed.
    case originalKept(String)
    case system(name: String, code: Int32)

    init(errno code: Int32, path: String) {
        let name = PathTools.name(of: path)
        switch code {
        case ENOENT: self = .vanished(name)
        case EEXIST, ENOTEMPTY: self = .exists(name)
        case EROFS: self = .readOnlyDisk
        case ENOSPC, EDQUOT: self = .diskFull
        case ENAMETOOLONG: self = .invalidName("That name is too long.")
        case ECANCELED: self = .cancelled
        case EPERM, EACCES:
            let isLocked = Stamp(path)?.isLocked == true || PathTools.parent(of: path).flatMap { Stamp($0) }?.isLocked == true
            self = isLocked ? .locked(name) : .noPermission(name)
        default: self = .system(name: name, code: code)
        }
    }

    /// Trying the remaining items would only fail the same way.
    var stopsEverything: Bool { self == .diskFull || self == .readOnlyDisk }

    public var message: String {
        switch self {
        case .cancelled: "Cancelled."
        case .exists(let name): "“\(name)” already exists here."
        case .intoItself(let name): "“\(name)” can’t be put inside itself."
        case .replacesOwnParent(let name): "“\(name)” can’t replace the folder it is in."
        case .invalidName(let why): why
        case .locked(let name): "“\(name)” is locked. Unlock it in Finder’s Get Info first."
        case .noPermission(let name): "You don’t have permission to change “\(name)” or its folder."
        case .readOnlyDisk: "This disk is read-only."
        case .diskFull: "There is not enough space on the disk. Nothing incomplete was left behind."
        case .vanished(let name): "“\(name)” is no longer there."
        case .unsupported(let name): "“\(name)” is a special system file that can’t be copied."
        case .isDisk(let name): "“\(name)” is a disk or system folder, so it can’t be moved or put in the Trash."
        case .notVerified(let name): "The copy of “\(name)” did not match, so the original was kept."
        case .changed(let name): "“\(name)” has changed since, so FXer left everything as it is."
        case .noTrash(let name): "“\(name)” can’t be moved to the Trash on this disk."
        case .originalKept(let name): "“\(name)” was copied completely, but some originals could not be removed. Both are still there."
        case .system(let name, let code): "“\(name)”: \(String(cString: strerror(code)))."
        }
    }
}
