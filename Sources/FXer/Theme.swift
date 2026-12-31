import AppKit
import FXCore
import SwiftUI
import Synchronization

/// Tells SwiftUI that another theme was chosen: whatever asks for its colour here is drawn again.
@Observable final class Look {
    static let shared = Look()
    fileprivate(set) var theme = WindowTheme.rain
}

/// Everything that decides how FXer looks and moves: colours, type, sizes, icons and timing.
/// A new look replaces what is in here, and the shapes in `Artwork`. Names say what a thing is for, not what it looks like.
enum Theme {
    // MARK: Colours

    /// One for light and one for dark mode. Text colours need 4.5 to 1 on what is behind them; the self-test measures it.
    /// Those that belong to the chosen theme have a pair for each, below.
    static func colour(_ light: UInt32, _ dark: UInt32) -> NSColor {
        // Asked for with every text that is drawn, so both are made once and the usual names are known without a search.
        adapting(plain(light), plain(dark))
    }

    private static func plain(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }

    private static func adapting(_ light: NSColor, _ dark: NSColor) -> NSColor { NSColor(name: nil) { isDark($0) ? dark : light } }

    private nonisolated static func isDark(_ appearance: NSAppearance) -> Bool {
        switch appearance.name {
        case .aqua: false
        case .darkAqua: true
        default: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        }
    }

    // MARK: The chosen theme

    /// Read as colours are drawn, on whatever thread AppKit does that.
    private nonisolated final class Chosen: Sendable {
        private let value = Atomic(0)
        var index: Int { value.load(ordering: .relaxed) }
        func set(_ index: Int) { value.store(index, ordering: .relaxed) }
    }

    private nonisolated static let chosenTheme = Chosen()
    /// Each theme's own version of a colour, by the one that follows the choice. That one is kept with them, so that its address is never used again.
    private static var versions: [ObjectIdentifier: (following: NSColor, each: [NSColor])] = [:]

    /// One pair for each theme. It is the same colour object all the time and asks for the theme as it is drawn, like light and dark:
    /// whoever holds it only has to draw again, which `Repainting` sees to.
    static func colour(_ light: UInt32, _ dark: UInt32, dusk: (UInt32, UInt32), door: (UInt32, UInt32)) -> NSColor {
        themed([(plain(light), plain(dark)), (plain(dusk.0), plain(dusk.1)), (plain(door.0), plain(door.1))])
    }

    /// - Parameter pairs: in the order of `WindowTheme.allCases`.
    private static func themed(_ pairs: [(light: NSColor, dark: NSColor)]) -> NSColor {
        let light = pairs.map(\.light), dark = pairs.map(\.dark), chosen = chosenTheme
        let made = NSColor(name: nil) { (isDark($0) ? dark : light)[chosen.index] }
        versions[ObjectIdentifier(made)] = (made, pairs.map { adapting($0.light, $0.dark) })
        return made
    }

    static func isThemed(_ colour: NSColor) -> Bool { versions[ObjectIdentifier(colour)] != nil }

    /// As it is in one theme, whichever is chosen: for the small pictures in Settings.
    static func colour(_ colour: NSColor, in theme: WindowTheme) -> NSColor { versions[ObjectIdentifier(colour)]?.each[index(of: theme)] ?? colour }

    /// For SwiftUI, which draws again only what is no longer equal. So this is another colour in each theme, and a view that asks for one follows the choice by itself.
    static func paint(_ colour: NSColor) -> Color { Color(nsColor: Self.colour(colour, in: Look.shared.theme)) }

    private static func index(of theme: WindowTheme) -> Int { WindowTheme.allCases.firstIndex(of: theme) ?? 0 }

    /// Before there is a window. Afterwards `Repainting` changes it.
    static func use(_ theme: WindowTheme) {
        chosenTheme.set(index(of: theme))
        if Look.shared.theme != theme { Look.shared.theme = theme }
    }

    // MARK: Colours by what they are for

