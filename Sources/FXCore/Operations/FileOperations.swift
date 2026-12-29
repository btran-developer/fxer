import Foundation

/// Two things that want the same name.
public struct Conflict: Sendable, Equatable {
    public struct Side: Sendable, Equatable {
        public let path: String
        public let isFolder: Bool
        public let size: Int64?
        public let itemCount: Int?
        public let modified: Date
    }

    enum Kind { case folders, files, mixed }

    public let incoming: Side
    public let existing: Side
    public let canMerge: Bool

    public var name: String { PathTools.name(of: existing.path) }
    var kind: Kind { canMerge ? .folders : !incoming.isFolder && !existing.isFolder ? .files : .mixed }
}

public enum Resolution: Sendable, Equatable { case merge, keepBoth, replace, skip, cancel }

public struct Decision: Sendable, Equatable {
    public let resolution: Resolution
    /// Applies to later conflicts of the same kind only: replacing all files never replaces a folder.
    public let appliesToAll: Bool

    public init(_ resolution: Resolution, appliesToAll: Bool = false) {
        self.resolution = resolution
        self.appliesToAll = appliesToAll
    }
}

public enum Request: Sendable, Equatable {
    case copy([String], to: String)
    case move([String], to: String)
    case duplicate([String])
    case trash([String])
    case rename(String, to: String)
    case newFolder(in: String)
    /// `src/utils/date.ts`, or `src/utils/` for folders only.
    case create(String, in: String)
    /// Into a zip file beside them.
    case compress([String])
    /// Each archive into the folder it is in, or into another.
    case extract([String], to: String? = nil)
    /// The items themselves, never what is in them.
    case setLocked([String], Bool)
    /// The nine ordinary bits, such as `0o644`.
    case setPermissions([String], UInt16)
    /// The app that opens this one file. Nil for the usual one of its kind.
    case setOpener(String, Opener?)
    /// As they were last seen. What is there now goes to the Trash.
    case putBack([KeptItem])
    /// Only some lines of a file. What it was as a whole goes to the Trash.
    case discardLines(LineDiscard)
}

/// An app that opens a file, noted on the file itself as Finder does it.
public struct Opener: Sendable, Equatable {
    static let note = "com.apple.LaunchServices.OpenWith"
    public let identifier: String
    public let path: String

    public init(identifier: String, path: String) {
        self.identifier = identifier
        self.path = path
    }

    /// Blocking. Nil when the file goes with the usual app.
    public static func isSet(on path: String) -> Bool { Disk.attribute(note, of: path) != nil }

    fileprivate var value: [UInt8]? {
        (try? PropertyListSerialization.data(fromPropertyList: ["version": 0, "path": path, "bundleidentifier": identifier] as [String: Any], format: .binary, options: 0)).map(Array.init)
    }
}

/// Everything FXer can do to files. Blocking: call it off the main thread.
///
/// The rules that keep files safe:
/// - Nothing is ever overwritten. Final names are taken with an exclusive rename.
/// - Nothing is deleted, except FXer's own temporary copies and, after a move
///   across disks, originals whose copy was compared byte for byte.
/// - What gets replaced goes to the Trash first, and comes back if the rest fails.
public struct FileOperations: Sendable {
    public typealias Resolver = @Sendable (Conflict) -> Decision

    public struct Failure: Sendable, Equatable {
        public let path: String
        public let error: OperationError
    }

    public struct Outcome: Sendable {
        public fileprivate(set) var record: OperationRecord
        public fileprivate(set) var failures: [Failure] = []
        public fileprivate(set) var wasCancelled = false
        /// Where the results ended up, to select them.
        public fileprivate(set) var results: [String] = []
        /// Parts of an archive that were left out on purpose, in words.
        public fileprivate(set) var leftOut: [String] = []
    }

    public struct RevertOutcome: Sendable {
        public let reverted: OperationRecord
        public let remaining: OperationRecord
        public let failure: OperationError?
    }

    private let trash: any Trash

    public init(trash: any Trash = SystemTrash()) { self.trash = trash }

