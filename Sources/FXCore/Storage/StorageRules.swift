import Foundation
import Synchronization

/// Which kind something is, decided on the way down from what is around it.
struct StorageRules: Sendable {
    /// What a folder's contents take from the folders around them.
    struct Setting: Sendable {
        /// Everything below is of this kind.
        var sealed: StorageKind?
        /// Everything directly in here is a thing of its own, of this kind.
        var each: StorageKind?
        /// Part of an app, unless it is a virtual machine.
        var isApp = false
        var isProject = false
        var repository: StorageRepository?
    }

    /// A folder whose names are known.
    struct Folder {
        var setting: Setting
        fileprivate(set) var made: Set<String> = []
        fileprivate(set) var hasGit = false
    }

    enum Entrance {
        case closed(StorageCount.NotOpened.Reason?)
        /// With a kind when a thing of that kind begins here.
        case open(Setting, begins: StorageKind?)
    }

    let places: StoragePlaces

    /// - Parameter folders: the names among them that are folders, and no links.
    func arrive(at path: String, _ setting: Setting, names: [String], folders: [String]) -> Folder {
        var here = Folder(setting: setting)
        // What came with a program is part of it, whatever its name: nobody makes the `bin` of a compiler or the `node_modules` of an extension again.
        if setting.sealed != nil || setting.each != nil || setting.isApp { return here }
        here.hasGit = names.contains(".git") && ProjectInfo.isRepository(path)
        if places.isHomeOrAbove(path) { return here }
        if here.hasGit { here.setting.repository = StorageRepository(root: path) }
        let stacks = places.isPersonal(path) && !here.hasGit ? [] : Stack.detect(in: names)
        if here.hasGit || !stacks.isEmpty { here.setting.isProject = true }

        let candidates = folders.filter(QuietFolders.isKnown)
        guard !candidates.isEmpty else { return here }
        if let repository = here.setting.repository {
            let prefix = path == repository.root ? "" : PathTools.relative(path, to: repository.root) + "/"
            // Files that git tracks could be in there. When git can't say, nobody is told that tools will make them again.
            guard let git = repository.status(ignoring: candidates.map { prefix + $0 }) else { return here }
            here.made = QuietFolders.find(in: candidates, stacks: stacks, prefix: prefix, git: git)
        } else {
            here.made = QuietFolders.find(in: candidates, stacks: stacks, prefix: "", git: nil)
        }
        return here
    }

    func enter(_ name: String, at path: String, from folder: Folder) -> Entrance {
        if name == ".Trashes" { return .closed(.guarded) }
        switch places.rules[path] {
        case .guarded: return .closed(.guarded)
        case .asks: return .closed(.asks)
        case .elsewhere: return .closed(nil)
        case .ordinary: return .open(Setting(), begins: nil)
        case .whole(let kind): return .open(Setting(sealed: kind), begins: kind)
        case .each(let kind): return .open(Setting(each: kind), begins: nil)
        case nil: break
        }
        if name == KeptFolders.name, places.isOwnCopies(path) { return .closed(.ownCopies) }

        var inside = folder.setting
        inside.each = nil
        if inside.sealed != nil { return .open(inside, begins: nil) }
        func begin(_ kind: StorageKind) -> Entrance { .open(Setting(sealed: kind), begins: kind) }
        if let each = folder.setting.each, each != .apps { return begin(each) }
        if folder.made.contains(name) { return begin(.madeByTools) }
        let ending = StorageEndings.kind(name.utf8)
        if ending == .virtualMachines { return begin(.virtualMachines) }
        if folder.setting.each == .apps {
            inside.isApp = true
            return .open(inside, begins: .apps)
        }
        if inside.isApp { return .open(inside, begins: nil) }
        if name == ".git", folder.hasGit { return begin(.code) }
        if places.isProgramsOwn(path, name) { return .open(Setting(isApp: true), begins: .apps) }
        if ending == .apps { return begin(.apps) }
        if !FileKind.fileExtension(of: name).isEmpty, Self.isPackage(path, name) { return begin(ending ?? (inside.isProject ? .code : .everythingElse)) }
        return .open(inside, begins: nil)
    }

    /// The kind of a file, and whether it is a thing of its own or part of the one around it.
    static func file(_ name: some BidirectionalCollection<UInt8>, in setting: Setting) -> (kind: StorageKind, isOwn: Bool) {
        if let sealed = setting.sealed { return (sealed, false) }
        let ending = StorageEndings.kind(name)
        if let each = setting.each { return (each == .apps && ending == .virtualMachines ? .virtualMachines : each, true) }
        if ending == .virtualMachines { return (.virtualMachines, true) }
        if setting.isApp { return (.apps, false) }
        return (ending ?? (setting.isProject ? .code : .everythingElse), true)
    }

    /// What the folder to count takes from those above it. Looks at the names in them, and at nothing else.
    func setting(for root: String) throws -> Setting {
        var setting = Setting(), above = "/", disk = PathTools.disk(of: "/")
        for part in root.split(separator: "/").map(String.init) {
            let path = Disk.join(above, part)
            var folder = Folder(setting: setting)
            if setting.sealed == nil, !places.isHomeOrAbove(above) {
                folder = arrive(at: above, setting, names: TreeWalker.entries(of: above).map(\.name), folders: [part])
            } else if part == ".git" {
                folder.hasGit = ProjectInfo.isRepository(above)
            }
            switch enter(part, at: path, from: folder) {
            // Whoever goes there themselves has decided.
            case .closed(.asks?): setting = Setting()
            case .closed(let reason?): throw StorageProblem.notOpened(path, reason)
            // Other disks are left out of this one, and can be counted themselves.
            case .closed(nil): setting = Setting()
            case .open(let inside, _): setting = inside
            }
            // Another disk has nothing to do with where it was put.
            let own = PathTools.disk(of: path)
            if own != disk { setting = Setting() }
            (above, disk) = (path, own)
        }
        // Inside of a thing: what is directly in here are then the things.
        if let kind = setting.sealed ?? (setting.isApp ? .apps : nil) { return Setting(each: kind, isProject: setting.isProject, repository: setting.repository) }
        return setting
    }

    private static let packages = Mutex<[String: Bool]>([:])

    /// Asked once for each ending, because the question is slow. macOS decides by the ending, too, but for a rare mark on a single folder.
    private static func isPackage(_ path: String, _ name: String) -> Bool {
        let ending = FileKind.fileExtension(of: name)
        if let known = packages.withLock({ $0[ending] }) { return known }
        let answer = FolderReader.isPackage(path)
        packages.withLock { $0[ending] = answer }
        return answer
    }
}

/// What git says about generated folders of one repository. The list of tracked files is read once, and only when there is such a folder.
final class StorageRepository: Sendable {
    let root: String
    private enum Listing { case unread, failed, read(GitStatus) }
    private let listing = Mutex(Listing.unread)

    init(root: String) { self.root = root }

    /// Blocking. Nil when git can't say.
    func status(ignoring folders: [String]) -> GitStatus? {
        let tracked: GitStatus? = listing.withLock { listing in
            if case .unread = listing { listing = GitStatus.trackedOnly(in: root).map(Listing.read) ?? .failed }
            if case .read(let status) = listing { return status }
            return nil
        }
        return tracked?.asking(whichAreIgnored: folders, in: root)
    }
}

public enum StorageProblem: Error, Equatable, Sendable {
    /// The folder itself, or one around it, is never opened.
    case notOpened(String, StorageCount.NotOpened.Reason)
}