    static let text = colour(0x16293A, 0xE8F1F7, dusk: (0x2A2140, 0xF0EAF8), door: (0x14302F, 0xE8F3F3))
    static let secondary = colour(0x50677A, 0x9DB3C3, dusk: (0x655A7C, 0xB3A6C8), door: (0x4B6763, 0x9FB8BE))
    /// For what matters least, still easy to read.
    static let tertiary = colour(0x5E7586, 0x8AA1B2, dusk: (0x70668A, 0xA093B6), door: (0x587570, 0x8CA6AD))
    /// Buttons, and whatever is chosen.
    static let accent = colour(0x1F6DB2, 0x236CA7, dusk: (0x6A4FB0, 0x7257B8), door: (0x15726F, 0x1F7480))
    /// On a selected row, and what stands back on it.
    static let onAccent = NSColor.white
    static let onAccentSecondary = colour(0xE3F0FB, 0xEBF5FD, dusk: (0xEEE8FA, 0xF1ECFC), door: (0xE2F4F0, 0xE6F6F6))
    /// A selected row while the keyboard is elsewhere.
    static let chosen = colour(0xD6E3ED, 0x22394C, dusk: (0xE7DFF3, 0x33284C), door: (0xD3E6DF, 0x1F3B47))
    /// Behind lists and text: the sheet in front of the sky.
    static let page = colour(0xFBFDFE, 0x0F1B27, dusk: (0xFDFBFE, 0x171226), door: (0xFBFDFB, 0x0F1A26))
    /// Behind what floats above them.
    static let panel = colour(0xF7FBFD, 0x13222F, dusk: (0xFAF7FD, 0x1C162E), door: (0xF7FBF8, 0x13212E))
    static let palette = panel
    static let line = colour(0xDBE7EF, 0x22384A, dusk: (0xE6DEF0, 0x35294C), door: (0xD8E8E1, 0x21384A))
    static let shadow = themed(([0x12304A, 0x2B2350, 0x0F3A40] as [UInt32]).map { (plain($0, 0.22), plain(0x000000, 0.45)) })
    static let wash = colour(0xEAF3FA, 0x172838, dusk: (0xF2ECFA, 0x231B38), door: (0xE9F5F0, 0x172A36))
    /// Behind code in a text.
    static let code = colour(0xEDF4F9, 0x1A2C3C, dusk: (0xF4EFFA, 0x251D3A), door: (0xEBF5F1, 0x192C39))
    /// Arrows, borders and other lines that mean something.
    static let accentLine = colour(0x1F6DB2, 0x8ECBEE, dusk: (0x6A4FB0, 0xC3B2F5), door: (0x15726F, 0x9ADFDC))
    /// The warm one, for Run and the sun.
    static let warm = colour(0xA65C00, 0xFFC766)
    /// Drops of rain, and what is in their place in another theme.
    static let mark = colour(0x2F7CBA, 0x8ECBEE, dusk: (0xC0385C, 0xFF8FA8), door: (0x8A6100, 0xF2C46A))
    static let added = colour(0xE2F3E8, 0x143229)
    static let removed = colour(0xFBE6E6, 0x3A1F28)
    /// Numbers in a menu, which AppKit draws on its own background and turns light on the chosen row.
    static let menuDetail = NSColor.secondaryLabelColor
    /// How much of its own colour is behind a badge's text.
    static let badge = 0.15
    static let badgeOnAccent = NSColor.black.withAlphaComponent(0.2)
    /// Behind a word of warning in `orange`.
    static let notice = colour(0xFCF0DE, 0x33291E)

    /// `secondary`, for SwiftUI.
    static var quiet: Color { paint(secondary) }