    @discardableResult
    public func perform(
        _ request: Request, control: OperationControl = OperationControl(),
        resolve: @escaping Resolver = { _ in Decision(.keepBoth) }
    ) -> Outcome {
        let run = Run(name: Self.name(of: request), trash: trash, control: control, resolve: resolve)
        switch request {
        case .copy(let sources, let folder): run.transferAll(sources, into: folder, .copy)
        case .move(let sources, let folder): run.transferAll(sources, into: folder, .move)
        case .duplicate(let sources):
            run.measure(sources)
            run.each(sources) { try run.duplicate($0) }
        case .trash(let paths): run.each(paths) { try run.trash($0) }
        case .rename(let path, let name): run.each([path]) { try run.rename($0, to: name) }
        case .newFolder(let folder): run.each([folder]) { try run.newFolder(in: $0) }
        case .create(let typed, let folder): run.each([folder]) { try run.create(typed, in: $0) }
        case .compress(let paths): run.each([paths.first ?? ""]) { _ in try run.compress(paths) }
        case .extract(let archives, let folder):
            control.update { $0.total = archives.reduce(0) { $0 + (Stamp($1, followingLink: true)?.size ?? 0) } }
            run.each(archives) { try run.extract($0, into: folder) }
        case .setLocked(let paths, let isLocked): run.each(paths) { try run.adjust($0) { $0.isLocked = isLocked } }
        case .setPermissions(let paths, let mode): run.each(paths) { try run.adjust($0) { $0.mode = $0.mode & 0o7000 | mode & 0o777 } }
        case .setOpener(let path, let opener): run.each([path]) { try run.setOpener($0, opener?.value) }
        case .putBack(let items):
            let byPath = Dictionary(items.map { ($0.full, $0) }) { first, _ in first }
            // New files leave first: one can be where a folder was.
            run.each(items.filter { $0.copy == nil }.map(\.full) + items.filter { $0.copy != nil }.map(\.full)) { try run.putBack(byPath[$0]!) }
        case .discardLines(let lines): run.each([lines.path]) { _ in try run.discardLines(lines) }
        }
        return run.outcome
    }

    private static func name(of request: Request) -> String {
        func items(_ verb: String, _ paths: [String]) -> String {
            paths.count == 1 ? "\(verb) of “\(PathTools.name(of: paths[0]))”" : "\(verb) of \(paths.count) Items"
        }
        return switch request {
        case .copy(let paths, _): items("Copy", paths)
        case .move(let paths, _): items("Move", paths)
        case .duplicate(let paths): items("Duplicate", paths)
        case .trash(let paths): paths.count == 1 ? "Move of “\(PathTools.name(of: paths[0]))” to Trash" : "Move of \(paths.count) Items to Trash"
        case .rename(let path, _): items("Rename", [path])
        case .newFolder: "New Folder"
        case .create: "New Item"
        case .compress(let paths): items("Compression", paths)
        case .extract(let paths, _): items("Extraction", paths)
        case .setLocked(let paths, let isLocked): items(isLocked ? "Locking" : "Unlocking", paths)
        case .setPermissions(let paths, _): items("Permissions", paths)
        case .setOpener(let path, _): items("App", [path])
        case .putBack(let kept): kept.count == 1 ? "Discarded Change to “\(PathTools.name(of: kept[0].full))”" : "\(kept.count) Discarded Changes"
        case .discardLines(let lines): "Discarded Lines in “\(PathTools.name(of: lines.path))”"
        }
    }

    // MARK: Taking back

