import Foundation
import Testing
@testable import FXCore

/// Whether the manual, and what the app itself says, still name the commands, buttons, settings and limits there are.
///
/// `docs/commands.txt` stands for the menus here, and `scripts/check-manual.sh` compares it with the real ones. When a test fails, mend the words.
/// Only add to a list here what needs no explaining, and say why. What no test can tell is whether a page explains its subject well: see `docs/lessons.md`.
@Suite struct ManualSyncTests {
    /// A line of `docs/commands.txt`.
    struct Command {
        /// Empty without a shortcut.
        let keys: String
        /// `Edit`, `Copy As`, `Full Path`
        let path: [String]
        /// What else the manual calls it. `*` for keys that everybody knows.
        let words: [String]
        var name: String { path.last!.replacing("…", with: "") }

        func isNamed(in text: String) -> Bool { words.contains("*") || ([name] + words).contains { text.localizedCaseInsensitiveContains($0) } }
    }

    /// Text with the place where it is, for the message.
    struct Passage { let place: String, text: String, context: String }

    // MARK: What is compared

    private static let docs = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs")
    private static func read(_ path: String) -> String { (try? String(contentsOf: docs.appending(path: path), encoding: .utf8)) ?? "" }

    private static let lines = read("commands.txt").split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.components(separatedBy: " | ") }
    static let commands: [Command] = lines.filter { $0.count > 1 && $0[0] != "gone" }.map {
        Command(keys: $0[0] == "-" ? "" : $0[0], path: $0[1].components(separatedBy: " ▸ "), words: $0.count > 2 ? $0[2].components(separatedBy: ";") : [])
    }
    static let gone = lines.filter { $0.count > 1 && $0[0] == "gone" }.map { $0[1] }

    static let manual: Manual = {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: docs.path + "/manual")) ?? []).filter { $0.hasSuffix(".md") }.sorted()
        return Manual(files: files.map { ($0, read("manual/" + $0)) } + [("features.md", read("features.md"))])
    }()

    /// Each line of the manual, without the words that are only searched. A line may leave to its topic's title what it is about.
    static let passages: [Passage] = manual.chapters.flatMap { chapter in
        ([(chapter.title, chapter.introduction)] + chapter.topics.map { ($0.title, $0.text) }).flatMap { title, text in
            text.components(separatedBy: "\n").filter { !$0.isEmpty }.map { Passage(place: "\(chapter.file), \(title)", text: $0, context: title + "\n" + $0) }
        }
    }
    static let text = passages.map(\.text).joined(separator: "\n")
    static let features = passages.filter { $0.place.hasPrefix("features.md") }

    /// What the app says, line by line. The menus are compared as they are when it runs.
    static let spoken: [Passage] = RuleTests.sources.filter { !$0.isTool && !["MainMenu", "MenuCommands", "Manual"].contains($0.name) }.flatMap { source in
        source.lines.enumerated().compactMap { number, line in
            let said = strings(in: line)
            return said.isEmpty ? nil : Passage(place: "\(source.name).swift:\(number + 1)", text: said.joined(separator: "\n"), context: code(line))
        }
    }

    private static func code(_ line: String) -> String { line.firstRange(of: /(^|\s)\/\/.*/).map { String(line[..<$0.lowerBound]) } ?? line }
    private static func strings(in line: String) -> [String] { code(line).matches(of: /"((?:[^"\\]|\\.)*)"/).map { String($0.output.1) } }

    private static func shortcuts(in text: String) -> Set<String> { Manual.shortcuts(in: text.replacing("−", with: "-")).union(text.contains(/\bF2\b/) ? ["F2"] : []) }

    /// `Copy 1 Comment` and `Copy \(count) Comments` are called Copy Comments.
    private static func plain(_ title: String) -> String {
        title.replacing(/\\\((?:[^()]|\([^()]*\))*\)|\b\d+\b/, with: "").replacing(/\s+/, with: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ….:"))
    }

    // MARK: Rules, as functions, so that they can be tried on made-up text

    static func shortcutProblems(_ passages: [Passage], _ commands: [Command]) -> [String] {
        // Not commands: a new line in a comment.
        let own: Set = ["⌥↩"]
        return passages.flatMap { passage in
            shortcuts(in: passage.text).subtracting(own).sorted().compactMap { keys -> String? in
                let meant = commands.filter { $0.keys == keys }
                if meant.isEmpty { return "\(passage.place): no command has \(keys)" }
                return meant.contains { $0.isNamed(in: passage.context) } ? nil : "\(passage.place): \(keys) is \(meant[0].name), which this doesn’t speak of: \(passage.text.prefix(90))"
            }
        }
    }

    /// `**Review Changes** (⌥⌘G)`, `⌥⌘G, **Review Changes**` and `| Review Changes | ⌥⌘G`. Here the name must be that of the shortcut, also when the line speaks of others.
    static func pairProblems(_ passages: [Passage], _ commands: [Command]) -> [String] {
        let keys = #"([⌃⌥⇧⌘]+(?:Return|[A-Z0-9.,/?+\-\[\]↑↓←→⌫↩⇥]))"#
        return Dictionary(grouping: commands.filter { !$0.keys.isEmpty }, by: \.name).sorted { $0.key < $1.key }.flatMap { name, same in
            let right = Set(same.map(\.keys)), title = NSRegularExpression.escapedPattern(for: name)
            let patterns = [#"\b\#(title)(?:\*\*)? \(\#(keys)\)"#, #"\#(keys), \*\*\#(title)\*\*"#, #"^\| \#(title) \| \#(keys)"#].compactMap { try? Regex($0) }
            return passages.flatMap { passage in
                patterns.flatMap { passage.text.matches(of: $0) }.compactMap { match -> String? in
                    guard let said = match.output[1].substring.map({ String($0).replacing("Return", with: "↩") }), !right.contains(said) else { return nil }
                    return "\(passage.place): \(name) is \(right.sorted().joined(separator: " or ")), and not \(said)"
                }
            }
        }
    }

    /// `File ▸ Open In`, wherever a menu is named.
    static func menuProblems(_ passages: [Passage], _ commands: [Command]) -> [String] {
        let menus = Set(commands.map { $0.path[0] })
        return passages.flatMap { passage in
            passage.text.matches(of: #/(\w+) ▸ /#).compactMap { match -> String? in
                guard menus.contains(String(match.output.1)) else { return nil }
                let said = passage.text[match.range.lowerBound...]
                let paths = commands.flatMap { command in (2...max(2, command.path.count)).map { command.path.prefix($0).joined(separator: " ▸ ").replacing("…", with: "") } }
                // The whole name, and no further step after it that isn't there.
                let found = paths.filter { path in
                    said.hasPrefix(path) && said.dropFirst(path.count).first?.isLetter != true && !said.dropFirst(path.count).hasPrefix(" ▸")
                }
                return found.isEmpty ? "\(passage.place): the menus have no \(said.prefix(50))" : nil
            }
        }
    }

    /// Each command in a line of features.md, with its shortcut, or with its submenu when it has none. One of two shortcuts is enough.
    static func missing(_ commands: [Command], in features: [Passage]) -> [String] {
        func isThere(_ command: Command) -> Bool {
            features.contains { line in
                command.keys.isEmpty ? line.text.localizedCaseInsensitiveContains(command.name) && (command.path.count < 3 || line.text.contains(command.path[1]))
                    : shortcuts(in: line.text).contains(command.keys) && command.isNamed(in: line.context)
            }
        }
        // Without those of each Mac or project.
        return commands.filter { command in command.path.last != "…" && !commands.contains { $0.path == command.path && isThere($0) } }.map { "features.md: nothing about \($0.path.joined(separator: " ▸ ")) \($0.keys)" }
    }

    // MARK: Shortcuts and commands

    @Test func theListIsThere() {
        #expect(Self.commands.count > 80 && Self.commands.allSatisfy { $0.path.count > 1 })
        #expect(Self.passages.count > 250 && Self.spoken.count > 300)
        #expect(Self.lines.allSatisfy { (2...3).contains($0.count) })
        let keys = Self.commands.map(\.keys).filter { !$0.isEmpty }
        #expect(Set(keys).count == keys.count, "two commands have the same shortcut")
    }

    @Test func shortcutsBelongToWhatIsSaid() {
        #expect(Self.shortcutProblems(Self.passages, Self.commands) == [])
        #expect(Self.pairProblems(Self.passages, Self.commands) == [])
    }

    /// Tips, messages and Settings name shortcuts, too.
    @Test func theAppNamesItsOwnShortcuts() {
        #expect(Self.shortcutProblems(Self.spoken, Self.commands) == [])
        #expect(Self.pairProblems(Self.spoken, Self.commands) == [])
    }

    @Test func menusAreCalledWhatTheyAre() { #expect(Self.menuProblems(Self.passages, Self.commands) == []) }

    @Test func everyCommandIsInTheManual() { #expect(Self.missing(Self.commands, in: Self.features) == []) }

    @Test func oldNamesAreGone() {
        #expect(Self.gone.flatMap { name in Self.passages.filter { $0.text.contains(name) }.map { "\($0.place) still says \(name)" } } == [])
    }

    // MARK: Buttons and settings

    /// An example, and names in macOS's settings.
    private static let notOurs: Set = ["JS +1", "Reduce Motion", "Increase contrast", "Reduce transparency"]

    /// `**Name**` is one that somebody will look for on the screen. What only matters is written `__so__`, which looks the same on the page.
    @Test func whatIsBoldIsOnTheScreen() {
        var known = Set(Self.commands.flatMap(\.path).map(Self.plain))
        for source in RuleTests.sources where !source.isTool {
            // Also `Just asking` of “Just asking, change nothing”.
            for said in source.lines.flatMap(Self.strings) { known.formUnion([Self.plain(said), Self.plain(String(said.prefix { $0 != "," }))]) }
        }
        let wrong = Self.passages.flatMap { passage in
            passage.text.matches(of: /\*\*([^*]+)\*\*/).map { String($0.output.1) }.filter { name in
                // Menus and shortcuts are looked at above.
                !name.contains(" ▸ ") && Self.shortcuts(in: name).isEmpty && !Self.notOurs.contains(name) && !known.contains(Self.plain(name))
            }.map { "\(passage.place): nothing in the app is called \($0)" }
        }
        #expect(wrong == [])
    }

    /// Names that may stand in `__what matters__`, because they are no words on a button.
    private static let known: Set = ["FXer", "Finder", "Mac", "Trash", "Command", "Control", "Option", "Shift", "Space", "Return", "Escape", "F2"]

    /// `__What matters__` must not be a way around the rule for names: a command, or a word with a capital in the middle of a sentence, belongs in `**…**`.
    static func emphasisProblems(_ passages: [Passage], _ commands: [Command]) -> [String] {
        let names = Set(commands.map(\.name))
        return passages.flatMap { passage in
            passage.text.replacing(/`[^`]*`/, with: "code").matches(of: /__(.+?)__/).flatMap { match -> [String] in
                let marked = String(match.output.1), words = marked.replacing(/\*\*[^*]+\*\*/, with: "")
                let capitals = words.matches(of: /[a-z,] ([A-Z]\w+)/).map { String($0.output.1) }.filter { !known.contains($0) }
                if names.contains(plain(marked)) || !capitals.isEmpty { return ["\(passage.place): write **\(capitals.first ?? marked)**, because it is a name on the screen: \(marked)"] }
                return marked.count > 90 ? ["\(passage.place): too much is bold to stand out: \(marked)"] : []
            }
        }
    }

    @Test func whatMattersIsNoName() { #expect(Self.emphasisProblems(Self.passages, Self.commands) == []) }

    /// Paragraphs, items of lists and cells of tables that are too long to take in at a glance.
    static func lengthProblems(_ passages: [Passage]) -> [String] {
        passages.flatMap { passage -> [String] in
            let shown = passage.text.replacing(/\]\([^)]*\)|\*\*|__|\[|`/, with: ""), isTable = shown.hasPrefix("|")
            return (isTable ? shown.split(separator: "|").map(String.init) : [shown]).filter { $0.count > (isTable ? 160 : 260) }.map {
                "\(passage.place): \($0.count) letters without a break, make a list or a second row of it: \($0.trimmingCharacters(in: .whitespaces).prefix(60))"
            }
        }
    }

    @Test func pagesCanBeScanned() { #expect(Self.lengthProblems(Self.passages) == []) }

    /// Controls that explain themselves where they are. Everything else is in the manual.
    private static let plainEnough: Set = [
        // Answers to a question that says what each does.
        "Start", "Keep Working", "Stop and Quit", "Use “fxer”", "Keep “fx”", "Leave It", "Use FXer Again", "Continue", "Open System Settings", "Open Trash in Finder", "Open in Finder", "Save", "Settled", "Delete Reply",
        // Offered in an empty folder, beside the words that say why.
        "Show Hidden Files", "Search Subfolders", "Go to Nearest Folder", "Choose Another Branch",
        // The other half of a switch that is explained, and the welcome screen's own offer.
        "Read", "Add to Sidebar",
        // A command that is explained, with small letters.
        "Review changes",
        // Words that only tell something.
        "Extracted, but some things were left out to keep your files safe", "Some items were left as they were", "Nothing there", "No matches", "Still looking", "unclear",
    ]

    @Test func everyControlIsInTheManual() throws {
        let titles = try Regex(#"(?:\b(?:Button|Toggle|Picker)\(|\b(?:withTitle|checkboxWithTitle|title): |\.set\(|\badd\()"((?:[^"\\]|\\.)*)""#), labels = /labels: \[([^\]]*)\]/
        let sources = RuleTests.sources.filter { !$0.isCore && !$0.isTool && !["MainMenu", "Settings", "Places", "ManualWindow", "OperationCenter"].contains($0.name) }
        var count = 0
        let wrong = sources.flatMap { source in
            source.lines.enumerated().flatMap { number, line -> [String] in
                let code = Self.code(line)
                // Buttons of the bars, whose words depend on what there is.
                let bars = code.contains(/\w\.set\(/) ? Self.strings(in: line) : []
                let found = Set(bars + code.matches(of: titles).compactMap { $0.output[1].substring.map(String.init) } + code.matches(of: labels).flatMap { Self.strings(in: String($0.output.1)) }).sorted()
                // “Editor  ⇧⌘E” is called Editor.
                return found.map { Self.plain($0.components(separatedBy: "  ")[0]).replacing("'", with: "’") }.filter { name in
                    guard name.contains(/\w/) else { return false }
                    count += 1
                    // The first part, as in “Just asking, change nothing”.
                    let names = [name, String(name.prefix { $0 != "," })]
                    return !Self.plainEnough.contains(name) && !names.contains { Self.has($0) }
                }.map { "\(source.name).swift:\(number + 1): the manual says nothing about \($0)" }
            }
        }
        #expect(count > 60)
        #expect(wrong == [])
    }

    /// As a whole word, and with the same capitals. “Copy Comments” may stand for “Copy 1 Comment”.
    private static func has(_ name: String) -> Bool {
        guard !name.isEmpty else { return false }
        return text.ranges(of: name).contains { range in
            let before = text[..<range.lowerBound].last, after = text[range.upperBound...]
            return before?.isLetter != true && [after.first, after.first == "s" ? after.dropFirst().first : "s"].contains { $0?.isLetter != true }
        }
    }

    /// What FXer remembers, and the words in features.md that tell of it. Nil when it is not for somebody to choose.
    private static let settings: [String: String?] = [
        "returnRenames": "| Return key", "editor": "| Editor and terminal", "terminal": "| Editor and terminal", "scenery": "| Scenery: ", "theme": "| Theme: ", "tracksAgents": "| Track changes in a project",
        "agent": "| AI agent |", "ownAgents": "| Add Your Own…", "habits": "| Recent folders", "showsHidden": "| Hidden files", "quietFolders": "Quiet Folders in Projects", "showsPreview": "| Preview beside the list",
        "style": "| List |", "iconSize": "Larger Icons", "wrapsCode": "| Long lines", "previewShare": "| Column widths", "favourites": "| Your own places", "order": "| Sort |", "session": "| Tabs and windows",
        "branchTargets": "remembers what you choose", "oldComments": nil, "reviewsFirst": "whichever you used last", "keepsOldCommand": nil, "hasWelcomed": nil, "countsAsked": "Count Them Too", "foldersRead": nil, "windowFrame": nil, "lastFolder": nil, "loginPath": nil, "knownAgentNotes": nil, "isEphemeral": nil, "macDisplay": nil, "shownScenery": nil,
    ]

    @Test func everySettingIsInTheManual() throws {
        let source = try #require(RuleTests.sources.first { $0.name == "Settings" }).lines
        let found = source.compactMap { $0.firstMatch(of: /^    static var (\w+)/).map { String($0.output.1) } }
        #expect(Set(found).subtracting(Self.settings.keys).sorted() == [], "new: say in this test where the manual tells of it")
        #expect(Set(Self.settings.keys).subtracting(found).sorted() == [], "gone: take it out of this test and out of the manual")
        for (name, words) in Self.settings { if let words { #expect(Self.features.contains { $0.text.contains(words) }, "nothing about \(name)") } }
        // What it is before anybody chose, in the code and in the table.
        for (name, first, row) in [("returnRenames", #".bool(forKey: "returnRenames")"#, "as in Finder | Opens |"), ("scenery", "?? .full", "Soft or Off | Full |"), ("tracksAgents", "?? true", "starts there | On |")] {
            #expect(source.contains { $0.contains("static var \(name):") && $0.contains(first) } && Self.text.contains(row), "\(name) begins with something else")
        }
    }

    // MARK: Limits and the command

    @Test func limitsAreTheRealOnes() {
        func row(_ start: String) -> String { Self.features.first { $0.text.hasPrefix("| \(start) |") }?.text ?? "" }
        let preview = row("Text preview"), review = row("Review Changes")
        #expect(PreviewText.limit == 1_000_000 && preview.contains("first 1 MB") && Self.text.contains("shows the first 1 MB"))
        #expect(preview.contains("\(PreviewText.colourLimit / 1000) KB") && preview.contains("\(Self.number(PreviewText.lineLimit)) letters"))
        let difference = row("Differences in a list of changes")
        #expect(Diff.limit == 2_000_000 && difference.contains("first 2 MB") && Self.text.contains("the first 2 MB of what differs"))
        #expect(difference.contains("\(Self.number(Diff.colouredLines)) lines"))
        #expect(row("⌘K").contains("\(Self.number(FileIndex.limit)) names"))
        #expect(row("Filter with subfolders").contains("\(Self.number(SubfolderSearch.limit)) results"))
        #expect(Self.features.contains { $0.text.contains("\(Self.number(KeptCopies.limit)) files in a folder") } && KeptCopies.sizeLimit == 1 << 30)
        #expect(Self.features.contains { $0.text.contains("over \(Answer.sizeLimit / 1_000_000) MB") })
        #expect(review.isEmpty == false && Self.features.contains { $0.text.contains("Files over 1 GB") })
        // Only in the source: these belong to the app, or to one line.
        func says(_ file: String, _ code: String) -> Bool { RuleTests.sources.first { $0.name == file }?.lines.contains { $0.contains(code) } == true }
        #expect(says("OperationRecord", "undo.count > 100") && row("Undo").contains("100 steps") && Self.text.contains("remembers up to 100"))
        #expect(says("BrowserModel", "prefix(5_000)") && row("Not Committed").contains("5,000 files"))
    }

    private static func number(_ value: Int) -> String { value.formatted(.number.locale(Locale(identifier: "en_US"))) }

    @Test func theCommandDoesWhatTheManualSays() throws {
        let script = try String(contentsOf: Self.docs.deletingLastPathComponent().appending(path: "scripts/fxer"), encoding: .utf8)
        // `show) [ $# -eq 1 ]` at the first question the script asks.
        let choices = try #require(script.firstMatch(of: /(?s)case "\$\{1:-\}" in(.*?)\nesac/)).output.1
        let real = Set(choices.matches(of: /(?m)^  ([a-z]+)\)/).map { String($0.output.1) })
        #expect(real.count >= 3)
        let how = try #require(Self.manual.topics.first { $0.anchor == "open-fxer-from-the-terminal" }).text
        for name in real { #expect(how.contains("| `fxer \(name)"), "the manual says nothing about fxer \(name)") }
        // A folder and a file stand for what people have.
        let said = Set(Self.text.matches(of: /`fxer ([a-z]+)(?=[ `])/).map { String($0.output.1) }).subtracting(["src"])
        #expect(said.subtracting(real) == [])
    }

    // MARK: Whether the rules see anything

    @Test func theRulesSeeWhatIsWrong() {
        let menus = [Command(keys: "⌥⌘G", path: ["Project", "Review Changes"], words: []), Command(keys: "⌘G", path: ["Project", "What Changed"], words: ["see what changed"]),
                     Command(keys: "", path: ["View", "Scenery", "Soft"], words: []), Command(keys: "⌘T", path: ["File", "New Tab"], words: ["opens a tab"])]
        func say(_ text: String) -> [Passage] { [Passage(place: "here", text: text, context: text)] }
        #expect(Self.shortcutProblems(say("⌘T opens a tab, and ⌥⌘G does Review Changes"), menus).isEmpty)
        #expect(Self.shortcutProblems(say("⌘J opens a tab"), menus).count == 1)
        // Two that changed places: each is still there, and means something else.
        #expect(Self.shortcutProblems(say("⌘T: Review Changes"), menus).count == 1)
        #expect(Self.pairProblems(say("In **Review Changes** (⌘G) or What Changed (⌥⌘G)"), menus).count == 2)
        #expect(Self.pairProblems(say("⌘G, **Review Changes**") + say("| Review Changes | ⌘G. All"), menus).count == 2)
        #expect(Self.pairProblems(say("**Review Changes** (⌥⌘G), **What Changed** (⌘G) and ⌘G, **What Changed**"), menus).isEmpty)
        #expect(Self.menuProblems(say("**View ▸ Scenery**, View ▸ Scenery ▸ Soft and Settings ▸ Connect"), menus).isEmpty)
        #expect(Self.menuProblems(say("**View ▸ Sky**") + say("View ▸ Scenery ▸ Loud") + say("Project ▸ Review Changesets"), menus).count == 3)
        #expect(Self.missing(menus, in: say("| Review Changes | ⌥⌘G") + say("| What Changed | ⌘G") + say("⌘T opens a tab") + say("Scenery: Soft")).isEmpty)
        #expect(Self.missing(menus, in: say("| Review Changes | ⌘G") + say("| What Changed | ⌥⌘G") + say("New Tab") + say("Soft")).count == 4)
        #expect(Self.plain(#"Check \(asked.formatted()) Answers"#) == "Check Answers" && Self.plain("Copy 1 Comment") == "Copy Comment")
        #expect(Self.emphasisProblems(say("__Press ⌘T__ in __the Finder__. __Not wanted?__ Take **New Tab**, and __only **New Tab** does it__. `a__b__c`"), menus).isEmpty)
        #expect(Self.emphasisProblems(say("__New Tab__") + say("__click New Tabs__") + say("__\(String(repeating: "long ", count: 20))__"), menus).count == 3)
        #expect(Self.lengthProblems(say(String(repeating: "word ", count: 50)) + say("| a | " + String(repeating: "word ", count: 25) + "|")).isEmpty)
        #expect(Self.lengthProblems(say(String(repeating: "word ", count: 60)) + say("| a | " + String(repeating: "word ", count: 40) + "|")).count == 2)
        #expect(!Self.has("Xylophone") && !Self.has("rev") && Self.has("Keep All"))
    }
}
