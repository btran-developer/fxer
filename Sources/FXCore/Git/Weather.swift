/// What git says about a project, told by the sky.
public enum Weather: String, Sendable, CaseIterable {
    /// Nothing to commit.
    case clear
    /// Work that isn't committed yet.
    case rain
    /// Files in conflict, which only a person can settle.
    case storm
    /// Nothing to report: no project, no git, or git can't tell.
    case still

    public init(_ status: GitStatus?) {
        guard let status else { self = .still; return }
        self = status.conflictCount > 0 ? .storm : status.changeCount > 0 ? .rain : status.unsureCount > 0 ? .still : .clear
    }
}

/// The painted sky behind the sidebar and the toolbar.
public enum Scenery: String, Sendable, CaseIterable {
    case full, soft, off

    /// What was chosen, for the line below the choice.
    public var words: String {
        switch self {
        case .full: "A painted sky behind the window. It rains while a project has changes to commit, and clears up when it has none."
        case .soft: "The same sky, with fainter clouds and rain."
        case .off: "A plain background."
        }
    }

    /// Why something else shows than what was chosen, or nil. Names the settings that are really on.
    public func obstacle(_ mac: MacDisplay) -> String? {
        guard self != .off, mac.hidesSky else { return nil }
        let names = (mac.reducesTransparency ? ["Reduce transparency"] : []) + (mac.increasesContrast ? ["Increase contrast"] : [])
        return "Not showing right now: \(names.joined(separator: " and ")) \(names.count == 1 ? "is" : "are") on in System Settings ▸ Accessibility ▸ Display."
    }
}

/// The Mac's own settings that come before the scenery, by the names System Settings has for them.
public struct MacDisplay: Equatable, Sendable {
    public var reducesTransparency, increasesContrast: Bool

    public init(reducesTransparency: Bool = false, increasesContrast: Bool = false) {
        (self.reducesTransparency, self.increasesContrast) = (reducesTransparency, increasesContrast)
    }

    public var hidesSky: Bool { reducesTransparency || increasesContrast }
}
