import AppKit
import FXCore

/// What happens while files are held over a folder, in the list or in the sidebar.
final class DropHandler {
    /// Called when files were held over a folder for a while.
    var onSpring: ((String) -> Void)?

    private var disks: [String: Int32] = [:]
    private var spring: (path: String, task: Task<Void, Never>)?

    func validate(_ info: any NSDraggingInfo, onto folder: String, springs: Bool) -> NSDragOperation {
        guard let action = action(info, onto: folder) else { end(); return [] }
        if springs, !TrashPlace.contains(folder) { startSpring(folder) } else { end() }
        return action == .move ? .move : .copy
    }

    func accept(_ info: any NSDraggingInfo, onto folder: String) -> Request? {
        end()
        guard let action = action(info, onto: folder) else { return nil }
        let paths = Self.paths(in: info)
        disks = [:]
        return action == .move ? .move(paths, to: folder) : .copy(paths, to: folder)
    }

    func end() {
        spring?.task.cancel()
        spring = nil
    }

    private static func paths(in info: any NSDraggingInfo) -> [String] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return (urls ?? []).map(\.standardizedPath)
    }

    private func action(_ info: any NSDraggingInfo, onto folder: String) -> DropRule.Action? {
        let paths = Self.paths(in: info), mask = info.draggingSourceOperationMask
        let canMove = mask.contains(.move) || (mask.contains(.generic) && !mask.contains(.copy))
        // Trashing is the only thing the Trash is for, from whatever disk, and what is in there already stays.
        if TrashPlace.contains(folder) { return folder == TrashPlace.path && canMove && !paths.isEmpty && !paths.contains(where: TrashPlace.contains) ? .move : nil }
        let target = disk(of: folder), sources = paths.map(disk(of:))
        let isKnown = target != nil && !sources.contains(nil)
        return DropRule.action(
            for: paths, onto: folder, canCopy: mask.contains(.copy),
            canMove: canMove,
            sameDisk: isKnown ? sources.allSatisfy { $0 == target } : nil
        )
    }

    /// Nil at first: the answer is fetched off the main thread and is there for the next mouse move.
    private func disk(of path: String) -> Int32? {
        if let known = disks[path] { return known }
        Task {
            let found = await Task.detached { PathTools.disk(of: path) }.value
            if let found { disks[path] = found }
        }
        return nil
    }

    private func startSpring(_ path: String) {
        guard spring?.path != path else { return }
        spring?.task.cancel()
        spring = (path, Task {
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled else { return }
            spring = nil
            onSpring?(path)
        })
    }
}
