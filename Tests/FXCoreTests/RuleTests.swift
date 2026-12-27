import Foundation
import Testing

/// The rules of CLAUDE.md that can be read off the source. They hold for code nobody has written yet, which no test of behaviour can.
///
/// When one fails: use what the rule points to. Only widen a list here when the new place is really meant to have that power, and say why in the commit.
@Suite struct RuleTests {
    struct Source {
        let name: String, isCore: Bool, lines: [String]
        /// Checks of the app itself, which are not in a release.
        var isTool: Bool { ["SelfTest", "SelfTestNewer", "ToolbarCheck", "SettingsCheck", "ThemeCheck", "DevTools", "EdgeCheck", "SkyCheck", "ManualCheck", "SelfTestLooks", "SelfTestHeader", "SelfTestFolded", "ClickCheck"].contains(name) }
    }

    static let sources: [Source] = {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Sources")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return files.filter { $0.pathExtension == "swift" }.sorted { $0.path < $1.path }.compactMap { file in
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            return Source(name: file.deletingPathExtension().lastPathComponent, isCore: file.pathComponents.contains("FXCore"), lines: text.components(separatedBy: "\n"))
        }
    }()

    /// Lines with `pattern` outside the files that may have it. Comments don't count.
    static func breaches(_ pattern: String, in sources: [Source], allowed: Set<String> = []) throws -> [String] {
        let regex = try Regex(pattern)
        return sources.filter { !allowed.contains($0.name) }.flatMap { source in
            source.lines.enumerated().compactMap { number, line in
                let code = line.firstRange(of: /(^|\s)\/\/.*/).map { String(line[..<$0.lowerBound]) } ?? line
                return code.contains(regex) ? "\(source.name).swift:\(number + 1): \(line.trimmingCharacters(in: .whitespaces))" : nil
            }
        }
    }

    private var app: [Source] { Self.sources.filter { !$0.isCore && !$0.isTool } }
    private var core: [Source] { Self.sources.filter(\.isCore) }
    private var shipped: [Source] { app + core }

    @Test func theSourceIsFound() {
        #expect(core.count > 40)
        #expect(app.count > 40)
    }

    @Test func theCheckItselfSeesABreach() throws {
        let made = Source(name: "Made", isCore: true, lines: ["import AppKit", "// import AppKit", "let a = 1 // import AppKit", "let link = \"https://a.b\"; unlink(x)"])
        #expect(try Self.breaches(#"import AppKit"#, in: [made]).count == 1)
        #expect(try Self.breaches(#"\bunlink\("#, in: [made]).count == 1)
        #expect(try Self.breaches(#"\bunlink\("#, in: [made], allowed: ["Made"]).isEmpty)
    }

    /// What is in the core can be tested without a window.
    @Test func theCoreKnowsNoUserInterface() throws {
        #expect(try Self.breaches(#"^\s*(@\w+ )?import (AppKit|SwiftUI|Cocoa|Quartz|Combine)\b"#, in: core) == [])
        #expect(try Self.breaches(#"static (let|var) shared\b"#, in: core) == [])
    }

    /// Losing a file is the worst that FXer could do, so few places are able to.
    @Test func onlyAFewPlacesCanDelete() throws {
        #expect(try Self.breaches(#"\b(removeItem|replaceItem|replaceItemAt|moveItem|removefile|renameat)\("#, in: shipped) == [])
        // Its requests, in the folder that it has open.
        #expect(try Self.breaches(#"\bunlinkat\("#, in: shipped, allowed: ["SharedComments"]) == [])
        #expect(try Self.breaches(#"(^|[^.\w])(unlink|rmdir)\(|Darwin\.remove\("#, in: shipped,
                                  allowed: ["Disk", "TreeCopy", "FileOperations", "UndoStore", "SharedSelection", "SharedComments", "ShellCommand", "AgentSkill"]) == [])
        #expect(try Self.breaches(#"Darwin\.rename\(|\brename(x_np)?\([^)]*RENAME"#, in: shipped, allowed: ["Disk"]) == [])
        #expect(try Self.breaches(#"\btrashItem\("#, in: shipped, allowed: ["Trash"]) == [])
    }

    /// Three of them at once are hard on the hand. A person said so of two that were.
    @Test func noShortcutTakesThreeModifiers() throws {
        #expect(try Self.breaches(#"(\.(command|control|option|shift)\b[, ]*){3}"#, in: shipped.filter { $0.name == "MainMenu" }) == [])
    }

    /// Looking at a folder must never run anything in it.
    @Test func onlyAFewPlacesStartPrograms() throws {
        #expect(try Self.breaches(#"\bProcess\(\)|\bposix_spawnp?\(|\bpopen\(|(^|[^.\w])system\([^n]"#, in: shipped, allowed: ["Git", "ToolRun", "LoginPath", "ShellCommand", "Launcher"]) == [])
        #expect(try Self.breaches(#"NSAppleScript|osascript"#, in: shipped, allowed: ["EmptyTrash"]) == [])
    }

    @Test func nothingUsesTheNetwork() throws {
        #expect(try Self.breaches(#"URLSession|NWConnection|import Network\b|CFSocket"#, in: shipped) == [])
        // The one exception, which somebody can switch off: the weekly look for a new version.
        #expect(try Self.breaches(#"\bimport Sparkle\b|\bSPU\w+"#, in: shipped, allowed: ["Updates"]) == [])
    }

    @Test func settingsHaveOnePlace() throws {
        #expect(try Self.breaches(#"UserDefaults\.standard"#, in: shipped, allowed: ["Settings", "QuietScrollView"]) == [])
        #expect(try Self.breaches(#"NSFileViewer""#, in: shipped, allowed: ["FileViewerSetting"]) == [])
    }

    @Test func coloursAndFontsLiveInTheTheme() throws {
        #expect(try Self.breaches(#"NSColor\((red|srgbRed|white|calibrated|device|display|hue)|Color\(red:|[sS]ystemFont\(|\.system\(size:"#, in: app, allowed: ["Theme"]) == [])
    }

    /// AppKit takes a click on these only where it would draw its own box and title. One that draws itself needs a cell of its own, as `ThemeButton` has.
    @Test func noPictureIsAPlainRadioButton() throws {
        #expect(try Self.breaches(#"setButtonType\(\.(radio|switch)\)"#, in: app, allowed: ["ThemePicker"]) == [])
        #expect(try Self.sources.first { $0.name == "ThemePicker" }?.lines.contains { try $0.contains(Regex("override class var cellClass")) } == true)
    }

    @Test func nothingMayCrashOnPurpose() throws {
        #expect(try Self.breaches(#"\btry!"#, in: shipped) == [])
        let made = #"init\?\(coder: NSCoder\)"#
        #expect(try Self.breaches(#"\bfatalError\("#, in: shipped).filter { try !$0.contains(Regex(made)) } == [])
    }

    /// The window and the app know everybody. Whoever else names them ties two parts together, so these lists should only get shorter.
    @Test func fewKnowTheWindowAndTheApp() throws {
        #expect(try Self.breaches(#"\bAppDelegate\.shared\b"#, in: shipped, allowed: ["AppDelegate", "BrowserWindowController"]) == [])
        // Pieces of the window itself: extensions of it, one for each topic.
        let pieces: Set = ["BrowserWindowController", "Reviewing", "Answers", "CopyingAs", "OpeningElsewhere", "GoingToWorktrees"]
        #expect(try Self.breaches(#"\bBrowserWindowController\b"#, in: shipped, allowed: pieces.union(["AppDelegate", "FileListViewController", "MainMenu", "MenuCommands"])) == [])
        #expect(try Self.breaches(#"\bFileListViewController\b"#, in: shipped, allowed: ["FileListViewController", "BrowserWindowController"]) == [])
        // The state of a tab works without any view.
        #expect(try Self.breaches(#"\bimport (AppKit|SwiftUI)\b"#, in: shipped.filter { $0.name == "BrowserModel" }) == [])
    }

    /// Long files are where unrelated things get tangled. The two that are long already may not grow further: take something out first.
    @Test func filesStayShort() {
        let most = ["BrowserWindowController": 810, "FileListViewController": 1150]
        let long = shipped.filter { $0.lines.count > most[$0.name, default: 700] }
        #expect(long.map { "\($0.name).swift: \($0.lines.count) lines" } == [])
    }
}
