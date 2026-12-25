#if DEBUG || FXER_TOOLS
import AppKit
import FXCore

/// Whether the manual still describes this app. Compares it with the menu bar, where every action is.
enum ManualCheck {
    /// Work as the text says, and are not in a menu, or are there twice.
    private static let elsewhere: Set<String> = ["⌘↓"]
    /// AppKit's own, which need no explaining.
    private static let usual: Set<String> = [
        "About FXer", "Hide FXer", "Hide Others", "Show All", "Quit FXer", "Minimize", "Zoom", "Select All",
    ]

    static func problems(in manual: Manual) -> [String] {
        guard !manual.topics.isEmpty else { return ["the manual is empty"] }
        let commands = MenuCommands.all(), keys = Set(commands.map(\.keys))
        var problems: [String] = []
        for chapter in manual.chapters {
            for (title, text) in [("introduction", chapter.introduction)] + chapter.topics.map({ ($0.title, $0.text) }) {
                for wrong in Manual.shortcuts(in: text).subtracting(keys).subtracting(elsewhere).sorted() {
                    problems.append("\(chapter.file), \(title): no command has \(wrong)")
                }
            }
        }
        guard let list = manual.chapters.first(where: { $0.file == "features.md" }) else { return problems + ["features.md is missing"] }
        let text = ([list.introduction] + list.topics.map(\.text)).joined(separator: "\n"), named = Manual.shortcuts(in: text)
        for command in commands where !usual.contains(command.title) {
            // Folders, apps and a project's commands are not features by themselves.
            if command.menu == "Go", command.keys.isEmpty { continue }
            if ["Open In: ", "Run: "].contains(where: command.title.hasPrefix) { continue }
            let title = (command.title.split(separator: ": ").last.map(String.init) ?? command.title).replacing("…", with: "")
            if command.keys.isEmpty ? !text.localizedCaseInsensitiveContains(title) : !named.contains(command.keys) && !text.contains(command.keys) {
                problems.append("features.md: nothing about \(command.title) \(command.keys)")
            }
        }
        return problems
    }

    static func report() async -> Bool {
        let manual = await ManualLibrary.loading.value, problems = problems(in: manual)
        problems.forEach { print("FAIL  \($0)") }
        print("\(manual.topics.count) topics in \(manual.chapters.count) chapters, \(problems.count) problems")
        return problems.isEmpty
    }
}
#endif
