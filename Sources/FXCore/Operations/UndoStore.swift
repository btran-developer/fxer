import Foundation

/// Keeps what can be undone when FXer quits, in a file only this user can read.
///
/// The notes tell files apart by their numbers on the disk, and those of a disk can change when the Mac restarts.
/// So they count until then, and undoing makes the same checks as ever: nothing is touched unless it is still as FXer left it.
public struct UndoStore: Sendable {
    private struct Contents: Codable {
        var version = 1
        let session: String
        let records: [OperationRecord]
    }

    private let path: String
    private let session: String
    /// A record of a huge merge would make every later save slow.
    static let limit = 20_000

    public init(path: String, session: String = UndoStore.bootSession) {
        self.path = path
        self.session = session
    }

    /// Different after every start of the Mac.
    public static let bootSession: String = {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return UUID().uuidString }
        var text = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &text, &size, nil, 0) == 0 else { return UUID().uuidString }
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }()

    /// Blocking. The newest that fit.
    public func save(_ ledger: UndoLedger) {
        var records: [OperationRecord] = [], steps = 0
        for record in ledger.undo.reversed() {
            steps += record.steps.count
            if steps > Self.limit { break }
            records.append(record)
        }
        guard !records.isEmpty else { unlink(path); return }
        guard let data = try? JSONEncoder().encode(Contents(session: session, records: records.reversed())), let folder = PathTools.parent(of: path) else { return }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Whole or not at all, and never readable by others, not even for a moment.
        let new = path + ".new"
        unlink(new)
        let fd = open(new, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try handle.write(contentsOf: data) } catch { unlink(new); return }
        if Darwin.rename(new, path) != 0 { unlink(new) }
    }

    /// Blocking. Anything unexpected counts as nothing.
    public func load() -> UndoLedger {
        guard let data = FileManager.default.contents(atPath: path), let contents = try? JSONDecoder().decode(Contents.self, from: data),
              contents.version == 1, contents.session == session else { return UndoLedger() }
        return UndoLedger(earlier: contents.records)
    }
}