    /// Undoes a record, newest step first. Checks everything before touching anything.
    ///
    /// The result is itself a record, so redo is reverting a revert.
    public func revert(_ record: OperationRecord, control: OperationControl = OperationControl()) -> RevertOutcome {
        func outcome(_ done: [OperationRecord.Step], _ left: [OperationRecord.Step], _ error: OperationError?) -> RevertOutcome {
            RevertOutcome(reverted: OperationRecord(name: record.name, steps: done),
                          remaining: OperationRecord(name: record.name, steps: left), failure: error)
        }
        do { try checkRevertible(record) } catch { return outcome([], record.steps, Self.asOperationError(error, record.name)) }

        let run = Run(name: record.name, trash: trash, control: control, resolve: { _ in Decision(.cancel) })
        var left = record.steps
        while let step = left.last {
            do {
                try control.checkCancelled()
                switch step {
                case .appeared(let path, let fingerprint):
                    try Self.requireUnchanged(path, fingerprint)
                    try run.trash(path)
                case .trashed(let path, let inTrash, _):
                    try Disk.rename(inTrash, to: path)
                    run.note(.appeared(path: path, fingerprint: Disk.fingerprint(path)))
                case .moved(let from, let to, let stamp):
                    guard stamp.isSameItem(as: Stamp(to)) else { throw OperationError.changed(PathTools.name(of: to)) }
                    try run.moveBack(to, to: from)
                case .adjusted(let path, let stamp, let from, let to):
                    guard stamp.isSameItem(as: Stamp(path)), Guard(path) == to else { throw OperationError.changed(PathTools.name(of: path)) }
                    try run.adjust(path) { $0 = from }
                case .opener(let path, let stamp, let from, let to):
                    guard stamp.isSameItem(as: Stamp(path)), Disk.attribute(Opener.note, of: path)?.value == to else { throw OperationError.changed(PathTools.name(of: path)) }
                    try run.setOpener(path, from)
                }
                left.removeLast()
            } catch {
                let error = Self.asOperationError(error, record.name)
                // The move back is done, only originals linger: that step is not left to do again.
                if case .originalKept = error { left.removeLast() }
                return outcome(run.outcome.record.steps, left, error)
            }
        }
        return outcome(run.outcome.record.steps, [], nil)
    }

    private static func requireUnchanged(_ path: String, _ fingerprint: Int?) throws {
        guard let fingerprint, Disk.fingerprint(path) == fingerprint else { throw OperationError.changed(PathTools.name(of: path)) }
    }

    /// Walks through the steps without doing them, keeping track of what they would free and bring back.
    private func checkRevertible(_ record: OperationRecord) throws {
        var freed: Set<String> = []
        var restored: [String] = []
        var touched: [String] = []
        func requireRoom(at path: String, for stamp: Stamp) throws {
            if let there = Stamp(path), !freed.contains(path), !there.isSameItem(as: stamp) {
                throw OperationError.exists(PathTools.name(of: path))
            }
            let parent = PathTools.parent(of: path) ?? "/"
            guard PathTools.isFolder(parent) || restored.contains(where: { parent == $0 || parent.hasPrefix($0 + "/") }) else {
                throw OperationError.vanished(PathTools.name(of: parent))
            }
        }
        for step in record.steps.reversed() {
            switch step {
            case .appeared(let path, let fingerprint):
                // When earlier steps still have to empty or fill this folder, it is checked when its turn comes.
                // The same goes for what another step has yet to bring back to this name.
                if !restored.contains(path), !touched.contains(where: { $0.hasPrefix(path + "/") }) { try Self.requireUnchanged(path, fingerprint) }
                freed.insert(path)
                touched.append(path)
            case .trashed(let path, let inTrash, let stamp):
                guard stamp.isSameItem(as: Stamp(inTrash)) else { throw OperationError.vanished(PathTools.name(of: path)) }
                try requireRoom(at: path, for: stamp)
                restored.append(path)
                touched.append(path)
            case .moved(let from, let to, let stamp):
                guard restored.contains(to) || stamp.isSameItem(as: Stamp(to)) else { throw OperationError.changed(PathTools.name(of: to)) }
                try requireRoom(at: from, for: stamp)
                freed.insert(to)
                restored.append(from)
                touched += [from, to]
            case .adjusted(let path, let stamp, _, let to):
                guard stamp.isSameItem(as: Stamp(path)), Guard(path) == to else { throw OperationError.changed(PathTools.name(of: path)) }
            case .opener(let path, let stamp, _, let to):
                guard stamp.isSameItem(as: Stamp(path)), Disk.attribute(Opener.note, of: path)?.value == to else { throw OperationError.changed(PathTools.name(of: path)) }
            }
        }
    }

