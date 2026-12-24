import Testing
@testable import FXCore

@Suite struct PathTests {
    @Test(arguments: [
        ("/usr/local/", "/usr/local"),
        ("~", "/Users/me"),
        ("~/dev", "/Users/me/dev"),
        ("src", "/work/app/src"),
        ("../lib/./x", "/work/lib/x"),
        ("/../..", "/"),
        ("  /tmp\n", "/tmp"),
        ("\"/a b/c\"", "/a b/c"),
        ("'~/x y'", "/Users/me/x y"),
        ("/a\\ b/c", "/a b/c"),
        ("file:///a%20b/c", "/a b/c"),
        ("//a///b", "/a/b"),
    ])
    func parsing(input: String, expected: String) {
        #expect(PathTools.parse(input, relativeTo: "/work/app", home: "/Users/me") == expected)
    }

    @Test(arguments: ["", "   ", "\"\""])
    func blankIsNothing(input: String) {
        #expect(PathTools.parse(input, relativeTo: "/") == nil)
    }

    @Test func parentsAndNames() {
        #expect(PathTools.parent(of: "/a/b") == "/a")
        #expect(PathTools.parent(of: "/a") == "/")
        #expect(PathTools.parent(of: "/") == nil)
        #expect(PathTools.name(of: "/a/b/") == "b")
        #expect(PathTools.name(of: "/") == "/")
    }

    @Test func crumbs() {
        #expect(PathTools.crumbs(for: "/a/b").map(\.path) == ["/", "/a", "/a/b"])
        #expect(PathTools.crumbs(for: "/").map(\.name) == ["/"])
    }

    @Test func nearestExisting() throws {
        let temp = try TempFolder()
        try temp.file("file")
        #expect(PathTools.nearestExistingFolder(to: temp.path + "/x/y") == PathTools.normalize(temp.path))
        #expect(PathTools.nearestExistingFolder(to: temp.path + "/file/y") == PathTools.normalize(temp.path))
    }
}

@Suite struct HistoryTests {
    @Test func backAndForward() {
        var history = NavigationHistory("/a")
        #expect(!history.canGoBack && !history.canGoForward)
        history.visit("/b")
        history.visit("/c")
        history.goBack()
        #expect(history.current.path == "/b")
        #expect(history.canGoBack && history.canGoForward)
        history.goForward()
        #expect(history.current.path == "/c")
        let moved = history.goForward()
        #expect(!moved)
    }

    @Test func visitingClearsForward() {
        var history = NavigationHistory("/a")
        history.visit("/b")
        history.goBack()
        history.visit("/c")
        #expect(!history.canGoForward)
        history.goBack()
        #expect(history.current.path == "/a")
        let moved = history.goBack()
        #expect(!moved)
    }

    @Test func sameFolderAddsNothing() {
        var history = NavigationHistory("/a")
        history.visit("/a")
        #expect(!history.canGoBack)
    }

    @Test func viewStateComesBack() {
        var history = NavigationHistory("/a")
        history.save(.init(selection: ["x"], scrollOffset: 40))
        history.visit("/b")
        #expect(history.current.view == .init())
        history.goBack()
        #expect(history.current.view == .init(selection: ["x"], scrollOffset: 40))
    }
}
