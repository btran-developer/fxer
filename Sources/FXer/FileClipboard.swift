import AppKit

/// Copied and cut files, on the standard pasteboard so that Finder takes part.
///
/// The pasteboard has no idea of "cut". FXer remembers it, for as long as the
/// pasteboard still holds what FXer put there.
final class FileClipboard {
    static let shared = FileClipboard()
    static let didChange = Notification.Name("FileClipboard.didChange")

    /// The self-test swaps in its own, to leave the user's clipboard alone.
    var pasteboard = NSPasteboard.general

    private var cutPaths: Set<String> = []
    private var cutCount = -1

    var isCut: Bool { !cutPaths.isEmpty && pasteboard.changeCount == cutCount }

    func isCut(_ path: String) -> Bool { !cutPaths.isEmpty && cutPaths.contains(path) && isCut }

    var paths: [String] {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map { $0.standardizedPath }
    }

    var hasFiles: Bool { pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) }

    func put(_ paths: [String], cut: Bool) {
        pasteboard.clearContents()
        pasteboard.writeObjects(paths.map { URL(filePath: $0) as NSURL })
        cutPaths = cut ? Set(paths) : []
        cutCount = pasteboard.changeCount
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func put(text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// After the files moved, or on Escape. The paths are of no use to anyone now.
    func endCut() {
        guard !cutPaths.isEmpty else { return }
        if isCut { pasteboard.clearContents() }
        cutPaths = []
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}

extension URL {
    /// Without a trailing slash, and with Finder's `file:///.file/id=` references resolved.
    var standardizedPath: String {
        let path = ((self as NSURL).filePathURL ?? self).path(percentEncoded: false)
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
