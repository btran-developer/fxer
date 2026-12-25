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
}
