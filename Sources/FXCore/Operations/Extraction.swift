import Foundation

/// Unpacks one archive into a hidden folder beside its destination, and looks at what came out before anybody sees it.
///
/// Archives come from anywhere, so none is trusted. The tool refuses names with `..` and names that lead through a link,
/// and makes absolute ones relative. What it lets pass is dealt with here: links that lead out, hard links to other files,
/// names that end up as one on this disk, devices, special permissions, and more than the disk can hold.
final class Extraction {
    /// What unpacking may never use up: some room is always left for everything else on the disk.
    static func reserve(_ free: Int64) -> Int64 { min(1_000_000_000, free / 10) }

    let name: String
    /// Things that were not made, and why it is better so.
    private(set) var leftOut: [String] = []

    private let archive: String
    private let folder: String
    private let temporary: String
    private let control: OperationControl
    private let free: (String) -> Int64?
    /// The part of the temporary folder that is wanted: all of it, or the only thing in it.
    private var root: String

    init(of archive: String, in folder: String, control: OperationControl, free: @escaping (String) -> Int64? = Disk.freeSpace) throws {
        self.archive = archive
        self.folder = folder
        self.control = control
        self.free = free
        name = PathTools.name(of: archive)
        temporary = Disk.temporaryPath(in: folder)
        root = temporary
        try unpack()
    }

    /// What was committed is no longer there.
    func discard() { Disk.removeOwn(temporary) }

    private var wanted: String { root == temporary ? ArchiveFormat.contentName(of: name) : PathTools.name(of: root) }

    /// Gives it the first free name and returns the new path.
    func commit() throws -> String {
        try control.checkCancelled()
        let isFolder = Stamp(root)?.isFolder ?? false
        var name = wanted
        while true {
            if Disk.exists(Disk.join(folder, name)) { name = FileNames.numberedName(wanted, isFolder: isFolder, in: folder) }
            do {
                try Disk.rename(root, to: Disk.join(folder, name))
                return Disk.join(folder, name)
            } catch OperationError.exists { continue }
        }
    }

    // MARK: Unpacking

    private func unpack() throws {
        // Without waiting, in case it is a pipe.
        let file = open(archive, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw OperationError(errno: errno, path: archive) }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, let format = ArchiveFormat.detect(file) else { throw OperationError.notAnArchive(name) }
        let size = Int64(info.st_size)

        let atStart = free(folder) ?? .max, reserve = Self.reserve(atStart)
        if format == .zip, let list = ZipDirectory(file, size: size) {
            if list.needsPassword { throw OperationError.needsPassword(name) }
            if list.size > atStart - reserve { throw OperationError.tooLarge(name) }
        }

        try Disk.check(mkdir(temporary, 0o777), folder)
        do {
            chmod(temporary, (Stamp.mode(temporary) ?? 0o700) | 0o700)
            control.update { $0.current = self.name }
            let before = control.progress.done
            // The tool reads through the same open file, so its place in it is known here too.
            let tick: (pid_t) throws -> Void = { [control, free, folder, name] _ in
                let place = lseek(file, 0, SEEK_CUR)
                control.update { $0.done = before + min(size, max(0, Int64(place))) }
                if let left = free(folder), left < reserve { throw OperationError.tooLarge(name) }
            }
            lseek(file, 0, SEEK_SET)
            if case .single(let packing) = format { try unpackSingle(file, packing, tick) } else { try unpackMany(file, tick) }
            control.update { $0.done = before + size }
        } catch {
            Disk.removeOwn(temporary)
            throw error
        }
    }

    private func unpackSingle(_ file: Int32, _ packing: ArchiveFormat.Packing, _ tick: (pid_t) throws -> Void) throws {
        let path = Disk.join(temporary, ArchiveFormat.contentName(of: name))
        let output = open(path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o666)
        guard output >= 0 else { throw OperationError(errno: errno, path: folder) }
        defer { close(output) }
        let result = try ToolRun.run(packing.tool.path, packing.tool.arguments, input: file, output: output, control: control, tick: tick)
        guard result.status == 0 else { throw failure(result) }
        root = path
        try finish([path])
    }

    private func unpackMany(_ file: Int32, _ tick: (pid_t) throws -> Void) throws {
        var listed = Listing()
        let result = try ToolRun.run(
            "/usr/bin/tar",
            // A password is given so that it is never asked for: nobody would see the question.
            ["-xvf", "-", "--no-acls", "--no-fflags", "--mac-metadata", "--passphrase", "none"],
            in: temporary, input: file, control: control, tick: tick
        ) { if $0.hasPrefix("x ") { listed.add($0.dropFirst(2)) } }
        guard result.status == 0 else { throw failure(result) }

        // What a Mac adds for itself, already used by now.
        for name in ["__MACOSX", ".DS_Store"] { Disk.removeOwn(Disk.join(temporary, name), inside: temporary) }
        let all = try walk(temporary)
        if let clash = listed.clash(made: all.map { PathTools.relative($0, to: temporary) }) { throw OperationError.sameNames(name, clash) }
        let top = try Disk.children(of: temporary)
        guard let first = top.first else { throw OperationError.emptyArchive(name) }
        if top.count == 1 { root = Disk.join(temporary, first) }
        try finish(all)
    }

