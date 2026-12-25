/// The signs macOS writes shortcuts with, in words. ⌃ and ⇧ are easily taken for each other.
public enum KeySigns {
    public static let modifiers: [(sign: Character, name: String)] = [("⌃", "Control"), ("⌥", "Option"), ("⇧", "Shift"), ("⌘", "Command")]
    private static let keys: [String: String] = [
        "↑": "Up Arrow", "↓": "Down Arrow", "←": "Left Arrow", "→": "Right Arrow", "⌫": "Delete", "⇥": "Tab", "↩": "Return", "esc": "Escape",
        " ": "Space", ".": "Period", ",": "Comma", "/": "Slash", "\\": "Backslash", "-": "Minus", "=": "Equals", "+": "Plus", "[": "Left Bracket", "]": "Right Bracket",
        "`": "Backquote", "'": "Apostrophe", ";": "Semicolon",
    ]

    /// `⇧⌘F` as `Shift-Command-F`.
    public static func words(_ shortcut: String) -> String {
        var rest = Substring(shortcut), words: [String] = []
        if rest.hasPrefix("fn "), rest.count > 3 { words.append("Fn"); rest = rest.dropFirst(3) }
        while rest.count > 1, let name = modifiers.first(where: { $0.sign == rest.first })?.name { words.append(name); rest = rest.dropFirst() }
        return (words + [keys[String(rest)] ?? String(rest)]).joined(separator: "-")
    }
}
