import AppKit
import FXCore

/// Everything that decides how FXer looks and moves: colours, type, sizes, icons and timing.
/// A new look replaces what is in here, and no other file. Names say what a thing is for, not what it looks like.
enum Theme {
    // MARK: Colours

    /// One for light and one for dark mode. Text colours need 4.5 to 1 on `page`; the self-test measures it.
    static func colour(_ light: UInt32, _ dark: UInt32) -> NSColor {
        func make(_ hex: UInt32) -> NSColor {
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? make(dark) : make(light) }
    }

    static let text = NSColor.labelColor
    static let secondary = NSColor.secondaryLabelColor
    static let tertiary = NSColor.tertiaryLabelColor
    /// Buttons, and whatever is chosen.
    static let accent = NSColor.controlAccentColor
    /// On a selected row.
    static let onAccent = NSColor.alternateSelectedControlTextColor
    /// Behind lists and text.
    static let page = NSColor.textBackgroundColor
    /// Behind what floats above them.
    static let panel = NSColor.controlBackgroundColor
    /// Behind the palette. The label colour is a little transparent, and the list must not shine through.
    static let palette = NSColor(name: nil) { look in
        var made = NSColor.controlBackgroundColor
        look.performAsCurrentDrawingAppearance { made = NSColor.controlBackgroundColor.blended(withFraction: 0.04, of: .labelColor)?.withAlphaComponent(1) ?? made }
        return made
    }
    static let line = NSColor.separatorColor
    static let wash = NSColor.quaternarySystemFill
    /// Behind keys in the manual.
    static let keyBox = NSColor.labelColor.withAlphaComponent(0.08)

    // For git, stacks and code.
    static let orange = colour(0xA85500, 0xF0A35E)
    static let green = colour(0x1E7A34, 0x6CCB7F)
    static let teal = colour(0x0B6E7F, 0x62C3D3)
    static let blue = colour(0x2459B8, 0x82AEF5)
    static let red = colour(0xBC2424, 0xF58787)
    static let purple = colour(0x7A3DB8, 0xC59CF2)
    static let pink = colour(0xA32C6B, 0xF08FBE)

    static func colour(of kind: ChangeKind) -> NSColor {
        switch kind {
        case .modified: orange
        case .added: green
        case .untracked: teal
        case .renamed: blue
        case .deleted, .conflicted: red
        case .unsure: secondary
        }
    }

    static func colour(of family: Stack.Family) -> NSColor {
        switch family {
        case .swift, .java: orange
        case .rust, .ruby: red
        case .go, .docker: teal
        case .node: green
        case .python: blue
        case .dotnet: purple
        case .make, .just: secondary
        }
    }

    static func colour(of kind: Highlighter.Kind) -> NSColor {
        switch kind {
        case .comment: secondary
        case .string: green
        case .keyword: pink
        case .number: orange
        case .type: teal
        case .key: blue
        case .sign: purple
        }
    }

    // MARK: Type

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }
    /// Digits of one width, for numbers that change or stand below each other.
    static func digits(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }
    static func code(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }

    // MARK: Sizes

    static let rowHeight: CGFloat = 26
    static let rowIcon: CGFloat = 18
    /// Between an icon and its name.
    static let rowGap: CGFloat = 7
    static let columnWidths: ClosedRange<CGFloat> = 150...340
    /// Where the columns view always keeps its preview open.
    static let roomForPreview: CGFloat = 700
    /// How far content fades at an edge with more behind it.
    static let fade: CGFloat = 22
    static let buttonCorner: CGFloat = 6
    static let pillCorner: CGFloat = 4

    /// Lines of the manual get no longer than this, because long ones are hard to read.
    static let readingWidth: CGFloat = 620

    // MARK: Movement

    static let glide = 0.19
    static let pop = 0.32
    static let textFade = 0.15

    // MARK: Icons, by the names of SF Symbols

    nonisolated enum Icon {
        static let back = "chevron.left"
        static let forward = "chevron.right"
        static let up = "arrow.up"
        static let unfolded = "chevron.down"
        static let internalDisk = "internaldrive"
        static let allClean = "checkmark.seal"
        static let applications = "square.grid.2x2"
        static let branch = "arrow.triangle.branch"
        static let clean = "checkmark"
        static let columns = "rectangle.split.3x1"
        static let command = "command"
        static let desktop = "menubar.dock.rectangle"
        static let development = "hammer"
        static let document = "doc"
        static let folder = "folder"
        static let cut = "scissors"
        static let wrap = "arrow.turn.down.left"
        static let menu = "chevron.down"
        static let worktree = "square.on.square"
        static let tab = "macwindow"
        static let dot = "circle.fill"
        static let downloads = "arrow.down.circle"
        static let empty = "leaf"
        static let externalDisk = "externaldrive"
        static let filter = "line.3.horizontal.decrease"
        static let hidden = "eye.slash"
        static let home = "house"
        static let inCloud = "icloud.and.arrow.down"
        static let link = "link"
        static let list = "list.bullet"
        static let locked = "lock"
        static let manual = "book"
        static let missingFolder = "questionmark.folder"
        static let moved = "arrow.right.doc.on.clipboard"
        static let next = "chevron.right"
        static let preview = "sidebar.trailing"
        static let problem = "exclamationmark.triangle"
        static let quiet = "moon.zzz"
        static let recent = "clock"
        static let run = "play.fill"
        static let sameContent = "lock.doc"
        static let search = "magnifyingglass"
        static let special = "gearshape"
        static let stop = "xmark.circle.fill"
        static let trash = "trash"
        static let unclear = "questionmark"
        static let unknown = "questionmark.circle"
    }
}
