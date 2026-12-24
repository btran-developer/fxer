/// Where a tab has been, like a web browser's back and forward.
public struct NavigationHistory: Sendable, Equatable {
    /// What to put back when the user returns to a folder.
    public struct ViewState: Sendable, Equatable {
        public var selection: Set<String>
        public var scrollOffset: Double?

        public init(selection: Set<String> = [], scrollOffset: Double? = nil) {
            self.selection = selection
            self.scrollOffset = scrollOffset
        }
    }

    public struct Entry: Sendable, Equatable {
        public let path: String
        public var view = ViewState()
    }

    public private(set) var current: Entry
    private var backStack: [Entry] = []
    private var forwardStack: [Entry] = []

    public init(_ path: String) { current = Entry(path: path) }

    public var canGoBack: Bool { !backStack.isEmpty }
    public var canGoForward: Bool { !forwardStack.isEmpty }

    /// Remember how the current folder looks, just before leaving it.
    public mutating func save(_ view: ViewState) { current.view = view }

    /// Going to the folder you are already in does not add a step.
    public mutating func visit(_ path: String) {
        guard path != current.path else { return }
        backStack.append(current)
        forwardStack = []
        current = Entry(path: path)
    }

    @discardableResult
    public mutating func goBack() -> Bool {
        guard let entry = backStack.popLast() else { return false }
        forwardStack.append(current)
        current = entry
        return true
    }

    @discardableResult
    public mutating func goForward() -> Bool {
        guard let entry = forwardStack.popLast() else { return false }
        backStack.append(current)
        current = entry
        return true
    }
}
