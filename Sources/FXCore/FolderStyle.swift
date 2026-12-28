/// How a tab shows its folder.
public enum FolderStyle: String, Codable, Sendable, CaseIterable {
    /// The last shows what takes up the space and not the rows of the folder. It is never what a new window or tab begins with.
    case icons, list, columns, storage

    /// For a tab opened beside one that looks like this. A new tab counts nothing that nobody asked for.
    public func inNewTab(else usual: FolderStyle) -> FolderStyle { self == .storage ? usual : self }
}
