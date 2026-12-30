import Foundation

/// What is selected in FXer, in a file that `fxer selection` reads. A file, because agents that may not talk to other
/// apps can still read one. It is there only while FXer is open.
///
/// Four lines come first: the format, FXer's process, this start of the Mac, and the folder on show, which is empty without a window. Then a line
/// for each selected item.
public struct SharedSelection: Sendable {
    public struct Content: Equatable, Sendable {
        /// Nil without a window.
        public let folder: String?
        public let paths: [String]

        public init(folder: String?, paths: [String]) {
            self.folder = folder
            self.paths = paths
        }
    }

    static let format = "fxer selection 1"
    public let path: String

    /// - Parameter folder: FXer's own in Application Support. The script knows it, too.
    public init(in folder: String) { path = Disk.join(folder, "selection") }

    /// Blocking.
    public func write(_ content: Content, process: Int32 = getpid(), session: String = UndoStore.bootSession) {
        let lines = [Self.format, String(process), session, content.folder.map(Self.line) ?? ""] + content.paths.map(Self.line)
        Disk.writeOwn(Data((lines.joined(separator: "\n") + "\n").utf8), to: path)
    }

    /// Blocking.
    public func remove() { unlink(path) }

    /// The path as it is. Only one with a line break or another control character is quoted, so that no name can pass for two.
    static func line(_ path: String) -> String {
        path.unicodeScalars.contains { $0.value < 32 || (127..<160).contains($0.value) || $0.value == 0x2028 || $0.value == 0x2029 } ? PathFormats.quote(path) : path
    }
}

/// What an agent has to know about FXer, for its instruction file. FXer never writes there itself.
public enum AgentNote {
    public static let text = """
        ## FXer

        I use FXer, a file manager, on this Mac.

        - When I mention what I selected, or my selection in FXer, run `fxer selection`. It prints the full path of each selected file or folder, one on each line.
        - To show me a file or folder, for example a report you wrote, run `fxer show <path>`. It opens in FXer, in front of my other windows, so use it when I ask to see something or when you are done.
        - When I say that I commented on your changes, run `fxer review` in the project, before you change anything. It prints my comments with their numbers. Tell me at the end what you did for each, and run `fxer answer <number> '<what you did>'` for each, in a sentence or two, which shows it with my comment. Where a comment has a conversation, answer my newest reply.

        """
}
