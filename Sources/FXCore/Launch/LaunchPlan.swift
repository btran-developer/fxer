/// How to start another app with files. Decided here, without starting anything, so that it can be tested.
public enum LaunchPlan: Sendable, Equatable {
    /// As if the items were dropped on the app's icon.
    case open(paths: [String], app: String)
    /// A program inside the app, with its arguments one by one. No shell reads them.
    case run(executable: String, arguments: [String])
}

public struct KnownApp: Sendable, Equatable {
    public enum Role: Sendable { case editor, terminal }

    /// How an app is told about a line, or a terminal about its folder.
    enum Style: Sendable, Equatable {
        case plain
        /// `code --goto file:12:5`
        case goto(tool: String)
        /// `zed file:12:5`
        case suffix(tool: String)
        /// `idea --line 12 --column 5 file`
        case jetBrains
        /// `xed --line 12 file`
        case xcode
        /// `kitty --directory folder`
        case folderOption(tool: String, before: [String])
    }

    public let id: String
    public let name: String
    public let role: Role
    let style: Style

    /// Best first: the first one installed is the default until another is chosen.
    public static let all: [KnownApp] = {
        let code = Style.goto(tool: "Contents/Resources/app/bin/code")
        func jetBrains(_ id: String, _ name: String) -> KnownApp { KnownApp(id: "com.jetbrains." + id, name: name, role: .editor, style: .jetBrains) }
        return [
            KnownApp(id: "dev.zed.Zed", name: "Zed", role: .editor, style: .suffix(tool: "Contents/MacOS/cli")),
            KnownApp(id: "com.todesktop.230313mzl4w4u92", name: "Cursor", role: .editor, style: .goto(tool: "Contents/Resources/app/bin/cursor")),
            KnownApp(id: "com.microsoft.VSCode", name: "Visual Studio Code", role: .editor, style: code),
            KnownApp(id: "com.microsoft.VSCodeInsiders", name: "VS Code Insiders", role: .editor, style: code),
            KnownApp(id: "com.vscodium", name: "VSCodium", role: .editor, style: .goto(tool: "Contents/Resources/app/bin/codium")),
            KnownApp(id: "com.exafunction.windsurf", name: "Windsurf", role: .editor, style: .goto(tool: "Contents/Resources/app/bin/windsurf")),
            KnownApp(id: "com.sublimetext.4", name: "Sublime Text", role: .editor, style: .suffix(tool: "Contents/SharedSupport/bin/subl")),
            jetBrains("intellij", "IntelliJ IDEA"), jetBrains("intellij.ce", "IntelliJ IDEA CE"), jetBrains("WebStorm", "WebStorm"),
            jetBrains("pycharm", "PyCharm"), jetBrains("pycharm.ce", "PyCharm CE"), jetBrains("goland", "GoLand"),
            jetBrains("rustrover", "RustRover"), jetBrains("CLion", "CLion"), jetBrains("PhpStorm", "PhpStorm"),
            jetBrains("rubymine", "RubyMine"), jetBrains("rider", "Rider"),
            KnownApp(id: "com.google.android.studio", name: "Android Studio", role: .editor, style: .jetBrains),
            KnownApp(id: "com.apple.dt.Xcode", name: "Xcode", role: .editor, style: .xcode),
            KnownApp(id: "com.panic.Nova", name: "Nova", role: .editor, style: .plain),
            KnownApp(id: "com.barebones.bbedit", name: "BBEdit", role: .editor, style: .plain),
            KnownApp(id: "com.macromates.TextMate", name: "TextMate", role: .editor, style: .plain),
            KnownApp(id: "com.apple.TextEdit", name: "TextEdit", role: .editor, style: .plain),
            KnownApp(id: "com.mitchellh.ghostty", name: "Ghostty", role: .terminal, style: .plain),
            KnownApp(id: "com.googlecode.iterm2", name: "iTerm", role: .terminal, style: .plain),
            KnownApp(id: "dev.warp.Warp-Stable", name: "Warp", role: .terminal, style: .plain),
            KnownApp(id: "net.kovidgoyal.kitty", name: "kitty", role: .terminal, style: .folderOption(tool: "Contents/MacOS/kitty", before: ["--directory"])),
            KnownApp(id: "com.github.wez.wezterm", name: "WezTerm", role: .terminal, style: .folderOption(tool: "Contents/MacOS/wezterm", before: ["start", "--cwd"])),
            KnownApp(id: "org.alacritty", name: "Alacritty", role: .terminal, style: .folderOption(tool: "Contents/MacOS/alacritty", before: ["--working-directory"])),
            KnownApp(id: "com.apple.Terminal", name: "Terminal", role: .terminal, style: .plain),
        ]
    }()

    public var opensAtLine: Bool {
        switch style {
        case .plain, .folderOption: false
        default: true
        }
    }

    /// - Parameters:
    ///   - app: where the app is installed.
    ///   - mainExecutable: the app's own program, which JetBrains apps take their arguments through.
    public func plan(for locations: [FileLocation], app: String, mainExecutable: String?) -> LaunchPlan {
        let paths = locations.map(\.path), simple = LaunchPlan.open(paths: paths, app: app)
        if case .folderOption(let tool, let before) = style, let folder = paths.first {
            return .run(executable: app + "/" + tool, arguments: before + [folder])
        }
        // Without a line, opening the ordinary way is the most dependable.
        guard locations.count == 1, let line = locations[0].line else { return simple }
        let path = paths[0], column = locations[0].column
        let suffixed = path + ":\(line)" + (column.map { ":\($0)" } ?? "")
        return switch style {
        case .plain, .folderOption: simple
        case .goto(let tool): .run(executable: app + "/" + tool, arguments: ["--goto", suffixed])
        case .suffix(let tool): .run(executable: app + "/" + tool, arguments: [suffixed])
        case .jetBrains:
            mainExecutable.map { .run(executable: $0, arguments: ["--line", "\(line)"] + (column.map { ["--column", "\($0)"] } ?? []) + [path]) } ?? simple
        case .xcode: .run(executable: "/usr/bin/xed", arguments: ["--line", "\(line)", path])
        }
    }
}
