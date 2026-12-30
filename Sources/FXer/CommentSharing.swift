import Foundation
import FXCore

/// Keeps the file that `fxer review` reads up to date, and hands the comments over when an agent asks for them.
/// It can also say something about each, which is shown with the comment. Nothing else can be asked for.
final class CommentSharing {
    static let shared = CommentSharing()

    /// Nil in test runs, unless they bring their own.
    var store: SharedComments? = Settings.isEphemeral ? nil : SharedComments(in: SystemSetup.support, requests: NSTemporaryDirectory() + (Bundle.main.bundleIdentifier ?? "dev.btran.fxer") + ".comments")
    private var bell: FolderBell?
    /// The messages being handed over, by project. They stay new until it is noted how the files are, and then stand there as given for a moment, even when
    /// somebody has already written another comment. Otherwise whoever waits would get only that one.
    private var handing: [String: (text: String, isDone: Bool)] = [:]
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
        let entries = Comments.shared.roots.sorted().compactMap { root -> SharedComments.Entry? in
            let comments = Comments.shared.of(root), waiting = comments.asked.compactMap(\.given?.number).sorted()
            if let now = handing[root] { return SharedComments.Entry(root: root, isNew: !now.isDone, message: now.text, waiting: waiting) }
            let message = comments.message(in: root)
            return message == nil && waiting.isEmpty ? nil : SharedComments.Entry(root: root, isNew: message?.isNew == true, message: message?.text ?? "", waiting: waiting)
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
        let (wanted, said) = await Looking.inBackground {
            let requests = store.takeRequests()
            guard !requests.isEmpty else { return ([String](), [(root: String, words: SharedComments.Request.Words)]()) }
            let real = Dictionary(roots.map { (PathTools.realPath($0) ?? $0, $0) }, uniquingKeysWith: { first, _ in first })
            return (Set(requests.filter { $0.answer == nil }.map(\.root)).compactMap { real[$0] },
                    requests.compactMap { request in request.answer.flatMap { words in real[request.root].map { (root: $0, words: words) } } })
        }
        for (root, words) in said {
            let wasAll = Comments.shared.of(root).isAllSaid
            Comments.shared.change(root) { $0.say(words.text, about: words.number) }
            let comments = Comments.shared.of(root)
            if !wasAll, comments.isAllSaid { NotificationCenter.default.post(name: Comments.didChange, object: nil, userInfo: ["root": root, "said": comments.lastRound.count]) }
        }
        for root in wanted where handing[root] == nil {
            guard let message = Comments.shared.of(root).message(in: root), message.isNew else { continue }
            handing[root] = (message.text, false)
            Task {
                guard let given = Comments.shared.handOver(root) else { handing[root] = nil; return }
                let project = await Looking.inBackground { ProjectInfo.detect(at: root) }
                _ = await Looking.shared.beginRound(given.comments, in: root, project)
                handing[root]?.isDone = true
                NotificationCenter.default.post(name: Comments.didChange, object: nil, userInfo: ["root": root, "read": given.comments.count])
                // The script looks ten times a second.
                try? await Task.sleep(for: .seconds(1))
                handing[root] = nil
                update()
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