    static func asOperationError(_ error: any Error, _ name: String) -> OperationError {
        error as? OperationError ?? .system(name: name, code: EIO)
    }
}

// MARK: - One operation

/// The state of one running operation. Lives on one thread.
private final class Run {
    enum Mode { case copy, move }

    private(set) var outcome: FileOperations.Outcome
    private let trashCan: any Trash
    private let control: OperationControl
    private let resolve: FileOperations.Resolver
    private var remembered: [Conflict.Kind: Resolution] = [:]
    /// Names this very operation has filled.
    private var placed: Set<String> = []

    init(name: String, trash: any Trash, control: OperationControl, resolve: @escaping FileOperations.Resolver) {
        outcome = .init(record: OperationRecord(name: name, steps: []))
        trashCan = trash
        self.control = control
        self.resolve = resolve
    }

    func note(_ step: OperationRecord.Step) { outcome.record.steps.append(step) }

    /// Runs one item after another. A failed item does not stop the others, a full disk does.
    func each(_ paths: [String], _ work: (String) throws -> Void) {
        for path in paths {
            do {
                try control.checkCancelled()
                try work(path)
            } catch OperationError.cancelled {
                outcome.wasCancelled = true
                return
            } catch {
                let error = FileOperations.asOperationError(error, PathTools.name(of: path))
                outcome.failures.append(.init(path: path, error: error))
                if error.stopsEverything { return }
            }
        }
    }

    // MARK: Simple operations

    @discardableResult
    func trash(_ path: String) throws -> String {
        guard let stamp = Stamp(path) else { throw OperationError.vanished(PathTools.name(of: path)) }
        if stamp.isLocked { throw OperationError.locked(PathTools.name(of: path)) }
        if Disk.isMountPoint(path, stamp) { throw OperationError.isDisk(PathTools.name(of: path)) }
        let inTrash = try trashCan.trash(path)
        note(.trashed(path: path, inTrash: inTrash, stamp: Stamp(inTrash) ?? stamp))
        return inTrash
    }

    func rename(_ path: String, to name: String) throws {
        try FileNames.validate(name)
        guard let folder = PathTools.parent(of: path) else { throw OperationError.noPermission(path) }
        guard let stamp = Stamp(path) else { throw OperationError.vanished(PathTools.name(of: path)) }
        let target = Disk.join(folder, name)
        if name.utf8.elementsEqual(PathTools.name(of: path).utf8) { return outcome.results.append(path) }
        try Disk.rename(path, to: target)
        note(.moved(from: path, to: target, stamp: Stamp(target) ?? stamp))
        outcome.results.append(target)
    }

    func newFolder(in folder: String) throws {
        while true {
            let name = FileNames.firstFree(in: folder) { $0 == 1 ? "untitled folder" : "untitled folder \($0)" }
            let path = Disk.join(folder, name)
            if mkdir(path, 0o777) != 0 {
                if errno == EEXIST { continue }
                throw OperationError(errno: errno, path: folder)
            }
            return appeared(path)
        }
    }

