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

/// What the window shows behind the sidebar and the toolbar, and the colours that go with it. Each tells the same `Weather` with a picture of its own.
public enum WindowTheme: String, Sendable, CaseIterable {
    /// Clouds, rain and sun. The one that FXer began with, and the first one for everybody.
    case rain
    /// An evening sky with a comet and a loose thread.
    case dusk
    /// A meadow with a door in it.
    case door

    /// From the settings, where another version of FXer may have left something that this one doesn't know.
    public init(saved: String?) { self = saved.flatMap(Self.init) ?? .rain }

    public var title: String {
        switch self {
        case .rain: "After the rain"
        case .dusk: "Before nightfall"
        case .door: "Beyond the door"
        }
    }
}

/// How much there is of the picture behind the sidebar and the toolbar.
public enum Scenery: String, Sendable, CaseIterable {
    case full, soft, off

    /// What was chosen, for the line below the choice.
    public func words(in theme: WindowTheme) -> String {
        switch (self, theme) {
        case (.full, .rain): "A painted sky behind the window. It rains while a project has changes to commit, and clears up when it has none."
        case (.full, .dusk): "An evening sky behind the window. Clouds and a loose thread drift in while a project has changes to commit, and a comet crosses when it has none."
        case (.full, .door): "A meadow with a door behind the window. The door stands ajar while a project has changes to commit, and is shut when it has none."
        case (.soft, .rain): "The same sky, with fainter clouds and rain."
        case (.soft, _): "The same picture, much fainter."
        case (.off, .rain): "A plain background."
        case (.off, _): "A plain background in the colours of the theme."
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
