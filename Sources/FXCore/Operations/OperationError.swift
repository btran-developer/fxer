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
    case notAnArchive(String)
    case emptyArchive(String)
    case damagedArchive(String)
    case needsPassword(String)
    /// It tries to reach files that are not its own.
    case unsafeArchive(String)
    /// The archive, and one of two names that are the same on this disk.
    case sameNames(String, String)
    case tooLarge(String)
    case notCompressed(String)
    case unreadable(String)
    /// Only the owner may change its permissions and lock.
    case notOwner(String)
    /// The disk has no such thing.
    case notKept(String)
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
        case .notAnArchive(let name): "“\(name)” is not an archive that FXer can open. It knows zip, tar, gz, bz2 and xz."
        case .emptyArchive(let name): "There is nothing in “\(name)”."
        case .damagedArchive(let name): "“\(name)” is damaged or incomplete. Nothing was extracted. Downloading it again may help."
        case .needsPassword(let name): "“\(name)” is protected with a password, which FXer can’t open yet. Nothing was extracted."
        case .unsafeArchive(let name): "“\(name)” tries to reach files outside its own folder, so FXer did not extract it."
        case .sameNames(let name, let one): "“\(name)” holds two items called “\(one)”, apart from capitals or accents. This disk can keep only one, so nothing was extracted."
        case .tooLarge(let name): "What is in “\(name)” does not fit on this disk. Nothing was extracted."
        case .notCompressed(let name): "“\(name)” could not be compressed. It may have changed meanwhile. Nothing incomplete was left behind."
        case .unreadable(let name): "You don’t have permission to read “\(name)”."
        case .notOwner(let name): "“\(name)” belongs to somebody else, and only its owner can change this."
        case .notKept(let name): "The disk with “\(name)” does not keep this setting."
        case .system(let name, let code): "“\(name)”: \(String(cString: strerror(code)))."
        }
    }
}
