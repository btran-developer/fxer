import Foundation
import FXCore

/// Keeps the file that `fxer review` reads up to date, and hands the comments over when an agent asks for them. Nothing else can be asked for.
final class CommentSharing {
    static let shared = CommentSharing()

    /// Nil in test runs, unless they bring their own.
    var store: SharedComments? = Settings.isEphemeral ? nil : SharedComments(in: SystemSetup.support, requests: NSTemporaryDirectory() + (Bundle.main.bundleIdentifier ?? "dev.btran.fxer") + ".comments")
    private var bell: FolderBell?
    /// Being handed over. They stay new until it is noted how the files are.
    private var busy: Set<String> = []
    private let queue = DispatchQueue(label: "dev.btran.fxer.comments", qos: .userInitiated)

    func begin() {
        guard let store else { return }
        // Whoever left these is no longer waiting.
        queue.async { _ = store.takeRequests() }
        NotificationCenter.default.addObserver(self, selector: #selector(update), name: Comments.didChange, object: nil)
        update()
    }

    @objc private func update() {
        guard let store else { return }
        let entries = Comments.shared.roots.sorted().compactMap { root in
            Comments.shared.of(root).message(in: root).map { SharedComments.Entry(root: root, isNew: $0.isNew || busy.contains(root), message: $0.text) }
        }
        queue.async {
            let isNew = store.makeFolder()
            store.write(entries)
            Task { @MainActor in CommentSharing.shared.listen(anew: isNew) }
        }
    }

    private func listen(anew: Bool) {
        guard let store, anew || bell == nil else { return }
        bell = FolderBell(store.requests) { Task { @MainActor in await CommentSharing.shared.answer() } }
    }

    private func answer() async {
        guard let store else { return }
        let roots = Comments.shared.roots
        let wanted = await Looking.inBackground {
            let asked = Set(store.takeRequests())
            return asked.isEmpty ? [] : roots.filter { asked.contains(PathTools.realPath($0) ?? $0) }
        }
        for root in wanted where !busy.contains(root) && !Comments.shared.of(root).open.isEmpty {
            busy.insert(root)
            Task {
                guard let given = Comments.shared.handOver(root) else { busy.remove(root); return }
                let isProject = await Looking.inBackground { ProjectInfo.detect(at: root)?.root == root }
                _ = await Looking.shared.beginRound(given.comments, in: root, mayTrack: isProject)
                busy.remove(root)
                NotificationCenter.default.post(name: Comments.didChange, object: nil, userInfo: ["root": root, "read": given.comments.count])
            }
        }
    }

    /// FXer quits, and then nobody could note that they were read.
    func end() {
        guard let store else { return }
        self.store = nil
        bell = nil
        NotificationCenter.default.removeObserver(self)
        queue.sync { store.remove() }
    }
}