    func create(_ typed: String, in folder: String) throws {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("/") || text.hasPrefix("~") { throw OperationError.invalidName("Type a path inside this folder.") }
        let parts = text.split(separator: "/").map(String.init).filter { $0 != "." }
        guard !parts.isEmpty else { throw OperationError.invalidName("Type a name.") }
        if parts.contains("..") { throw OperationError.invalidName("The path can’t leave this folder.") }
        try parts.forEach(FileNames.validate)

        let foldersOnly = text.hasSuffix("/")
        guard let root = PathTools.realPath(folder) else { throw OperationError.vanished(PathTools.name(of: folder)) }
        var current = folder
        var made: [String] = []
        do {
            for (index, part) in parts.enumerated() {
                current = Disk.join(current, part)
                let isLast = index == parts.count - 1
                if Disk.exists(current) {
                    if isLast { throw OperationError.exists(part) }
                    guard PathTools.isFolder(current) else { throw OperationError.invalidName("“\(part)” is a file, not a folder.") }
                    // A link could lead somewhere else entirely.
                    guard let real = PathTools.realPath(current), real == root || real.hasPrefix(root == "/" ? "/" : root + "/") else {
                        throw OperationError.invalidName("“\(part)” is a link that leaves this folder.")
                    }
                } else if isLast, !foldersOnly {
                    let fd = open(current, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o666)
                    guard fd >= 0 else { throw OperationError(errno: errno, path: current) }
                    close(fd)
                    made.append(current)
                } else {
                    try Disk.check(mkdir(current, 0o777), current)
                    made.append(current)
                }
            }
        } catch {
            // Only empty folders made a moment ago; anything else makes rmdir refuse.
            for path in made.reversed() { rmdir(path) }
            throw error
        }
        if let top = made.first { note(.appeared(path: top, fingerprint: Disk.fingerprint(top))) }
        outcome.results.append(Disk.join(folder, parts[0]))
    }

    // MARK: Archives

    func compress(_ paths: [String]) throws {
        let made = try Compression(of: paths, control: control)
        defer { made.discard() }
        appeared(try made.commit())
    }

    func extract(_ archive: String, into folder: String?) throws {
        guard let folder = folder ?? PathTools.parent(of: archive) else { throw OperationError.notAnArchive(archive) }
        guard PathTools.isFolder(folder) else { throw OperationError.vanished(PathTools.name(of: folder)) }
        let made = try Extraction(of: archive, in: folder, control: control)
        defer { made.discard() }
        appeared(try made.commit())
        outcome.leftOut += made.leftOut
    }

    // MARK: As last seen

    func putBack(_ item: KeptItem) throws {
        try control.checkCancelled()
        let target = item.full, name = PathTools.name(of: target)
        guard let folder = PathTools.parent(of: target), let root = PathTools.realPath(item.root) else { throw OperationError.vanished(PathTools.name(of: item.root)) }
        guard let copy = item.copy else {
            // Gone already is as good.
            if Disk.exists(target) { try requireInside(folder, root); try trash(target) }
            return
        }
        guard Disk.exists(copy) else { throw OperationError.vanished(name) }
        // The nearest folder there still is. A link in its place could lead anywhere.
        var missing: [String] = [], base = folder
        while Stamp(base) == nil, let up = PathTools.parent(of: base) {
            missing.append(base)
            base = up
        }
        guard Stamp(base, followingLink: true)?.isFolder == true else { throw OperationError.exists(PathTools.name(of: base)) }
        try requireInside(base, root)
        do {
            for path in missing.reversed() { try Disk.check(mkdir(path, 0o777), path) }
            let existing = Stamp(target)
            if existing?.isLocked == true { throw OperationError.locked(name) }
            let staged = try TreeCopy(of: copy, in: folder, control: control)
            defer { staged.discard() }
            try place(copy, staged, at: target, replacing: existing)
        } catch {
            // Only empty folders made a moment ago; anything else makes rmdir refuse.
            for path in missing { rmdir(path) }
            throw error
        }
        // Its folders came with it, and leave with it.
        appeared(missing.last ?? target)
        if !missing.isEmpty { outcome.results[outcome.results.count - 1] = target }
    }

    /// The same file with other contents.
    func discardLines(_ lines: LineDiscard) throws {
        let target = lines.path, name = PathTools.name(of: target)
        guard let folder = PathTools.parent(of: target), let root = PathTools.realPath(lines.root) else { throw OperationError.vanished(PathTools.name(of: lines.root)) }
        try requireInside(folder, root)
        guard let existing = Stamp(target) else { throw OperationError.vanished(name) }
        guard lines.stamp.isUnchanged(from: existing) else { throw OperationError.changed(name) }
        if existing.isLocked { throw OperationError.locked(name) }
        // A copy of the file itself, so that its rights and notes stay.
        let staged = try TreeCopy(of: target, in: folder, control: control)
        defer { staged.discard() }
        try staged.write(lines.content)
        do { try place(target, staged, at: target, replacing: existing) } catch OperationError.exists { throw OperationError.changed(name) }
        // The copy got its own from where the file was, which is itself by now.
        if case .trashed(_, let inTrash, _)? = outcome.record.steps.last, Disk.hasACL(inTrash) { copyfile(inTrash, target, nil, copyfile_flags_t(COPYFILE_ACL | COPYFILE_NOFOLLOW)) }
        appeared(target)
    }

