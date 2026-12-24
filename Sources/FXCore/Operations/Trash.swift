import Foundation

/// Where removed things go. The app uses the real Trash; tests bring their own.
public protocol Trash: Sendable {
    /// Moves the item and returns its new path.
    func trash(_ path: String) throws -> String
}

public struct SystemTrash: Trash {
    public init() {}

    public func trash(_ path: String) throws -> String {
        var result: NSURL?
        do {
            try FileManager.default.trashItem(at: URL(filePath: path), resultingItemURL: &result)
        } catch let error as CocoaError where error.code == .featureUnsupported {
            throw OperationError.noTrash(PathTools.name(of: path))
        } catch {
            let code = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)
                .flatMap { $0.domain == NSPOSIXErrorDomain ? Int32($0.code) : nil }
            throw OperationError(errno: code ?? (Disk.exists(path) ? EPERM : ENOENT), path: path)
        }
        guard let moved = result?.path else { throw OperationError.noTrash(PathTools.name(of: path)) }
        return moved
    }
}

/// An ordinary folder playing the Trash, for tests.
public struct FolderTrash: Trash {
    private let folder: @Sendable (String) -> String

    /// `folder` picks the Trash for a path; it must be on the same disk.
    public init(_ folder: @escaping @Sendable (String) -> String) { self.folder = folder }

    public func trash(_ path: String) throws -> String {
        let name = PathTools.name(of: path)
        var target = Disk.join(folder(path), name)
        var number = 2
        while true {
            do {
                try Disk.rename(path, to: target)
                return target
            } catch OperationError.exists {
                target = Disk.join(folder(path), "\(name) \(number)")
                number += 1
            }
        }
    }
}
