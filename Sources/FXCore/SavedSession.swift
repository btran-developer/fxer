import Foundation

/// The windows and tabs to open again next time.
public struct SavedSession: Codable, Equatable, Sendable {
    public struct Tab: Codable, Equatable, Sendable {
        public var path: String
        /// For versions before 0.6, which knew only two ways.
        private var columns: Bool
        private var icons: Bool?
        public var selection: [String]
        public var scroll: Double?

        public var style: FolderStyle { icons == true ? .icons : columns ? .columns : .list }

        public init(path: String, style: FolderStyle, selection: [String], scroll: Double?) {
            self.path = path
            columns = style == .columns
            icons = style == .icons ? true : nil
            // Thousands of selected files are not worth keeping.
            self.selection = Array(selection.prefix(200))
            self.scroll = scroll
        }

        public var view: NavigationHistory.ViewState { .init(selection: Set(selection), scrollOffset: scroll) }
    }

    public struct Window: Codable, Equatable, Sendable {
        public var frame: String
        public var tabs: [Tab]
        public var front: Int

        public init(frame: String, tabs: [Tab], front: Int) {
            self.frame = frame
            self.tabs = tabs
            self.front = front
        }
    }

    public var windows: [Window]
    public init(windows: [Window]) { self.windows = windows }

    /// Blocking. Tabs of folders that are gone lead to the nearest one that is there, once each.
    public static func place(for tab: Tab) -> Tab {
        guard !PathTools.isFolder(tab.path) else { return tab }
        return Tab(path: PathTools.nearestExistingFolder(to: tab.path), style: tab.style, selection: [], scroll: nil)
    }
}