    private func requireInside(_ folder: String, _ root: String) throws {
        guard let real = PathTools.realPath(folder), real == root || real.hasPrefix(root == "/" ? "/" : root + "/") else {
            throw OperationError.changed(PathTools.name(of: folder))
        }
    }

    // MARK: Lock and permissions

    /// Changes the item alone. What a link leads to is another item, and links have nothing to change.
    func adjust(_ path: String, _ change: (inout Guard) -> Void) throws {
        let name = PathTools.name(of: path)
        guard let stamp = Stamp(path), let before = Guard(path) else { throw OperationError.vanished(name) }
        if stamp.type == S_IFLNK { throw OperationError.notKept(name) }
        guard Disk.isOwn(path) else { throw OperationError.notOwner(name) }
        var wanted = before
        change(&wanted)
        guard wanted != before else { return outcome.results.append(path) }
        // The lock would refuse new permissions, unless it goes at the same time.
        if before.isLocked, wanted.isLocked { throw OperationError.locked(name) }
        let lock = UInt32(UF_IMMUTABLE)
        do {
            if before.isLocked { try Disk.check(lchflags(path, stamp.flags & ~lock), path) }
            if wanted.mode != before.mode { try Disk.check(lchmod(path, mode_t(wanted.mode)), path) }
            if wanted.isLocked { try Disk.check(lchflags(path, stamp.flags | lock), path) }
            guard Guard(path) == wanted else { throw OperationError.notKept(name) }
        } catch {
            // As it was.
            lchflags(path, stamp.flags & ~lock)
            lchmod(path, mode_t(before.mode))
            lchflags(path, stamp.flags)
            throw error
        }
        note(.adjusted(path: path, stamp: stamp, from: before, to: wanted))
        outcome.results.append(path)
    }

    /// Only a note on the file. Nothing in it changes.
    func setOpener(_ path: String, _ value: [UInt8]?) throws {
        let name = PathTools.name(of: path)
        guard let stamp = Stamp(path) else { throw OperationError.vanished(name) }
        guard stamp.type == S_IFREG || stamp.isFolder else { throw OperationError.notKept(name) }
        if stamp.isLocked { throw OperationError.locked(name) }
        let before = Disk.attribute(Opener.note, of: path)?.value
        guard value != before else { return outcome.results.append(path) }
        if let value { try Disk.Attribute(value: value).set(Opener.note, on: path) } else { try Disk.check(removexattr(path, Opener.note, XATTR_NOFOLLOW), path) }
        guard Disk.attribute(Opener.note, of: path)?.value == value else { throw OperationError.notKept(name) }
        note(.opener(path: path, stamp: stamp, from: before, to: value))
        outcome.results.append(path)
    }

    private func appeared(_ path: String) {
        note(.appeared(path: path, fingerprint: Disk.fingerprint(path)))
        outcome.results.append(path)
    }

    // MARK: Copy and move

    /// Adds up the bytes, for the progress bar.
    func measure(_ paths: [String]) {
        var total: Int64 = 0
        func add(_ path: String) {
            guard !control.isCancelled, let stamp = Stamp(path) else { return }
            if stamp.isFolder {
                for name in (try? Disk.children(of: path)) ?? [] { add(Disk.join(path, name)) }
            } else {
                total += stamp.size
            }
        }
        paths.forEach(add)
        control.update { $0.total = total }
    }