    private func failure(_ result: ToolRun.Result) -> OperationError {
        if result.errors.contains("passphrase") { return .needsPassword(name) }
        if result.errors.contains("No space left on device") { return .diskFull }
        if result.errors.contains("Path contains '..'") || result.errors.contains("Cannot extract through symlink") { return .unsafeArchive(name) }
        return .damagedArchive(name)
    }

    // MARK: Looking at what came out

    /// Everything in there. Folders are opened up on the way, or they could neither be looked into nor moved.
    private func walk(_ folder: String) throws -> [String] {
        var found: [String] = []
        for name in try Disk.children(of: folder) {
            try control.checkCancelled()
            let path = Disk.join(folder, name)
            guard let stamp = Stamp(path) else { continue }
            found.append(path)
            if stamp.isFolder {
                if let mode = Stamp.mode(path), mode & 0o700 != 0o700 { chmod(path, mode | 0o700) }
                found += try walk(path)
            }
        }
        return found
    }

    private func finish(_ paths: [String]) throws {
        func leaveOut(_ path: String, _ why: String) {
            if leftOut.count < 100 { leftOut.append("“\(PathTools.relative(path, to: temporary))” \(why)") }
            Disk.removeOwn(path, inside: temporary)
        }
        var links: [UInt64: (found: Int, claimed: Int)] = [:]
        for path in paths {
            var info = stat()
            guard lstat(path, &info) == 0 else { continue }
            switch info.st_mode & S_IFMT {
            case S_IFREG: if info.st_nlink > 1 { links[info.st_ino, default: (0, Int(info.st_nlink))].found += 1 }
            case S_IFDIR: break
            case S_IFLNK: if Self.leadsOut(path, of: root) { leaveOut(path, "is a link that leads out of the archive") }
            default: leaveOut(path, "is a special system file")
            }
        }
        // Another name of a file that is not in here would let the archive's owner change that file.
        guard links.values.allSatisfy({ $0.found == $0.claimed }) else { throw OperationError.unsafeArchive(name) }

        let mark = Disk.attribute(Self.quarantine, of: archive, followingLink: true)
        for path in root == temporary ? [temporary] + paths : paths {
            try control.checkCancelled()
            guard let stamp = Stamp(path) else { continue }
            if Disk.hasACL(path) { Disk.clearACL(path) }
            guard stamp.type != S_IFLNK else {
                if let mark { try mark.set(Self.quarantine, on: path) }
                continue
            }
            guard let mode = Stamp.mode(path) else { continue }
            // Not even for its owner may a program from an archive run with somebody else's rights.
            let kept = mode & 0o777 | (stamp.isFolder ? 0o700 : 0)
            if let mark {
                if kept & 0o200 == 0 { chmod(path, kept | 0o200) }
                try mark.set(Self.quarantine, on: path)
            }
            if Stamp.mode(path) != kept { try Disk.check(chmod(path, kept), path) }
        }
    }

    /// "This came from the internet." macOS checks such programs before they run, so what comes out must carry it on.
    static let quarantine = "com.apple.quarantine"

    /// Follows a link step by step, as the system would, without ever leaving `root`.
    static func leadsOut(_ link: String, of root: String) -> Bool {
        guard link != root, let target = try? TreeCopy.linkTarget(link) else { return true }
        var current = PathTools.parent(of: link) ?? "/", left = 40
        var steps = target.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if target.hasPrefix("/") || target.isEmpty { return true }
        while !steps.isEmpty {
            let step = steps.removeFirst()
            if step == "." { continue }
            if step == ".." {
                if current == root { return true }
                current = PathTools.parent(of: current) ?? "/"
                continue
            }
            let next = Disk.join(current, step)
            guard Stamp(next)?.type == S_IFLNK else { current = next; continue }
            left -= 1
            guard left > 0, let further = try? TreeCopy.linkTarget(next), !further.hasPrefix("/") else { return true }
            steps = further.split(separator: "/").map(String.init) + steps
        }
        return false
    }

    /// What the tool says it made, to be held against what is there.
    ///
    /// `README` and `readme` are one name on most Macs, and the second would silently replace the first.
    struct Listing {
        private var names: Set<Data> = []

        /// As printed: odd letters are written as numbers, which does for telling names apart.
        mutating func add(_ line: some StringProtocol) {
            var path = Data()
            for part in line.utf8.split(separator: UInt8(ascii: "/")) where !part.elementsEqual(".".utf8) {
                if !path.isEmpty { path.append(UInt8(ascii: "/")) }
                path.append(contentsOf: part)
                names.insert(path)
            }
        }

        private static func counts(_ path: String) -> Bool {
            !path.hasPrefix("__MACOSX") && path != ".DS_Store" && !PathTools.name(of: path).hasPrefix("._")
        }

        /// One of the names that fell together, or nil when all of them are there.
        func clash(made: [String]) -> String? {
            let listed = names.map { String(decoding: $0, as: UTF8.self) }.filter(Self.counts)
            guard listed.count > made.count(where: Self.counts) else { return nil }
            var seen: Set<String> = []
            return listed.sorted().first { !seen.insert($0.precomposedStringWithCanonicalMapping.lowercased()).inserted } ?? listed[0]
        }
    }
}
