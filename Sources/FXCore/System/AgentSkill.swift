import CryptoKit
import Foundation

/// Tells a person's agents about FXer: a skill in their own home folder, so that it works in every project and is part of none.
///
/// Only one file, and only when somebody asks for it. Whatever else has its name is left alone.
public struct AgentSkill: Sendable {
    public enum State: Equatable, Sendable {
        case missing
        case installed([String])
        /// From another version of FXer, or not yet where all agents look.
        case incomplete
        /// Something of that name that FXer didn't write, or that was changed since.
        case taken(String)
    }

    public static let name = "fxer"

    /// Where agents look for a person's own skills, by their documentation in December 2026. Claude Code reads only the first.
    /// Codex, Cursor, Grok Build, Gemini and GitHub Copilot read the second. Amp and OpenCode read both, and take two of one name for one.
    static let claude = ".claude/skills", others = ".agents/skills"

    private let home: String
    public init(home: String = NSHomeDirectory()) { self.home = home }

    private func folder(_ place: String) -> String { Disk.join(home, place + "/" + Self.name) }

    /// For the agents that are here, or that left a folder.
    private func wanted(_ agents: [Agent]) -> [String] {
        let isClaude = { (agent: Agent) in agent.command == "claude" }
        var places: [String] = []
        if agents.contains(where: isClaude) || PathTools.isFolder(Disk.join(home, ".claude")) { places.append(Self.claude) }
        if agents.contains(where: { !isClaude($0) }) || PathTools.isFolder(Disk.join(home, ".agents")) || places.isEmpty { places.append(Self.others) }
        return places.map(folder)
    }

    // MARK: What is there

    private enum Found { case nothing, current, older, foreign }

    private func look(_ folder: String) -> Found {
        guard let stamp = Stamp(folder) else { return .nothing }
        guard stamp.isFolder else { return .foreign }
        let file = folder + "/SKILL.md"
        guard let there = Stamp(file) else { return (try? Disk.children(of: folder))?.isEmpty == true ? .nothing : .foreign }
        guard there.type == S_IFREG, there.size < 100_000, let data = FileManager.default.contents(atPath: file) else { return .foreign }
        let text = String(decoding: data, as: UTF8.self)
        return text == Self.text ? .current : Self.isUntouched(text) ? .older : .foreign
    }

    /// Blocking.
    public func state(for agents: [Agent]) -> State {
        let folders = wanted(agents), found = folders.map(look)
        if let index = found.firstIndex(of: .foreign) { return .taken(folders[index]) }
        if found.allSatisfy({ $0 == .current }) { return .installed(folders) }
        return found.allSatisfy { $0 == .nothing } ? .missing : .incomplete
    }

    // MARK: Changing it

    /// Blocking. Returns what went wrong. Never over something else.
    public func install(for agents: [Agent]) -> String? { install(for: agents) { try $0.write(contentsOf: Data(Self.text.utf8)) } }

    func install(for agents: [Agent], write: (FileHandle) throws -> Void) -> String? {
        var problems: [String] = []
        for folder in wanted(agents) {
            let file = folder + "/SKILL.md"
            switch look(folder) {
            case .current: continue
            case .foreign: problems.append("Something else is at \(PathFormats.tilde(folder, home: home)), and was left alone.")
            case .older: if !Disk.writeOwn(Data(Self.text.utf8), to: file) { problems.append("\(PathFormats.tilde(file, home: home)) could not be written.") }
            case .nothing:
                let new = sequence(first: folder) { PathTools.parent(of: $0) }.prefix { !Disk.exists($0) }
                try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                // Fails when something has that name by now.
                let made = open(file, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o644)
                guard made >= 0 else { problems.append("\(PathFormats.tilde(file, home: home)) could not be written: \(String(cString: strerror(errno)))."); continue }
                do { try write(FileHandle(fileDescriptor: made, closeOnDealloc: true)) } catch {
                    // Half of it would later count as somebody else's. Folders go only when they are new and empty.
                    unlink(file)
                    for folder in new { rmdir(folder) }
                    problems.append("\(PathFormats.tilde(file, home: home)) could not be written. There may not be enough space on the disk.")
                }
            }
        }
        return problems.isEmpty ? nil : problems.joined(separator: " ")
    }