    func transferAll(_ sources: [String], into folder: String, _ mode: Mode) {
        guard let destination = Stamp(folder, followingLink: true), destination.isFolder else {
            outcome.failures.append(.init(path: folder, error: .vanished(PathTools.name(of: folder))))
            return
        }
        let copied = mode == .copy ? sources : sources.filter { Stamp($0)?.device != destination.device }
        if !copied.isEmpty { measure(copied) }
        each(sources) { try transfer($0, into: folder, mode, isMerging: false) }
    }

    func duplicate(_ path: String) throws {
        guard let folder = PathTools.parent(of: path) else { throw OperationError.unsupported(path) }
        try transfer(path, into: folder, .copy, isMerging: false)
    }

    /// Brings one item into `folder`, asking about anything already there under its name.
    private func transfer(_ source: String, into folder: String, _ mode: Mode, isMerging: Bool) throws {
        try control.checkCancelled()
        guard let stamp = Stamp(source) else { throw OperationError.vanished(PathTools.name(of: source)) }
        guard let destination = Stamp(folder, followingLink: true) else { throw OperationError.vanished(PathTools.name(of: folder)) }
        let isAtHome = PathTools.parent(of: source).map { destination.isSameItem(as: Stamp($0, followingLink: true)) } ?? false
        if isAtHome, mode == .move { return outcome.results.append(source) }
        if mode == .move, Disk.isMountPoint(source, stamp) { throw OperationError.isDisk(PathTools.name(of: source)) }
        if stamp.isFolder, Disk.isInside(folder, stamp) { throw OperationError.intoItself(PathTools.name(of: source)) }

        let isPlainFolder = stamp.isFolder && !Self.isPackage(source)
        var name = PathTools.name(of: source)
        if isAtHome { name = FileNames.copyName(name, isFolder: isPlainFolder, in: folder) }

        let needsCopy = mode == .copy || stamp.device != destination.device
        // Better to refuse now than after copying for ten minutes.
        if mode == .move, needsCopy { try TreeCopy.canRemove(source) }
        var staged: TreeCopy?
        defer { staged?.discard() }

        while true {
            let target = Disk.join(folder, name)
            var replaced: Stamp?
            if let existing = Stamp(target) {
                if isAtHome {
                    name = FileNames.copyName(PathTools.name(of: source), isFolder: isPlainFolder, in: folder)
                    continue
                }
                switch try decide(source, stamp, target, existing, isMerging: isMerging) {
                case .cancel: throw OperationError.cancelled
                case .skip: return
                case .keepBoth:
                    name = FileNames.numberedName(PathTools.name(of: source), isFolder: isPlainFolder, in: folder)
                    continue
                case .merge: return try merge(source, into: target, mode)
                case .replace:
                    // The Trash would take the source along.
                    if existing.isFolder, Disk.isInside(PathTools.parent(of: source) ?? "/", existing) {
                        throw OperationError.replacesOwnParent(PathTools.name(of: source))
                    }
                    if existing.isLocked { throw OperationError.locked(PathTools.name(of: target)) }
                    replaced = existing
                }
            }

            if needsCopy, staged == nil {
                let copy = try TreeCopy(of: source, in: folder, control: control)
                staged = copy
                if mode == .move { try copy.verify() }
            }
            do {
                try place(source, staged, at: target, replacing: replaced)
            } catch OperationError.exists {
                continue // Something took the name meanwhile, or changed there. Ask (again).
            }

            placed.insert(target)
            if mode == .copy {
                appeared(target)
            } else {
                // Before touching the original: if that goes wrong, this copy must not be undoable into the Trash.
                outcome.results.append(target)
                try staged?.removeOriginal()
                note(.moved(from: source, to: target, stamp: Stamp(target) ?? stamp))
            }
            return
        }
    }

