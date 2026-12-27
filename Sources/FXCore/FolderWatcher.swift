import CoreServices
import Foundation

/// Reports changes to one folder's own rows, using FSEvents.
///
/// FSEvents always watches the whole tree below, so events from deeper levels
/// are dropped here. Changes directly inside a subfolder are kept, because they
/// can alter that subfolder's modified date.
public final class FolderWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.btran.fxer.watcher", qos: .utility)
    private let onChange: @Sendable (String) -> Void
    /// Nil to report the folder's own rows only. Otherwise asked about every path below it.
    private let isRelevant: (@Sendable (String) -> Bool)?
    // Both are only touched on `queue`.
    private var stream: FSEventStreamRef?
    private var root = ""

    /// - Parameter onChange: called once for each batch of events, with the first path that matters. Also once when something may have changed before the watching began.
    public convenience init(path: String, latency: Double = 0.2, isRelevant: (@Sendable (String) -> Bool)? = nil, onChange: @escaping @Sendable (String) -> Void) {
        self.init(path: path, latency: latency, isRelevant: isRelevant, starting: {}, onChange: onChange)
    }

    /// `starting` stands for the time that macOS takes to begin, in tests.
    init(path: String, latency: Double, isRelevant: (@Sendable (String) -> Bool)? = nil, starting: @escaping @Sendable () -> Void, onChange: @escaping @Sendable (String) -> Void) {
        self.onChange = onChange
        self.isRelevant = isRelevant
        // Resolving the path can touch a slow disk, so it happens off the caller's thread.
        let asked = Date.now
        queue.async { [weak self] in
            starting()
            self?.start(path, latency: latency)
            self?.catchUp(since: asked)
        }
    }

    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// The stream must not keep the watcher alive, and must not outlive it unsafely either.
    private final class Weak { weak var watcher: FolderWatcher?; init(_ w: FolderWatcher) { watcher = w } }

    private func start(_ path: String, latency: Double) {
        // Events carry real paths: /private/tmp, never /tmp.
        root = PathTools.realPath(path) ?? path
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passRetained(Weak(self)).toOpaque(), retain: nil,
            release: { info in if let info { Unmanaged<Weak>.fromOpaque(info).release() } },
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, count, rawPaths, flags, _ in
            guard let info, let watcher = Unmanaged<Weak>.fromOpaque(info).takeUnretainedValue().watcher else { return }
            let paths = rawPaths.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            for i in 0..<count where watcher.concerns(String(cString: paths[i]), flags: flags[i]) {
                watcher.onChange(String(cString: paths[i]))
                return
            }
        }
        guard let created = FSEventStreamCreate(
            nil, callback, &context, [root] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        ) else { return }
        stream = created
        FSEventStreamSetDispatchQueue(created, queue)
        FSEventStreamStart(created)
    }

    /// On a busy Mac it can take macOS seconds to begin, and it never tells what happened until then. Whoever asked has read the folder long before.
    /// Told once at most, also for a folder that was never there.
    private func catchUp(since asked: Date) {
        var info = stat()
        // One that is gone by now is news, too.
        let isNew = stat(root, &info) != 0 || Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9 >= asked.timeIntervalSince1970
        // The folder's own date tells of names only, not of what was written into a file or happened further down.
        if isNew || Date.now.timeIntervalSince(asked) > 0.2 { onChange(root) }
    }

    private func concerns(_ path: String, flags: FSEventStreamEventFlags) -> Bool {
        let always = kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
        if Int(flags) & always != 0 { return true }
        let changed = PathTools.normalize(path)
        if let isRelevant { return isRelevant(PathFormats.relative(changed, to: root) ?? changed) }
        return changed == root || PathTools.parent(of: changed) == root
    }
}