    // On the sky.
    static let onSky = colour(0x12304A, 0xEAF4FB, dusk: (0x2B2350, 0xF6F0FC), door: (0x0F3A40, 0xECF3FB))
    static let onSkySecondary = colour(0x1D3C56, 0xD6E4ED, dusk: (0x3A3162, 0xE2D8EE), door: (0x1C474C, 0xD3E0EA))
    /// Between the steps in the header.
    static let onSkyLine = colour(0x4F6D85, 0x8FA6B6, dusk: (0x5F5588, 0xAC9DC4), door: (0x43696E, 0x93A9B8))
    /// Behind a chosen place.
    static let onSkyPill = NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .white.withAlphaComponent(0.1) : .white.withAlphaComponent(0.5) }
    /// In place of the sky, with the scenery off.
    static let plainSky = colour(0xE3EEF6, 0x1A2D3D, dusk: (0xECE5F5, 0x2A2140), door: (0xE0F0EA, 0x172E38))

    /// A folder: its back, its front and the light on it.
    static let folder = (
        back: colour(0x3D86C2, 0x2F6F9F, dusk: (0x7A66BC, 0x5E4A9C), door: (0x2F8F8B, 0x2B7C88)),
        front: colour(0x5BA3DC, 0x4A93C9, dusk: (0x9A86D8, 0x8570C8), door: (0x57B5AC, 0x45A3AB)),
        light: colour(0xA6D5F5, 0x8ECBEE, dusk: (0xD8CCF6, 0xC3B2F5), door: (0xB2E6DA, 0x9ADFDC))
    )
    /// The same in a chosen row, where blue on blue would be lost.
    static let chosenFolder = (
        back: colour(0x9CD0F2, 0x9CD0F2, dusk: (0xC9B8F2, 0xC9B8F2), door: (0x9FDCD2, 0x9FDCD2)),
        front: colour(0xD5ECFB, 0xD5ECFB, dusk: (0xEDE6FC, 0xEDE6FC), door: (0xDDF5EF, 0xDDF5EF)),
        light: colour(0xFFFFFF, 0xFFFFFF)
    )

    /// The cloud in empty folders, on the sheet and not on the sky. From its deepest shade to its brightest light.
    /// The other themes use the clouds of their own clear sky, as `design/more-themes/paint.py` has them.
    static let messageCloud = [
        colour(0x6F9CC4, 0x2B4A60, dusk: (0x9A86C4, 0x2E1F4E), door: (0x7FB4BE, 0x1E2A58)),
        colour(0xA3C2DC, 0x3F667D, dusk: (0xC9A6D0, 0x4E336C), door: (0xB4D8D6, 0x2F437A)),
        colour(0xDCEAF5, 0x5B8BA3, dusk: (0xF0C4CF, 0x80507E), door: (0xE2F0E4, 0x4A689A)),
        colour(0xF3F8FC, 0x8DB9CC, dusk: (0xFFFAF0, 0xBC7688), door: (0xFFFFFF, 0x82A2C2)),
    ]
    static let messageRay = colour(0xFFF0BF, 0x24394A, dusk: (0xFFE6C4, 0x3A2A4E), door: (0xFFF0BF, 0x24394A))

    /// One kind of weather, by day or by night.
    struct Sky {
        /// At the top, at 55 % and at the bottom.
        var stops: [NSColor]
        /// From the deepest shade to the brightest light.
        var cloud: [NSColor]
        var ray = NSColor.clear
        var sun: NSColor?
        var streak = NSColor.clear
        /// Light text is needed on it, also by day.
        var isDark = false
    }

    static func sky(_ weather: Weather, night: Bool, in theme: WindowTheme) -> Sky { theme == .rain ? sky(weather, night: night) : scene(theme, weather, night: night) }

    /// The sky behind the pictures of `Resources/Scenes`, which have their colours already.
    private static func scene(_ theme: WindowTheme, _ weather: Weather, night: Bool) -> Sky {
        let stops: [UInt32] = switch (theme, weather, night) {
        case (.dusk, .clear, false): [0x93ABE6, 0xE3C4E4, 0xFFDDBB]
        case (.dusk, .rain, false): [0xA9B2E2, 0xE8CADD, 0xFBDCC6]
        case (.dusk, .storm, false): [0x46324F, 0x63405A, 0x834C55]
        case (.dusk, .still, false): [0xB4C0E8, 0xEAD6E8, 0xFBE8D8]
        case (.dusk, .clear, true): [0x17123A, 0x3A2560, 0x74406A]
        case (.dusk, .rain, true): [0x1C1638, 0x3E2A5C, 0x6C4168]
        case (.dusk, .storm, true): [0x150C20, 0x301A33, 0x562A3C]
        case (.dusk, .still, true): [0x1B173A, 0x372A5A, 0x5E4270]
        case (_, .clear, false): [0x76C3DA, 0xC4E8E2, 0xFFF1C6]
        case (_, .rain, false): [0x8CC7D8, 0xCBE8E0, 0xFBEECB]
        case (_, .storm, false): [0x34484F, 0x465A5C, 0x5C625C]
        case (_, .still, false): [0xA6D6E2, 0xD6EEE8, 0xF8F4DC]
        case (_, .clear, true): [0x11143C, 0x26357A, 0x3B6C8C]
        case (_, .rain, true): [0x13173C, 0x283872, 0x3C6684]
        case (_, .storm, true): [0x0D1420, 0x1E2836, 0x43303A]
        case (_, .still, true): [0x141A3C, 0x29396C, 0x3A6078]
        }
        return Sky(stops: stops.map { colour($0, $0) }, cloud: [], isDark: night || weather == .storm)
    }

    private static func sky(_ weather: Weather, night: Bool) -> Sky {
        func all(_ hexes: UInt32...) -> [NSColor] { hexes.map { colour($0, $0) } }
        switch (weather, night) {
        case (.clear, false):
            return Sky(stops: all(0x62AAE4, 0xA9D6F4, 0xFDF3D6), cloud: all(0x82B2D8, 0xB5D3EA, 0xE6F1F8, 0xFFF9E8, 0xFFFFFF), ray: colour(0xFFF6D2, 0).withAlphaComponent(0.45), sun: colour(0xFFF3BF, 0))
        case (.rain, false):
            return Sky(stops: all(0x86B7DF, 0xB9DBEF, 0xF6F2E2), cloud: all(0x6F9CC4, 0xA3C2DC, 0xDCE8F2, 0xFFFAEE, 0xFFFFFF), ray: colour(0xFFF6D2, 0).withAlphaComponent(0.45), streak: .white.withAlphaComponent(0.7))
        case (.storm, false):
            // Darker than in the design, where the sidebar could not be read.
            return Sky(stops: all(0x3C5269, 0x486079, 0x506980), cloud: all(0x2C3E51, 0x41576C, 0x5A7288, 0x7F97AB, 0x9DB2C3), streak: .white.withAlphaComponent(0.55), isDark: true)
        case (.still, false):
            return Sky(stops: all(0x9CC6E6, 0xCFE6F3, 0xEEF4F2), cloud: all(0x8FB6D4, 0xBAD4E7, 0xE4EFF6, 0xFFFBF1, 0xFFFFFF))
        case (.clear, true):
            return Sky(stops: all(0x0C1A29, 0x163248, 0x2F6076), cloud: all(0x143044, 0x21465C, 0x34637B, 0x5F90A8, 0x9CC6D6), ray: colour(0, 0xB9E2F7).withAlphaComponent(0.1), sun: colour(0, 0xE6F1F8), isDark: true)
        case (.rain, true):
            return Sky(stops: all(0x0C1A29, 0x163248, 0x2F6076), cloud: all(0x143044, 0x21465C, 0x34637B, 0x5F90A8, 0x8DB9CC), ray: colour(0, 0xB9E2F7).withAlphaComponent(0.1), streak: colour(0, 0xA9D3EA).withAlphaComponent(0.7), isDark: true)
        case (.storm, true):
            return Sky(stops: all(0x0A1119, 0x172431, 0x2E4150), cloud: all(0x121D28, 0x1D2C39, 0x2C3F4E, 0x435A6C, 0x5C7486), streak: colour(0, 0xA9C3D6).withAlphaComponent(0.6), isDark: true)
        case (.still, true):
            return Sky(stops: all(0x0E1D2D, 0x19364C, 0x30596D), cloud: all(0x143044, 0x21465C, 0x34637B, 0x5486A0, 0x7FAEC2), isDark: true)
        }
    }

    static func skyAfterRain(night: Bool) -> Sky {
        var made = sky(.rain, night: night)
        made.ray = sky(.clear, night: night).ray
        return made
    }

    // For git, stacks and code.
    static let orange = colour(0x9A4D00, 0xF0A35E)
    static let green = colour(0x1C7230, 0x6CCB7F)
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

    /// What something on the disk is, in the storage view: the same in all themes. Never the only sign, because each has its name beside it.
    static func colour(of kind: StorageKind) -> NSColor { kindColours[kind.rawValue] }
    private static let kindColours = StorageKind.allCases.map { kind in
        switch kind {
        case .photosAndVideos: colour(0x2F7FD6, 0x4A93E0)
        case .madeByTools: colour(0xE8892B, 0xD97B22)
        case .apps: colour(0x00A58E, 0x0FA08A)
        case .virtualMachines: colour(0x8A5BD0, 0x9A78E6)
        case .documents: colour(0xE0699A, 0xD9588C)
        case .code: colour(0x6B8F1F, 0x7D9C2C)
        case .macOS: colour(0x71879A, 0x7D95A8)
        case .everythingElse: colour(0xA3B4C1, 0x566C7E)
        case .notLookedInto: colour(0x9FB2C0, 0x4B6377)
        }
    }
    /// Behind the stripes of Not looked into.
    static let betweenStripes = colour(0xE4ECF2, 0x1C2F3F)
    /// How much is left of the other parts of the bar, with a kind chosen.
    static let unchosenKind = 0.34

    // MARK: Type

    static func font(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .systemFont(ofSize: size, weight: weight) }
    /// Digits of one width, for numbers that change or stand below each other.
    static func digits(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }
    static func code(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont { .monospacedSystemFont(ofSize: size, weight: weight) }

    /// Titles: of the window, of messages in empty folders. The system's rounded font where ours is missing.
    static func title(_ size: CGFloat) -> NSFont {
        if hasTitleFont, let font = NSFont(name: titleFont, size: size) { return font }
        let system = NSFont.systemFont(ofSize: size, weight: .bold)
        return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }

    /// Beside a title and quieter, by its weight: by day a paler colour can't be read on the sky.
    static func besideTitle(_ size: CGFloat) -> NSFont {
        let system = NSFont.systemFont(ofSize: size, weight: .regular)
        return system.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? system
    }

    private static let titleFont = "ZenMaruGothic-Bold"
    /// Known to this app only, and not installed on the Mac.
    static let hasTitleFont: Bool = {
        guard let file = Bundle.main.url(forResource: titleFont, withExtension: "ttf", subdirectory: "Fonts") else { return false }
        return CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
    }()

    // MARK: Sizes

    /// The sheet that holds everything but the sidebar and the toolbar.
    static let sheetCorner: CGFloat = 14
    static let sheetMargin: CGFloat = 8
    /// Each of the four for the view, so that the mark is the same on all: the four are as wide as macOS's own control for them would be.
    static let viewButton: CGFloat = 40
    /// What the search button and the space before it take from the folder's name in the toolbar, and how long that has to stay.
    static let searchRoom: CGFloat = 53, shortestName: CGFloat = 120
    /// On the chosen one, as macOS marks a part of its own control for a choice.
    static let viewMarkSize = NSSize(width: 34, height: 28)
    static let viewMark = NSColor.quaternaryLabelColor
    static let rowCorner: CGFloat = 7
    static let rowInset: CGFloat = 6
    static let buttonHeight: CGFloat = 24
    /// Of one that is a word in a line of small text.
    static let lineButtonHeight: CGFloat = 18

    static let rowHeight: CGFloat = 26
    static let rowIcon: CGFloat = 18
    /// In the list of what is in an archive.
    static let archiveRow: CGFloat = 22
    /// Between an icon and its name.
    static let rowGap: CGFloat = 7
    static let columnWidths: ClosedRange<CGFloat> = 150...340
    /// Where the columns view always keeps its preview open.
    static let roomForPreview: CGFloat = 700
    /// How far content fades at an edge with more behind it.
    static let fade: CGFloat = 22
    /// The arrows beside changed lines: from the edge, and the room that lines leave for them.
    static let arrowMargin: CGFloat = 8, arrowRoom: CGFloat = 26
    /// A bar below or above something that says what just happened there.
    static let noticeBar: CGFloat = 38
    /// How far into the window its edges can be taken to resize it.
    static let edgeGrip: CGFloat = 5
    static let cornerGrip: CGFloat = 16
    static let edgeGripOverScroller: CGFloat = 3
    /// How far AppKit's own zone reaches outside the window.
    static let edgeGripOutside: CGFloat = 3
    /// How far to each side of its line a divider can be taken: nine points in all, as between columns and in the toolbar.
    static let dividerGrip: CGFloat = 4
    /// Between the longest name in a menu and the numbers at its right edge.
    static let menuGap: CGFloat = 28
    /// In the header: at both ends of what the pointer lights up, on both sides of a slash, and before the sign for the menu.
    static let headerEnd: CGFloat = 9, headerGap: CGFloat = 7, headerSign: CGFloat = 6
    static let dividerGripOverScroller: CGFloat = 2
    /// How far around the border of a column's title AppKit shows its arrows at most.
    static let titleBorderReach: CGFloat = 5
    static let infoWidth: CGFloat = 310
    /// In the storage view: a row, the colour before a kind, and the bars above and in the rows.
    static let storageRow: CGFloat = 29, swatch: CGFloat = 11, storageBar: CGFloat = 22, storageRowBar: CGFloat = 8
    static let tileCorner: CGFloat = 10
    static let buttonCorner: CGFloat = 6
    static let pillCorner: CGFloat = 4

    /// Lines of the manual get no longer than this, because long ones are hard to read.
    static let readingWidth: CGFloat = 620

    // MARK: Movement

    static let glide = 0.19
    static let pop = 0.32
    static let textFade = 0.15
    /// From one kind of weather to another.
    static let weatherFade = 1.0
    /// How long Return in ⌘K waits for the names of files, the first time.
    static let patience = Duration.milliseconds(1500)
    /// How often to look whether the pointer has left a window's edge, while it shows arrows.
    static let pointerCheck = Duration.milliseconds(40)
    /// And how many times to look afterwards whether they are really gone: about half a second.
    static let pointerChecksAfter = 12
    /// Before `fxer selection` hears of another selection, so that a held arrow key is one change.
    static let selectionPause = Duration.milliseconds(120)

    // MARK: Scenery

    /// How much of the artwork shows with the scenery set to Soft, and in a window that isn't in use.
    static let soft: Float = 0.4
    static let inactive: Float = 0.7
    /// Between text and the clouds that make way for it.
    static let cloudGap: CGFloat = 14

    // MARK: Icons, by the names of SF Symbols

    nonisolated enum Icon {
        static let back = "chevron.left"
        static let forward = "chevron.right"
        static let up = "arrow.up"
        static let sidebar = "sidebar.leading"
        static let unfolded = "chevron.down"
        static let internalDisk = "internaldrive"
        static let allClean = "sun.max"
        static let applications = "square.grid.2x2"
        static let branch = "arrow.triangle.branch"
        static let merge = "arrow.triangle.merge"
        static let fetch = "arrow.clockwise"
        static let remove = "trash"
        static let clear = "sun.max.fill"
        static let rain = "cloud.rain.fill"
        static let storm = "cloud.bolt.fill"
        static let drop = "drop.fill"
        static let comment = "text.bubble.fill"
        static let addComment = "plus.bubble.fill"
        static let askedComment = "text.bubble"
        static let foldedMessages = "arrowtriangle.right.fill"
        static let openMessages = "arrowtriangle.down.fill"
        static let columns = "rectangle.split.3x1"
        static let command = "command"
        static let desktop = "menubar.dock.rectangle"
        static let development = "hammer"
        static let document = "doc"
        static let folder = "folder"
        static let cut = "scissors"
        static let focus = "arrow.up.left.and.arrow.down.right"
        static let unfocus = "arrow.down.right.and.arrow.up.left"
        static let wrap = "arrow.turn.down.left"
        static let menu = "chevron.down"
        static let worktree = "square.on.square"
        static let tab = "macwindow"
        static let discard = "arrow.uturn.backward"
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
        static let icons = "square.grid.3x2"
        static let locked = "lock"
        static let looked = "eye"
        static let manual = "book"
        static let missingFolder = "questionmark.folder"
        static let moved = "arrow.right.doc.on.clipboard"
        static let clouds = "cloud"
        static let next = "chevron.right"
        static let preview = "sidebar.trailing"
        static let problem = "exclamationmark.triangle"
        static let quiet = "moon.zzz"
        static let quietOpen = "moon"
        static let recent = "clock"
        static let run = "play.fill"
        static let sameContent = "lock.doc"
        static let search = "magnifyingglass"
        static let special = "gearshape"
        static let storage = "chart.pie"
        static let stop = "xmark.circle.fill"
        static let close = "xmark"
        static let tick = "checkmark"
        static let trash = "trash"
        static let unclear = "questionmark"
        static let unknown = "questionmark.circle"
    }
}
