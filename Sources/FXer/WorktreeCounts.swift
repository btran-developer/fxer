import Foundation
import FXCore

/// How many changes there are in each worktree that is on show. Each count is a run of git over a whole checkout, so only a few run at a time.
final class WorktreeCounts {
    /// Another one in tests, as a slow disk would answer.
    static var load: @Sendable (String) -> GitStatus? = { GitStatus.load($0) }
    static let atOnce = 3

    var onCount: ((String, String) -> Void)?
    private(set) var known: [String: String] = [:]
    private var waiting: [String] = [], running: Set<String> = []
    private var isStopped = false

    /// These next, before what was asked for earlier and is out of sight by now.
    func want(_ paths: [String]) {
        guard !isStopped else { return }
        waiting = paths.filter { known[$0] == nil && !running.contains($0) }
        startNext()
    }

    func stop() {
        isStopped = true
        waiting = []
    }

    private func startNext() {
        while !isStopped, running.count < Self.atOnce, !waiting.isEmpty {
            let path = waiting.removeFirst(), load = Self.load
            running.insert(path)
            Task {
                let status = await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: load(path)) } }
                running.remove(path)
                guard !isStopped else { return }
                let text = Self.summary(of: status)
                known[path] = text
                onCount?(path, text)
                startNext()
            }
        }
    }

    static func summary(of status: GitStatus?) -> String {
        guard let status else { return "no answer" }
        let conflicts = Set(status.changes.lazy.filter { $0.kind == .conflicted }.map(\.path)).count
        if conflicts > 0 { return conflicts == 1 ? "1 conflict" : "\(conflicts.formatted()) conflicts" }
        if status.changeCount == 0 { return status.unsureCount > 0 ? "\(status.unsureCount.formatted()) unclear" : "clean" }
        return status.changeCount == 1 ? "1 change" : "\(status.changeCount.formatted()) changes"
    }
}

extension Worktree {
    /// All there is to say about it, for whoever points at it.
    func explained(_ used: Date?) -> String {
        [SmallFile.displayable(branch.map { "Branch " + $0 } ?? checkedOut) + (isMain ? ", the main folder" : ""), path, used.map { "Used " + $0.formatted(.relative(presentation: .named)) }].compactMap(\.self).joined(separator: "\n")
    }
}