    /// Takes the final name. What is there goes to the Trash first, and comes back if this fails.
    private func place(_ source: String, _ staged: TreeCopy?, at target: String, replacing replaced: Stamp?) throws {
        try control.checkCancelled()
        func put() throws {
            if let staged { try staged.commit(to: target) } else { try Disk.rename(source, to: target) }
        }
        guard let replaced else { return try put() }
        // Only what the person saw and agreed to replace.
        guard replaced.isUnchanged(from: Stamp(target)) else { throw OperationError.exists(PathTools.name(of: target)) }
        let inTrash = try trash(target)
        do { try put() } catch {
            // If the way back is blocked too, the step stays on record and Undo can still restore it.
            if (try? Disk.rename(inTrash, to: target)) != nil { outcome.record.steps.removeLast() }
            throw error
        }
    }

    /// Undo of a move: the same care, but no questions, because the place was checked to be free.
    func moveBack(_ source: String, to target: String) throws {
        guard let stamp = Stamp(source) else { throw OperationError.vanished(PathTools.name(of: source)) }
        let folder = PathTools.parent(of: target) ?? "/"
        var staged: TreeCopy?
        defer { staged?.discard() }
        if stamp.device != Stamp(folder, followingLink: true)?.device {
            measure([source])
            try TreeCopy.canRemove(source)
            let copy = try TreeCopy(of: source, in: folder, control: control)
            staged = copy
            try copy.verify()
        }
        try place(source, staged, at: target, replacing: nil)
        try staged?.removeOriginal()
        note(.moved(from: source, to: target, stamp: Stamp(target) ?? stamp))
    }

    private func merge(_ source: String, into target: String, _ mode: Mode) throws {
        for name in try Disk.children(of: source) {
            if name == ".DS_Store", Disk.exists(Disk.join(target, name)) { continue }
            do {
                try transfer(Disk.join(source, name), into: target, mode, isMerging: true)
            } catch OperationError.cancelled {
                throw OperationError.cancelled
            } catch {
                let error = FileOperations.asOperationError(error, name)
                outcome.failures.append(.init(path: Disk.join(source, name), error: error))
                if error.stopsEverything { throw error }
            }
        }
        // The emptied original leaves by way of the Trash, so that Undo brings it back as it was.
        if mode == .move, Self.isHollow(source) { try trash(source) }
        outcome.results.append(target)
    }

    /// Only folders left, nothing of value.
    private static func isHollow(_ path: String) -> Bool {
        guard Stamp(path)?.isFolder == true, let names = try? Disk.children(of: path) else { return false }
        return names.allSatisfy { $0 == ".DS_Store" || isHollow(Disk.join(path, $0)) }
    }

    private func decide(_ source: String, _ incoming: Stamp, _ target: String, _ existing: Stamp, isMerging: Bool) throws -> Resolution {
        let conflict = Conflict(
            incoming: Self.side(source, incoming), existing: Self.side(target, existing),
            canMerge: incoming.isFolder && existing.isFolder && !Self.isPackage(source) && !Self.isPackage(target)
        )
        // Merging a folder means merging the folders in it.
        if isMerging, conflict.kind == .folders { return .merge }
        if let known = remembered[conflict.kind] {
            // "Replace all" was about what was here before, not about two incoming items of one name.
            return known == .replace && placed.contains(target) ? .keepBoth : known
        }
        let decision = resolve(conflict)
        // A disk full of folders must not be "merged" into a file by a mistaken answer.
        let resolution = decision.resolution == .merge && !conflict.canMerge ? .keepBoth : decision.resolution
        if decision.appliesToAll { remembered[conflict.kind] = resolution }
        return resolution
    }

    private static func side(_ path: String, _ stamp: Stamp) -> Conflict.Side {
        Conflict.Side(
            path: path, isFolder: stamp.isFolder, size: stamp.isFolder ? nil : stamp.size,
            itemCount: stamp.isFolder ? try? Disk.children(of: path).count { $0 != ".DS_Store" } : nil,
            modified: Date(timeIntervalSince1970: Double(stamp.modified) / 1e9)
        )
    }

    private static func isPackage(_ path: String) -> Bool {
        guard !FileKind.fileExtension(of: PathTools.name(of: path)).isEmpty else { return false }
        return (try? URL(filePath: path, directoryHint: .isDirectory).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
    }
}
