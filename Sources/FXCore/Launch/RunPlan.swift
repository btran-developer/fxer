import Foundation

/// How a terminal is given a command.
///
/// The command is written into a small script, every word quoted for the shell. The terminal gets nothing but
/// the script's own path, which FXer chose, so no name from a project ever passes through a terminal's own parsing.
public enum RunPlan: Sendable, Equatable {
    /// Terminals that run a `.command` file they are asked to open.
    case openScript
    /// Terminals that take a program after their options.
    case run(tool: String, before: [String])
    /// No dependable way. Open the folder and copy the command.
    case copyInstead

    /// Only for shells whose quoting is known here.
    public static func shell(_ path: String?) -> String? {
        ["/bin/zsh", "/bin/bash"].first { $0 == path }
    }

    /// Interactive and login, like a terminal's own, so that tools set up in the shell's files are found.
    /// Ends in an ordinary prompt in the project.
    public static func script(for command: RunCommand, shell: String) -> String? {
        guard command.isSafe, !command.folder.contains("\0") else { return nil }
        return """
        #!\(shell) -li
        rm -f -- "$0"; rmdir -- "${0%/*}"
        cd -- \(PathFormats.quote(command.folder)) || exit 1
        printf '\\n\\033[1m%s\\033[0m\\n\\n' \(PathFormats.quote("$ " + command.line))
        \(command.line)
        exec \(shell) -l

        """
    }

    /// In a folder only this user can open.
    public static func write(_ script: String, in temporary: String = NSTemporaryDirectory()) throws -> String {
        let folder = Disk.join(temporary, "fxer-run-" + UUID().uuidString)
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let path = folder + "/run.command"
        guard FileManager.default.createFile(atPath: path, contents: Data(script.utf8), attributes: [.posixPermissions: 0o700]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return path
    }
}

extension KnownApp {
    public var runPlan: RunPlan {
        switch id {
        case "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty": return .openScript
        case "net.kovidgoyal.kitty": return .run(tool: "Contents/MacOS/kitty", before: [])
        case "com.github.wez.wezterm": return .run(tool: "Contents/MacOS/wezterm", before: ["start", "--"])
        case "org.alacritty": return .run(tool: "Contents/MacOS/alacritty", before: ["-e"])
        default: return .copyInstead
        }
    }
}
