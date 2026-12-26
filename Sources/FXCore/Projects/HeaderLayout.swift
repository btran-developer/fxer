import Foundation

/// What the header says: the project, and the folder on show when that is another one.
public struct HeaderSteps: Equatable, Sendable {
    /// Nil outside of projects.
    public let project: String?
    /// Nil at the project's top, where one name says it all.
    public let folder: String?
    /// There are folders between the two.
    public let isDeep: Bool

    /// - Parameter title: what the folder is called, which isn't always the end of its path.
    public init(_ path: String, title: String, root: String?) {
        guard let root, let inside = PathFormats.relative(path, to: root) else { (project, folder, isDeep) = (nil, title, false); return }
        project = PathTools.name(of: root)
        (folder, isDeep) = inside == "." ? (nil, false) : (title, inside.contains("/"))
    }
}

/// How the steps share the header. AppKit shortens nothing in a toolbar: it takes away what is too wide, and buttons with it.
///
/// The folder on show gives way last. Before that the project's name gets shorter, and then goes what is between the two.
public struct HeaderLayout: Equatable, Sendable {
    /// What each takes when there is room. Zero for what isn't there.
    public struct Wishes: Sendable {
        /// The project, when it isn't the folder on show itself.
        public var project: CGFloat
        /// "…" for the folders between.
        public var between: CGFloat
        /// The folder on show, always there.
        public var folder: CGFloat
        /// The slash after a step, with the space around it.
        public var slash: CGFloat

        public init(project: CGFloat = 0, between: CGFloat = 0, folder: CGFloat, slash: CGFloat) {
            (self.project, self.between, self.folder, self.slash) = (project, between, folder, slash)
        }
    }

    public private(set) var project: CGFloat, between: CGFloat, folder: CGFloat
    private let slash: CGFloat
    public var width: CGFloat { project + between + folder + slash * CGFloat((project > 0 ? 1 : 0) + (between > 0 ? 1 : 0)) }

    /// Less than this says little about a project, or about a folder.
    static let projectAtLeast: CGFloat = 60, folderAtLeast: CGFloat = 120

    public init(_ wishes: Wishes, in room: CGFloat) {
        (project, between, folder, slash) = (wishes.project, wishes.between, wishes.folder, wishes.slash)
        // Widths that are taken apart and put together again can be off by next to nothing.
        var isTooWide: Bool { width > room + 0.01 }
        func shorten() { if isTooWide, project > 0 { project = max(min(wishes.project, Self.projectAtLeast), project - (width - room)) } }
        shorten()
        if isTooWide, between > 0 { (between, project) = (0, wishes.project); shorten() }
        if isTooWide, project > 0 { folder = max(min(folder, Self.folderAtLeast), room - project - slash) }
        if isTooWide { (project, between, folder) = (0, 0, max(0, min(wishes.folder, room))) }
    }
}