    /// Blocking. Takes away what FXer wrote, as long as nobody changed it, and the folder only when nothing else is in it.
    public func uninstall() -> String? {
        var problems: [String] = []
        for folder in [Self.claude, Self.others].map(folder) {
            switch look(folder) {
            case .nothing: continue
            case .foreign: problems.append("\(PathFormats.tilde(folder, home: home)) was changed since, so it was left alone.")
            case .current, .older:
                if unlink(folder + "/SKILL.md") != 0 { problems.append("\(PathFormats.tilde(folder, home: home)) could not be removed.") } else { rmdir(folder) }
            }
        }
        return problems.isEmpty ? nil : problems.joined(separator: " ")
    }

    // MARK: The text

    /// The last line holds a checksum of all others. So a later FXer knows its own file, and one that somebody changed.
    static let text = signed("""
        ---
        name: fxer
        description: Works with FXer, the file manager on this Mac. Use it when the user mentions files they selected ("the selected files", "what I selected", "this picture in FXer"), says that they commented on changes ("go through my comments", "my FXer comments"), wants a file or folder shown or opened in FXer, or asks how something in FXer works, what FXer can do or why it does something.
        ---

        # FXer

        The user looks at files in FXer, a file manager. The command `fxer` connects you with it.

        - `fxer selection` prints the full path of each file or folder that is selected in FXer, one on each line. Run it when the user refers to a selection, and then work with those files. Don't ask for paths first.
        - `fxer show <path>` brings a file or folder up in FXer, in front of the user's other windows. Use it when the user asks to see something, or to hand over a finished report or picture. Not for every file you change.
        - `fxer review` prints the comments that the user wrote on your changes, for the project of the current folder. Run it when the user mentions their comments, unless they pasted them already, and before you change anything. Work through them by number. Where one is only a question, answer it and change nothing for it. A comment can be a conversation: then it says what the two of you said before, maybe in an earlier session. Read all of it, and act on the newest reply. If they were written on another branch than the one that is checked out, ask before you change anything. At the end, answer each comment in a line of its own that begins with its number, file, line and a few words of it, such as `2. src/tide.ts, line 14 (“round it up”): rounds up now`, so that the user can tell which answer belongs to which comment. Whether it is settled is up to the user. If you lose track of them, run it again.
        - `fxer answer <number> '<words>'` shows one of these answers in FXer, right with the comment, such as `fxer answer 2 'Rounds up now.'`. Run it in the project for each comment that you got from `fxer review` or as a message from FXer, when you are done with all of them. One or two sentences: what you did, or why not. For a question, the answer itself. For a conversation, answer the newest reply. It shows **bold**, `code`, lists and fenced code blocks, and up to 2,000 characters. Add a few lines of code only where they help; larger code belongs in the file, and a long explanation in your answer to the user. Keep the words in single quotes. When they have quotes themselves or more than one line, pipe them in: `fxer answer 2 <<'END'`, then the answer, then a line with only `END`. It settles nothing. If it fails, your answers to the user are enough.
        - `fxer manual` looks things up in FXer's own manual, for the version on this Mac. Run it whenever the user asks how to do something in FXer, whether FXer can do it, or why it behaves as it does, and don't answer from memory or from how Finder works. `fxer manual <words>` prints the pages about something, such as `fxer manual rename`. `fxer manual` alone lists all pages. Answer the question in a few sentences, with the shortcut or menu as the manual writes it, and name the page. If the manual doesn't say, tell the user so and don't guess. What FXer can't do is on the pages "What FXer can't do yet" and "Known limits".

        If the command says that nothing is selected, that there are no comments or that FXer is not open, tell the user so. The manual can be read while FXer is closed, too. If the command is not found, ask the user to click Connect in FXer's settings.

        """)

    static func signed(_ text: String) -> String { text + mark(text) }

    private static func mark(_ text: String) -> String {
        "<!-- Written by FXer, which updates and removes it. \(SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()) -->\n"
    }

    private static func isUntouched(_ text: String) -> Bool {
        guard let start = text.range(of: "<!-- Written by FXer", options: .backwards)?.lowerBound else { return false }
        return text[start...] == mark(String(text[..<start]))
    }
}
