#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// FXer as an agent meets it, for `scenarios/`: made-up comments wait for a real agent, and `scripts/fxer review` hands them over by the same code as on any day.
/// No window is made, nothing is read from or written to the preferences, and only the file that `fxer review` looks for is in the debug build's own folder.
///
///     FXer --stage-review comments.json --folder /a/project --data /an/empty/folder
///
/// It gives the project what FXer tells agents, prints "ready", and stays until it is told to quit. Whoever puts a file called `ask` into the data folder gets
/// `state.json` there: what became of each comment, by the rows that Check the Answers would show. There is no way to settle, keep or discard anything.
enum ReviewStage {
    private struct Wanted: Decodable {
        let file: String
        /// The first of the lines, word for word, so that a comment can't end up on another one when the sample changes. Without it, the comment is about the whole file.
        let line: String?
        let lines: Int?
        let text: String
        let isQuestion: Bool?
        /// What an agent said about it earlier, and what the person replied. The agent that comes now knows of that only from FXer.
        let said: String?, reply: String?
    }

    private struct State: Encodable {
        struct Comment: Encodable {
            let file: String, place: String, text: String, isQuestion: Bool
            /// Its number in the message that the agent got, and nil when FXer never learned that somebody read it.
            let number: Int?
            let became: String
            /// What the agent told FXer about it.
            let said: String?
            /// What was said before that, by both.
            let earlier: [String]
        }
        struct Other: Encodable { let file: String, change: String }
        /// Whether FXer can tell what changed at all.
        let isTracked: Bool
        let comments: [Comment]
        /// What changed without a comment.
        let others: [Other]
    }

    static func run(_ comments: String, in folder: String, data: String) async -> Never {
        let own = Bundle.main.bundleIdentifier ?? ""
        guard own.hasSuffix(".debug") else { fail("--stage-review is for a debug build, which shares nothing with the FXer in daily use") }
        guard let root = PathTools.realPath(folder), let data = PathTools.realPath(data) else { fail("no such folder") }
        if let other = running() { fail("a debug copy is open already, as process \(other)") }
        NSApp.setActivationPolicy(.prohibited)
        Settings.tracksAgents = true
        addComments(comments, in: root)
        tellAgents(in: root)

        await Looking.shared.open(KeptFolders(in: data))
        // Its place is in the shared file, so the script finds this one as it would find the usual one. A sandbox can be told to allow it.
        CommentSharing.shared.store = SharedComments(in: SystemSetup.support, requests: data + "/requests")
        CommentSharing.shared.begin()
        signal(SIGTERM, SIG_IGN)
        let ending = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        ending.setEventHandler { MainActor.assumeIsolated { CommentSharing.shared.end(); exit(0) } }
        ending.resume()

        let ask = data + "/ask", files = FileManager.default
        while !files.fileExists(atPath: SystemSetup.support + "/comments") || !files.fileExists(atPath: data + "/requests") { try? await Task.sleep(for: .milliseconds(50)) }
        print("ready")
        while true {
            try? await Task.sleep(for: .milliseconds(200))
            guard files.fileExists(atPath: ask) else { continue }
            let now = await state(of: root), encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            do {
                try encoder.encode(now).write(to: URL(filePath: data + "/state.json"), options: .atomic)
                try files.removeItem(atPath: ask)
            } catch { fail("\(error)") }
        }
    }

    /// The process of a debug copy that has its comments in the shared file now.
    private static func running() -> pid_t? {
        guard let text = try? String(contentsOfFile: SystemSetup.support + "/comments", encoding: .utf8) else { return nil }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.count > 2, lines[2] == UndoStore.bootSession, let process = pid_t(lines[1]), kill(process, 0) == 0 else { return nil }
        return process
    }

    private static func addComments(_ list: String, in root: String) {
        guard let data = FileManager.default.contents(atPath: list), let wanted = try? JSONDecoder().decode([Wanted].self, from: data), !wanted.isEmpty else { fail("no comments in \(list)") }
        for one in wanted {
            guard let text = try? String(contentsOfFile: root + "/" + one.file, encoding: .utf8) else { fail("no file \(one.file)") }
            let new: ReviewComment?
            if let line = one.line {
                let all = ReviewComment.Line.all(in: text), places = all.indices.filter { all[$0].text == line }
                guard places.count == 1 else { fail("\(places.count) lines in \(one.file) say: \(line)") }
                new = ReviewComment(path: one.file, lines: Array(all[places[0]...].prefix(one.lines ?? 1)), text: one.text, isQuestion: one.isQuestion == true)
            } else { new = ReviewComment(path: one.file, text: one.text, isQuestion: one.isQuestion == true) }
            guard let new else { fail("an empty comment on \(one.file)") }
            Comments.shared.change(root) { comments in
                comments.add(new)
                guard let said = one.said, let reply = one.reply else { return }
                // These come first in the list, so that nothing else is handed over with them.
                guard comments.open.count == 1, comments.handOver() != nil, let number = comments.all.last?.number else { fail("the comments with a reply come first") }
                comments.say(said, about: number)
                comments.reply(to: new.id, reply)
            }
        }
    }

    /// The same words that Connect puts into the home folder, here in the project alone. They name this copy's own command: the one on the PATH may lead to the FXer in daily use.
    private static func tellAgents(in root: String) {
        let claude = Agent.known.filter { $0.command == "claude" }
        if let problem = AgentSkill(home: root).install(for: claude) { fail(problem) }
        let file = root + "/.claude/skills/" + AgentSkill.name + "/SKILL.md", command = PathFormats.quote((Bundle.main.resourcePath ?? "") + "/fxer")
        guard let text = try? String(contentsOfFile: file, encoding: .utf8), text.contains("`fxer review`") else { fail("the skill doesn’t name fxer review") }
        do { try text.replacing("`fxer", with: "`" + command).write(toFile: file, atomically: true, encoding: .utf8) } catch { fail("\(error)") }
    }

    private static func state(of root: String) async -> State {
        let kept = Looking.shared.folder(around: root)
        // Marks nothing. It looks at the files once more, and only then answers.
        _ = await kept?.markSeen([])
        let look = kept?.look, all = Comments.shared.of(root)
        let (rows, others) = await Looking.inBackground {
            let rows = Answer.rows(all.all, look, in: root)
            return (rows, Answer.others(look, besides: rows))
        }
        return State(
            isTracked: look?.round != nil,
            comments: rows.compactMap(\.answer).map { answer in
                let comment = answer.comment
                return .init(file: comment.path, place: comment.placeName, text: comment.text, isQuestion: comment.isQuestion, number: comment.given?.number, became: "\(answer.state)", said: comment.said, earlier: (comment.talk ?? []).dropLast(comment.said == nil ? 0 : 1).map(\.text))
            },
            others: others.map { .init(file: $0.path, change: $0.kind.letter) })
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write(Data("FXer: \(message)\n".utf8))
        exit(1)
    }
}
#endif
