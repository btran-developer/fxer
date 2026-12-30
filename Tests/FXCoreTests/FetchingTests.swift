import Foundation
import Testing
@testable import FXCore

@Suite struct RemoteAddressTests {
    @Test(arguments: [
        ("https://git.example.com/sea/harbor.git", "git.example.com", "sea/harbor"), ("https://mara:s3cret@git.example.com:8443/a/b/c/harbor/", "git.example.com", "a/b/c/harbor"),
        ("ssh://git@Git.Example.com:2222/sea/harbor.git", "git.example.com", "sea/harbor"), ("git@github.com:sea/harbor.git", "github.com", "sea/harbor"),
        ("github.com-work:sea/harbor", "github.com-work", "sea/harbor"), ("HTTPS://github.com/sea/harbor", "github.com", "sea/harbor"), ("ssh://git@[2001:db8::1]/sea/harbor", nil, nil),
    ] as [(String, String?, String?)]) func theseAreReached(text: String, host: String?, path: String?) {
        let place = RemoteAddress(text)
        #expect(place?.host == host && place?.path == path)
        #expect(place?.login?.contains("s3cret") != true && place?.identity.contains("s3cret") != true)
    }

    @Test(arguments: [
        "", "-oProxyCommand=open /", "--upload-pack=x", "ext::sh -c x", "ext::sh", "fd::3", "file:///tmp/x", "/tmp/x", "./x", "../x:y", "http://git.example.com/a/b", "git://git.example.com/a/b", "ftp://a.b/c/d",
        "ssh://-oProxyCommand=x/a/b", "ssh://-x@git.example.com/a/b", "-x@git.example.com:a/b", "git.example.com:-x", "git@-host:a/b", "https://git.example.com/a b", "https://git.example.com/a\nb", "git@host:a\u{0}b",
        "https:///a/b", "https://git.example.com", "https://git.example.com/", "transport::https://git.example.com/a/b", "git@host::a/b", "https://$(open)/a/b", "host;open:a/b", "`open`@host:a/b",
    ]) func theseAreNot(text: String) { #expect(RemoteAddress(text) == nil) }

    @Test func aLinkFindsItsRemote() throws {
        func address(_ text: String) throws -> RemoteAddress { try #require(RemoteAddress(text)) }
        #expect(try address("git@github.com:Sea/Harbor.git").isMeant(by: "GitHub.com", "sea/harbor"))
        #expect(try address("git@github.com-work:sea/harbor").isMeant(by: "github.com", "sea/harbor"))
        #expect(try address("ssh://git@ssh.github.com:443/sea/harbor.git").isMeant(by: "github.com", "sea/harbor"))
        #expect(try address("work:sea/harbor").isMeant(by: "git.example.com", "sea/harbor"))
        #expect(try !address("https://github.com-evil.example/sea/harbor").isMeant(by: "github.com", "sea/harbor"))
        #expect(try !address("git@github.com:sea/other").isMeant(by: "github.com", "sea/harbor"))
        #expect(try !address("git@gitlab.com:sea/harbor").isMeant(by: "github.com", "sea/harbor"))
    }

    /// Only what this person or this Mac says, never what came with a repository.
    @Test func settingsOfARepositoryAreLeftOut() {
        let listed = [("system", "credential.helper\nosxkeychain"), ("global", "credential.helper\nstore"), ("global", "url.git@github.com:.insteadof\ngh:"), ("global", "url.https://other/.insteadof\ng"), ("global", "core.sshcommand\nssh -i ~/.ssh/work"),
                      ("local", "core.sshcommand\nopen -a Calculator"), ("local", "credential.helper\n!open"), ("worktree", "credential.helper\n!open"), ("command", "core.sshcommand\n/usr/bin/false"), ("local", "url.ext::sh .insteadof\nhttps://"),
                      ("local", "remote.origin.url\ngh:sea/harbor"), ("local", "remote.a.b.url\nhttps://git.example.com/a/b"), ("local", "remote.origin.url\nsecond")]
        let settings = RemoteSettings(parsing: Data(listed.map { $0 + "\0" + $1 + "\0" }.joined().utf8))
        #expect(settings.own.count == 5 && settings.own.allSatisfy { $0.scope == "global" || $0.scope == "system" } && !settings.own.contains { $0.value.contains("open") || $0.key.contains("ext::") })
        #expect(settings.remotes.map(\.name) == ["origin", "a.b"] && settings.remotes.first?.address == "gh:sea/harbor")
        #expect(settings.rewritten("gh:sea/harbor") == "git@github.com:sea/harbor" && settings.place(of: "origin")?.host == "github.com")
        let elsewhere = RemoteSettings(parsing: Data(listed.prefix(1).map { $0 + "\0" + $1 + "\0" }.joined().utf8))
        #expect(settings.missing(in: elsewhere).map(\.value) == ["store", "gh:", "g", "ssh -i ~/.ssh/work"] && settings.missing(in: settings).isEmpty)
        #expect(!settings.isPartial && RemoteSettings(parsing: Data("local\0remote.origin.promisor\ntrue\0".utf8)).isPartial)
    }

    /// Somebody's own rule can lead to a place that FXer doesn't go to.
    @Test func whereARuleLeadsIsLookedAt() {
        let settings = RemoteSettings(parsing: Data("global\0url.git://slow/.insteadof\nhttps://fast/\0local\0remote.origin.url\nhttps://fast/a/b\0".utf8))
        #expect(settings.place(of: "origin") == nil)
    }
}

@Suite struct ForgeTextTests {
    @Test(arguments: [("128", 128), ("#128", 128), ("!128", 128), (" 7 ", 7)]) func aNumber(text: String, number: Int) { #expect(ForgeText(text) == .number(number)) }

    @Test(arguments: [
        ("https://github.com/sea/harbor/pull/128", "github.com", "sea/harbor", ForgeKind.pull), ("https://github.com/sea/harbor/pull/128/files#diff-1", "github.com", "sea/harbor", .pull), ("github.com/sea/harbor/pull/128?w=1", "github.com", "sea/harbor", .pull),
        ("https://gitlab.com/sea/harbor/-/merge_requests/128", "gitlab.com", "sea/harbor", .merge), ("https://git.example.com/a/b/c/harbor/-/merge_requests/128/diffs", "git.example.com", "a/b/c/harbor", .merge),
        ("https://git.example.com:8443/sea/harbor/merge_requests/128", "git.example.com", "sea/harbor", .merge),
    ]) func aLink(text: String, host: String, path: String, kind: ForgeKind) { #expect(ForgeText(text) == .link(host: host, path: path, kind: kind, number: 128)) }

    @Test(arguments: ["", "0", "#", "128a", "12 8", "fix/128", "-1", "1234567890123", "https://github.com/sea/harbor/issues/128", "https://github.com/harbor/pull/128", "https://github.com/sea/harbor/pull/x", "https://github.com/a/../b/pull/1", "pull/128"])
    func otherTextIsNone(text: String) { #expect(ForgeText(text) == nil) }

    @Test func theRemoteThatIsMeant() throws {
        func remotes(_ all: (String, String)...) -> ForgeRemotes { ForgeRemotes(all: all.map { .init(name: $0.0, place: RemoteAddress($0.1)) }) }
        let number = ForgeText.number(128), link = try #require(ForgeText("https://github.com/sea/harbor/pull/5"))
        let two = remotes(("btran", "git@github.com:btran/harbor"), ("origin", "https://sam:s3cret@github.com/sam/harbor"), ("upstream", "git@github.com:sea/harbor"))
        #expect(try two.wish(number).get() == ForgeWish(number: 128, kind: .pull, remote: "upstream") && two.wish(link).get() == ForgeWish(number: 5, kind: .pull, remote: "upstream"))
        #expect(try remotes(("other", "git@gitlab.com:a/b"), ("origin", "https://git.example.com/a/b")).wish(number).get() == ForgeWish(number: 128, kind: .merge, remote: "origin"))
        let refusal = remotes(("origin", "https://sam:s3cret@github.com/sam/harbor")).wish(link)
        #expect(refusal == .failure(.init(text: "This link is to sea/harbor, and this project is sam/harbor")))
        #expect(remotes().wish(number) == .failure(.init(text: "This project has no remote to fetch from")))
        guard case .failure(let other) = remotes(("origin", "/tmp/x")).wish(number) else { Issue.record("a folder is no place to fetch from"); return }
        #expect(!other.text.contains("/tmp"))
    }
}

@Suite struct FetchProblemTests {
    private func problem(_ errors: String, _ address: String = "ssh://git@git.example.com:2222/a/b") throws -> FetchProblem { try FetchProblem(errors: errors, remote: "origin", place: #require(RemoteAddress(address))) }

    @Test func whatGitSaysInPlainWords() throws {
        #expect(try problem("Host key verification failed.\nfatal: Could not read from remote repository.") == .unknownHost(host: "git.example.com", login: "git@git.example.com", port: "2222"))
        #expect(try problem("Host key verification failed.").command == "ssh -T -p 2222 git@git.example.com")
        #expect(try problem("git@git.example.com: Permission denied (publickey).\nfatal: Could not read from remote repository.") == .noSignIn(remote: "origin"))
        #expect(try problem("fatal: could not read Username for 'https://git.example.com': terminal prompts disabled") == .noSignIn(remote: "origin"))
        #expect(try problem("ssh: Could not resolve hostname git.example.com: nodename nor servname provided, or not known") == .noNetwork(host: "git.example.com"))
        #expect(try problem("fatal: unable to access 'https://x/': Failed to connect to x port 443 after 3 ms: Couldn't connect to server") == .noNetwork(host: "git.example.com"))
        #expect(try problem("remote: Repository not found.\nfatal: repository 'https://github.com/a/b/' not found") == .noRepository(remote: "origin"))
        #expect(try problem("@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @\nHost key verification failed.") == .hostChanged(host: "git.example.com"))
        #expect(try problem("fatal: pack has 3 unresolved deltas") == .incomplete)
        #expect(try problem("error: file write error: No space left on device") == .diskFull)
        #expect(try problem("something new") == .other(remote: "origin"))
    }

    /// An address can hold a password, and git repeats it.
    @Test func noPasswordIsShown() throws {
        for errors in ["fatal: unable to access 'https://sam:s3cret@git.example.com/a/b/': x", "fatal: Authentication failed for 'https://sam:s3cret@git.example.com/a/b/'", "Host key verification failed", "repository 'https://sam:s3cret@git.example.com/' not found"] {
            let found = try problem(errors, "https://sam:s3cret@git.example.com/a/b")
            #expect(![found.title, found.text, found.command ?? ""].joined().contains("s3cret"))
        }
        #expect(FetchProblem.other(remote: "a; open /").command == "git ls-remote 'a; open /'")
    }

    @Test func sshNeverAsks() {
        #expect(OnlineGit.secureShell(nil) == "ssh -oBatchMode=yes -oConnectTimeout=20")
        #expect(OnlineGit.secureShell("/usr/bin/ssh -i ~/.ssh/work").hasSuffix("work -oBatchMode=yes -oConnectTimeout=20"))
        #expect(OnlineGit.secureShell("my-own-way --x") == "my-own-way --x")
        let made = OnlineGit.environment("/s", [.init(scope: "global", key: "credential.helper", value: "store")], path: ["/opt/homebrew/bin", "relative", "/a:b"], outer: ["SSH_AUTH_SOCK": "/agent", "GIT_CONFIG_GLOBAL": "/evil", "GIT_SSH_COMMAND": "evil"])
        #expect(made["SSH_AUTH_SOCK"] == "/agent" && made["GIT_CONFIG_GLOBAL"] == nil && made["GIT_SSH_COMMAND"] == nil && made["GIT_TERMINAL_PROMPT"] == "0" && made["GIT_CONFIG_VALUE_0"] == "store")
        #expect(made["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin")
        #expect(OnlineGit.percent(Data("remote: Counting objects: 100% (3/3)\rReceiving objects:  12% (1/9)\rReceiving objects:  45% (4/9)\r".utf8)) == 45)
    }

    @Test func aServerCanNotNameAnythingItLikes() {
        #expect(ReviewStore.references("ref: refs/heads/main\tHEAD\n1\tHEAD\n2\trefs/pull/5/head\n").main == "main")
        for name in ["--upload-pack=x", "a b", "a:b", "+x:y", "a..b", "*"] where name != "+x:y" { #expect(ReviewStore.references("ref: refs/heads/\(name)\tHEAD\n").main == nil, "\(name)") }
    }
}

/// Real fetches, from folders that stand for servers. One after the other, because which folder that is holds for all of FXer.
@Suite(.serialized) struct ReviewStoreTests {
    /// `sea/harbor` on a server, with an MR, and a clone of it that is behind.
    private func made() throws -> (temp: TempFolder, server: String, clone: String, support: String) {
        let temp = try TempFolder(), server = temp.path + "/servers/git.example.com/sea/harbor.git", work = temp.path + "/work", clone = temp.path + "/clone", support = temp.path + "/support"
        for folder in [server, work, support] { try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
        try git(server, "init", "-q", "--bare")
        try git(server, "symbolic-ref", "HEAD", "refs/heads/main")
        try git(work, "init", "-q")
        try git(work, "checkout", "-q", "-B", "main")
        try commit(work, ["a.txt": (1...400).map { "line \($0)\n" }.joined(), "b.txt": "b\n"], "first")
        try git(work, "remote", "add", "origin", server)
        try git(work, "push", "-q", "origin", "main")
        try git(temp.path, "clone", "-q", server, clone)
        try commit(work, ["later.txt": "main went on\n"], "main goes on")
        try git(work, "push", "-q", "origin", "main")
        try git(work, "checkout", "-q", "-b", "names")
        try commit(work, ["a.txt": (1...400).map { $0 == 200 ? "changed\n" : "line \($0)\n" }.joined()], "one", by: "Mara Lind")
        try commit(work, ["c.txt": "new\n"], "two", by: "Mara Lind")
        try git(work, "push", "-q", "origin", "names:refs/merge-requests/128/head")
        OnlineGit.pretendServers.withLock { $0 = temp.path + "/servers" }
        return (temp, server, clone, support)
    }

    private func commit(_ folder: String, _ files: [String: String], _ words: String, by author: String = "T") throws {
        for (name, text) in files { try Data(text.utf8).write(to: URL(filePath: folder + "/" + name)) }
        try git(folder, "add", "-A")
        try git(folder, "commit", "-qm", words, "--author=\(author) <a@example.com>")
    }

    /// Everything there, with when it was last written.
    private func everything(_ folder: String) throws -> [String: String] {
        var found: [String: String] = [:]
        for name in try FileManager.default.subpathsOfDirectory(atPath: folder) {
            var info = stat()
            lstat(folder + "/" + name, &info)
            let content = info.st_mode & S_IFMT == S_IFREG ? FileManager.default.contents(atPath: folder + "/" + name)?.base64EncodedString() ?? "?" : ""
            found[name] = "\(info.st_mode) \(info.st_mtimespec.tv_sec).\(info.st_mtimespec.tv_nsec) \(content)"
        }
        return found
    }

    private let wish = ForgeWish(number: 128, kind: .merge, remote: "origin")

    @Test func aRequestIsFetchedAndTheProjectStaysAsItIs() throws {
        let (temp, _, clone, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        let store = ReviewStore(in: support), place = clone + "/.git", before = try everything(clone)
        let request = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        #expect(request.kind == .merge && request.into == "main" && request.author == "Mara Lind" && request.title == "MR 128")
        #expect(try everything(clone) == before)
        // Against the main branch as it is now, and not as the clone knows it.
        let changes = try store.changes(of: request, in: clone, place: place).get()
        #expect(changes.files.map(\.path) == ["a.txt", "c.txt"] && changes.commits == 2 && changes.files.allSatisfy { $0.section == .inMergeRequest })
        #expect(Diff.load(changes.files[0], in: clone)?.lines.first { $0.kind == .added }?.text == "changed")
        #expect(try everything(clone) == before)
        #expect(store.requests(of: place) == [request] && store.requests(of: temp.path).isEmpty)
        // Only what was new came over: nothing of the first commit is here.
        let id = try #require(FileManager.default.contentsOfDirectory(atPath: support + "/Reviews").first { UUID(uuidString: $0) != nil }), own = support + "/Reviews/" + id
        let first = try git(clone, "rev-parse", "HEAD").output.trimmingCharacters(in: .whitespacesAndNewlines)
        try FileManager.default.moveItem(atPath: own + "/objects/info/alternates", toPath: temp.path + "/aside")
        #expect(Git(in: own, directory: own).run(["cat-file", "-e", first])?.status != 0)
        try FileManager.default.moveItem(atPath: temp.path + "/aside", toPath: own + "/objects/info/alternates")
        // No address, which could hold a password, is kept anywhere.
        #expect(try everything(support).values.allSatisfy { !Data(base64Encoded: String($0.split(separator: " ").last ?? "")).map { String(decoding: $0, as: UTF8.self) }.map { $0.contains("servers/") }.defaulted })
    }

    @Test func fetchingAgainBringsWhatIsNew() throws {
        let (temp, _, clone, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        let store = ReviewStore(in: support), place = clone + "/.git"
        let first = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get(), known = try store.changes(of: first, in: clone, place: place).get()
        // Somebody rewrote it.
        try git(temp.path + "/work", "reset", "-q", "--hard", "HEAD~1")
        try commit(temp.path + "/work", ["d.txt": "another\n"], "three", by: "Jon")
        try git(temp.path + "/work", "push", "-q", "-f", "origin", "names:refs/merge-requests/128/head")
        #expect(try store.changes(of: first, in: clone, place: place, known: known).get() == known)
        let again = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        #expect(again.isSame(first) && store.requests(of: place).count == 1)
        #expect(try store.changes(of: again, in: clone, place: place, known: known).get().files.map(\.path) == ["a.txt", "d.txt"])
        // Into another branch, as the project knows it.
        var other = again
        other.into = "nowhere"
        #expect(store.changes(of: other, in: clone, place: place) == .failure(.noTarget))
    }

    @Test func aPullRequestIsCalledOne() throws {
        let (temp, server, clone, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        try git(server, "update-ref", "refs/pull/7/head", "refs/merge-requests/128/head")
        let request = try ReviewStore(in: support).fetch(ForgeWish(number: 7, kind: .merge, remote: "origin"), for: clone, place: clone + "/.git", path: [], stop: FetchStop()).get()
        #expect(request.title == "PR 7" && temp.path != "")
    }

    @Test func whatCanGoWrongIsSaid() throws {
        let (temp, _, clone, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        let store = ReviewStore(in: support), place = clone + "/.git"
        func fetch(_ wish: ForgeWish, stop: FetchStop = FetchStop()) -> FetchProblem? { if case .failure(let problem) = store.fetch(wish, for: clone, place: place, path: [], stop: stop) { problem } else { nil } }
        #expect(fetch(ForgeWish(number: 5, kind: .merge, remote: "origin")) == .noRequest(title: "MR 5", remote: "origin"))
        #expect(fetch(ForgeWish(number: 128, kind: .merge, remote: "origin", into: "gone")) == .noTarget(branch: "gone", remote: "origin"))
        #expect(fetch(ForgeWish(number: 128, kind: .merge, remote: "nobody")) == .address(remote: "nobody"))
        let stop = FetchStop()
        stop.stop()
        #expect(fetch(wish, stop: stop) == .stopped)
        try git(clone, "remote", "add", "lost", temp.path + "/servers/git.example.com/a/b.git")
        #expect(fetch(ForgeWish(number: 1, kind: .merge, remote: "lost")) == .noRepository(remote: "lost"))
        // Nothing is left of any of them.
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: support + "/Reviews")) ?? []).allSatisfy { UUID(uuidString: $0) == nil })
        // In an app for use a folder is no server.
        OnlineGit.pretendServers.withLock { $0 = nil }
        #expect(OnlineGit.protocols == "https:ssh" && fetch(wish) == .address(remote: "origin"))
    }

    /// Git can't build upon a clone that ends somewhere, so everything is fetched.
    @Test func aCloneOfOnlyTheLatestCommitsWorks() throws {
        let (temp, server, _, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        let shallow = temp.path + "/shallow"
        try git(temp.path, "clone", "-q", "--depth=1", "file://" + server, shallow)
        try git(shallow, "remote", "set-url", "origin", server)
        #expect(Disk.exists(shallow + "/.git/shallow"))
        let store = ReviewStore(in: support), request = try store.fetch(wish, for: shallow, place: shallow + "/.git", path: [], stop: FetchStop()).get()
        #expect(try store.changes(of: request, in: shallow, place: shallow + "/.git").get().files.count == 2)
    }

    /// The project cleaned up, and what FXer built upon is gone.
    @Test func itBeginsAnewWhenTheProjectLostSomething() throws {
        let (temp, _, clone, support) = try made()
        // It goes with the last look at it.
        defer { _ = temp.path; OnlineGit.pretendServers.withLock { $0 = nil } }
        let store = ReviewStore(in: support), place = clone + "/.git"
        let first = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        let empty = clone + "/.git/objects"
        for name in try FileManager.default.contentsOfDirectory(atPath: empty) { try FileManager.default.removeItem(atPath: empty + "/" + name) }
        if case .success = store.changes(of: first, in: clone, place: place) { Issue.record("it can’t have everything") }
        let again = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        #expect(try store.changes(of: again, in: clone, place: place).get().files.count == 2)
    }

    @Test func theyGoByThemselves() throws {
        let (temp, _, clone, support) = try made()
        // It goes with the last look at it.
        defer { _ = temp.path; OnlineGit.pretendServers.withLock { $0 = nil } }
        let store = ReviewStore(in: support), place = clone + "/.git", request = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        func folders() -> Int { ((try? FileManager.default.contentsOfDirectory(atPath: support + "/Reviews")) ?? []).filter { UUID(uuidString: $0) != nil }.count }
        store.tidy(now: .now + ReviewStore.patience - 60)
        #expect(folders() == 1)
        store.noteOpened(request, place: place, now: .now + 600)
        store.tidy(now: .now + ReviewStore.patience + 300)
        #expect(folders() == 1 && store.requests(of: place).count == 1)
        store.tidy(now: .now) { _ in .unknown }
        #expect(folders() == 1)
        store.tidy(now: .now) { _ in .gone }
        #expect(folders() == 0 && store.requests(of: place).isEmpty && Disk.exists(place))
        _ = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        store.tidy(now: .now + ReviewStore.patience + 60)
        #expect(folders() == 0 && Disk.exists(place))
        // A list that can't be read is no reason to delete anything.
        _ = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        try Data("no list".utf8).write(to: URL(filePath: support + "/Reviews/reviews.json"))
        store.tidy()
        #expect(folders() == 1)
    }

    /// Whatever the project's config says, nothing of it is started by a fetch, nor by looking at what came.
    @Test func aHostileProjectRunsNothingWhenFetching() throws {
        let (temp, _, clone, support) = try made()
        defer { OnlineGit.pretendServers.withLock { $0 = nil } }
        let mark = temp.path + "/RAN", trap = temp.path + "/trap"
        try Data("#!/bin/sh\necho \"$0 $*\" >> '\(mark)'\nexit 1\n".utf8).write(to: URL(filePath: trap))
        chmod(trap, 0o755)
        for key in ["core.fsmonitor", "core.pager", "core.sshCommand", "core.askPass", "core.editor", "core.alternateRefsCommand", "credential.helper", "diff.external", "gpg.program", "filter.evil.clean", "filter.evil.process", "diff.evil.textconv",
                    "diff.evil.command", "uploadpack.packObjectsHook", "remote.origin.uploadpack", "remote.origin.vcs", "core.gitProxy", "http.proxy", "credential.https://git.example.com.helper"] { try git(clone, "config", key, trap) }
        try git(clone, "config", "url.ext::\(trap) .insteadOf", temp.path + "/servers/")
        try git(clone, "config", "protocol.ext.allow", "always")
        try git(clone, "config", "core.hooksPath", temp.path + "/hooks")
        try git(clone, "config", "include.path", temp.path + "/more")
        try Data("[credential]\n\thelper = \(trap)\n".utf8).write(to: URL(filePath: temp.path + "/more"))
        for folder in [temp.path + "/hooks", clone + "/.git/hooks"] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for hook in ["reference-transaction", "post-checkout", "pre-auto-gc", "post-index-change", "proc-receive"] { try FileManager.default.copyItem(atPath: trap, toPath: folder + "/" + hook) }
        }
        try Data("* filter=evil diff=evil\n".utf8).write(to: URL(filePath: clone + "/.git/info/attributes"))
        // Ordinary git falls for it, or this test would prove nothing.
        _ = try? git(clone, "fetch", "-q", "origin")
        #expect(Disk.exists(mark))
        try FileManager.default.removeItem(atPath: mark)

        let before = try everything(clone), store = ReviewStore(in: support), place = clone + "/.git"
        let request = try store.fetch(wish, for: clone, place: place, path: [], stop: FetchStop()).get()
        let changes = try store.changes(of: request, in: clone, place: place).get()
        #expect(changes.files.count == 2 && Diff.load(changes.files[0], in: clone) != nil && changes.files[1].branch?.contents() != nil)
        _ = ForgeRemotes.load(clone)
        #expect(try everything(clone) == before)
        // An address that would start a program is refused before git sees it.
        try git(clone, "config", "remote.evil.url", "ext::\(trap)")
        try git(clone, "config", "remote.dash.url", "--upload-pack=\(trap)")
        for name in ["evil", "dash"] {
            #expect(store.fetch(ForgeWish(number: 1, kind: .merge, remote: name), for: clone, place: place, path: [], stop: FetchStop()) == .failure(.address(remote: name)))
        }
        #expect(!Disk.exists(mark), "\((try? String(contentsOfFile: mark, encoding: .utf8)) ?? "")")
    }
}

private extension Optional where Wrapped == Bool { var defaulted: Bool { self ?? false } }
