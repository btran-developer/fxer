import Foundation

/// Makes a zip file under a hidden name beside its destination.
///
/// With macOS's `tar`, which can write zip files too: unlike its `zip`, it marks names as UTF-8, so that they are right on
/// other systems as well. Links stay links, permissions are kept, and nothing that only a Mac understands goes in.
final class Compression {
    let name: String
    let folder: String
    private let temporary: String
    private let control: OperationControl

    init(of paths: [String], control: OperationControl) throws {
        self.control = control
        // What is in a folder that is taken anyway comes along with it.
        var sources: [String] = []
        for path in Set(paths).sorted() where !sources.contains(where: { path.hasPrefix($0 + "/") }) { sources.append(path) }
        guard let first = sources.first else { throw OperationError.vanished("") }
        guard var common = PathTools.parent(of: first) else { throw OperationError.isDisk(first) }
        // Items from several folders keep the way to them, so that two of one name don't meet.
        while !sources.allSatisfy({ $0.hasPrefix(common == "/" ? "/" : common + "/") }) { common = PathTools.parent(of: common) ?? "/" }
        folder = common
        name = sources.count == 1 ? PathTools.name(of: first) + ".zip" : "Archive.zip"
        temporary = Disk.temporaryPath(in: common)

        let before = control.progress.done
        var total: Int64 = 0
        for source in sources { total += try Self.size(source, control) }
        control.update { $0.total = before + total; $0.current = PathTools.name(of: first) }

        let names = try Self.list(sources.map { PathTools.relative($0, to: common) })
        defer { close(names) }
        do {
            let result = try ToolRun.run(
                "/usr/bin/tar",
                ["-cf", temporary, "--format", "zip", "--exclude", ".DS_Store", "--no-xattrs", "--no-mac-metadata", "--no-acls", "--no-fflags", "--null", "-T", "-"],
                in: common, input: names, control: control,
                // Asked this way it says how far it is. It ignores the question until it is ready for it.
                tick: { kill($0, SIGINFO) }
            ) { line in
                guard line.hasPrefix("In: "), let part = line.split(separator: ",").dropFirst().first,
                      let bytes = Int64(part.split(separator: " ").first ?? "") else { return }
                control.update { $0.done = min($0.total, before + bytes) }
            }
            guard result.status == 0 else {
                // It says no more than "Write error", so the disk is asked.
                throw result.errors.contains("Write error") && (Disk.freeSpace(common) ?? .max) < 10_000_000 ? OperationError.diskFull : access(common, W_OK) != 0
                    ? OperationError(errno: errno, path: common) : OperationError.notCompressed(PathTools.name(of: first))
            }
        } catch {
            Disk.removeOwn(temporary)
            throw error
        }
        control.update { $0.done = $0.total }
    }

    /// What was committed is no longer there.
    func discard() { Disk.removeOwn(temporary) }

    func commit() throws -> String {
        try control.checkCancelled()
        while true {
            let target = Disk.join(folder, Disk.exists(Disk.join(folder, name)) ? FileNames.numberedName(name, isFolder: false, in: folder) : name)
            do {
                try Disk.rename(temporary, to: target)
                return target
            } catch OperationError.exists { continue }
        }
    }

    /// Adds up the bytes. Also finds what can't be read, before anything is written rather than after.
    private static func size(_ path: String, _ control: OperationControl) throws -> Int64 {
        try control.checkCancelled()
        guard let stamp = Stamp(path) else { throw OperationError.vanished(PathTools.name(of: path)) }
        switch stamp.type {
        case S_IFLNK: return 0
        case S_IFREG:
            guard access(path, R_OK) == 0 else { throw OperationError.unreadable(PathTools.name(of: path)) }
            return stamp.size
        case S_IFDIR:
            guard access(path, R_OK | X_OK) == 0 else { throw OperationError.unreadable(PathTools.name(of: path)) }
            return try Disk.children(of: path).reduce(0) { $1 == ".DS_Store" ? $0 : $0 + (try size(Disk.join(path, $1), control)) }
        default: throw OperationError.unsupported(PathTools.name(of: path))
        }
    }

    private static func list(_ names: [String]) throws -> Int32 {
        let file = try Disk.unnamedFile()
        do { try FileHandle(fileDescriptor: file, closeOnDealloc: false).write(contentsOf: Data(names.joined(separator: "\0").utf8) + [0]) } catch {
            close(file)
            throw OperationError.diskFull
        }
        lseek(file, 0, SEEK_SET)
        return file
    }
}
