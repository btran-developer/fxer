import Foundation
import FXCore

/// Which branch or merge request a tab looks at, what it goes into, and what it would change there. The tab's model shows the files, and this finds them.
final class BranchLook {
    enum Pick: Equatable {
        /// A full reference.
        case branch(String)
        /// One that was fetched.
        case request(ForgeRequest)
    }

    /// One answer.
    struct Found: Equatable {
        /// The project it is about.
        let root: String
        /// A full reference, or the commit when no branch is checked out. For a merge request the name that FXer has for it.
        let branch: String
        /// Nil when there is nothing it could go into.
        let target: String?
        /// The branch is the one checked out.
        let isHere: Bool
        /// The merge request, when it is one.
        var request: ForgeRequest?
        let result: Result<BranchChanges, BranchChanges.Problem>

        var changes: BranchChanges? { try? result.get() }
        var branchTitle: String { request?.title ?? SmallFile.displayable(Branch.title(of: branch)) }
        var targetTitle: String? { target.map { SmallFile.displayable(Branch.title(of: $0)) } }
    }

    /// Something that comes over the network, or why it didn't.
    struct Fetching: Equatable {
        let wish: ForgeWish
        /// What it is about is on show already, and stays there meanwhile.
        let isAgain: Bool
        var percent: Int?
        var problem: FetchProblem?
        var isRunning: Bool { problem == nil }
    }

    /// What was fetched, for all windows. Nil in test runs, unless they bring their own.
    static var store: ReviewStore? = Settings.isEphemeral ? nil : ReviewStore(in: SystemSetup.support)

    /// What somebody picked. Nil for the branch that is checked out, whichever that is.
    var picked: Pick? { didSet { if picked != oldValue { cancelFetching() } } }
    private(set) var found: Found?
    private(set) var fetching: Fetching?
    private var counting: Task<Void, Never>?
    private var stopper: FetchStop?

    /// The answer, if it is about this project.
    func found(in project: ProjectInfo?) -> Found? { found.flatMap { $0.root == project?.root ? $0 : nil } }

    /// Where git keeps all of the repository, the same for each of its worktrees.
    static func place(of project: ProjectInfo) -> String { project.gitFolders.last ?? project.root }

    /// Finds what changed and makes rows of it. Nil when git hasn't told yet what is checked out, or somebody wants something else by now.
    func load(_ project: ProjectInfo, _ status: GitStatus, _ order: ItemOrder) async -> [FileItem]? {
        counting?.cancel()
        // Until something is there, the message says what is going on.
        if let fetching, !fetching.isAgain { return [] }
        guard let new = await find(project, status), !Task.isCancelled else { return nil }
        found = new
        let files = (new.changes?.files ?? []).prefix(BranchChanges.most), isHere = new.isHere
        // There are no dates or sizes to go by.
        let order = order.column == .name ? order : ItemOrder(.name)
        return await Self.inBackground {
            order.sorted(files.map { file in
                var file = file
                let isThere = isHere && file.kind != .deleted && FolderReader.isThere(file.path, in: project.root)
                file.branch?.isHere = isThere
                return file.item(in: project.root)
            })
        }
    }

    /// Only how many there are, for the switch, while something else is on show.
    func count(_ project: ProjectInfo, _ status: GitStatus, then: @escaping () -> Void) {
        counting?.cancel()
        counting = Task {
            guard let new = await find(project, status), !Task.isCancelled, new != found else { return }
            found = new
            then()
        }
    }

    private func find(_ project: ProjectInfo, _ status: GitStatus) async -> Found? {
        guard let here = status.branch.map({ "refs/heads/" + $0 }) ?? status.commit else { return nil }
        let root = project.root, place = Self.place(of: project), known = found?.changes
        if case .request(let request) = picked { return await find(request, root, place, known) }
        let branch = if case .branch(let name) = picked { name } else { here }
        let chosen = Settings.branchTargets.target(of: branch, in: place)
        return await Self.inBackground {
            func compare(_ target: String) -> Result<BranchChanges, BranchChanges.Problem> { BranchChanges.load(branch, into: target, in: root, known: known) }
            func answer(_ target: String?, _ result: Result<BranchChanges, BranchChanges.Problem>) -> Found { Found(root: root, branch: branch, target: target, isHere: branch == here, result: result) }
            if let chosen {
                let result = compare(chosen)
                // One that somebody chose can be deleted since.
                if result != .failure(.noTarget) { return answer(chosen, result) }
            }
            guard let usual = Branches.load(root)?.usualTarget else { return answer(nil, .failure(.noTarget)) }
            return answer(usual, compare(usual))
        }
    }

    private func find(_ request: ForgeRequest, _ root: String, _ place: String, _ known: BranchChanges?) async -> Found {
        let store = Self.store
        return await Self.inBackground {
            // Not every time that something moves.
            if let store, let kept = store.requests(of: place).first(where: { $0.isSame(request) }), kept.opened.timeIntervalSinceNow < -3_600 { store.noteOpened(request, place: place) }
            return Found(root: root, branch: request.key, target: "refs/remotes/\(request.remote)/\(request.into)", isHere: false, request: request,
                         result: store?.changes(of: request, in: root, place: place, known: known) ?? .failure(.noBranch))
        }
    }

    // MARK: Fetching

    func isOnShow(_ wish: ForgeWish, in project: ProjectInfo) -> Bool { found(in: project)?.request.map { $0.remote == wish.remote && $0.number == wish.number } == true && picked != nil }

    /// Goes online, because somebody just asked for it.
    /// - Parameter changed: called for every step, and at the end with whether there is something new to show.
    func fetch(_ wish: ForgeWish, _ project: ProjectInfo, changed: @escaping @MainActor @Sendable (_ isDone: Bool) -> Void) {
        guard let store = Self.store else { return }
        cancelFetching()
        let isAgain = isOnShow(wish, in: project)
        let stop = FetchStop(), root = project.root, place = Self.place(of: project), path = (Settings.loginPath ?? []) + ["/opt/homebrew/bin", "/usr/local/bin"]
        (fetching, stopper) = (Fetching(wish: wish, isAgain: isAgain), stop)
        Task {
            let result = await Self.inBackground {
                store.fetch(wish, for: root, place: place, path: path, stop: stop) { percent in
                    Task { @MainActor [weak self] in
                        guard let self, stopper === stop, fetching?.isRunning == true else { return }
                        fetching?.percent = percent
                        changed(false)
                    }
                }
            }
            // Somebody stopped it, or wants another one by now.
            guard stopper === stop else { return }
            stopper = nil
            switch result {
            case .success(let request):
                fetching = nil
                picked = .request(request)
            case .failure(.stopped): fetching = nil
            case .failure(let problem): fetching?.problem = problem
            }
            changed(true)
        }
    }

    func cancelFetching() {
        stopper?.stop()
        (stopper, fetching) = (nil, nil)
    }

    /// Requests that nobody opened for a long time go, also while FXer runs for weeks.
    static func tidyDaily() async {
        while !Task.isCancelled {
            if let store { await inBackground { store.tidy() } }
            try? await Task.sleep(for: .seconds(24 * 3_600))
        }
    }

    /// Not one after the other with the work on kept copies, which can take long.
    static func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) } }
    }

    /// Back to what is checked out.
    func stop() {
        counting?.cancel()
        counting = nil
        cancelFetching()
        picked = nil
    }
}

extension BranchLook.Found {
    /// Why there are no files to show, in the words of the message, and what helps.
    struct Message: Equatable {
        enum Help { case branch, target, again, stop, fetchAgain, nothing }
        let title: String, text: String
        /// To try in a terminal.
        var command: String?
        let help: Help
        init(_ title: String, _ text: String, _ help: Help) { (self.title, self.text, self.help) = (title, text, help) }
    }

    /// - Parameter uncommitted: how many files of the folder have changes that aren't in any commit.
    func message(uncommitted: Int) -> Message {
        let target = targetTitle ?? ""
        let left = uncommitted == 0 || !isHere ? "" : uncommitted == 1 ? "\nThe file you haven’t committed isn’t part of it." : "\nThe \(uncommitted.formatted()) files you haven’t committed aren’t part of it."
        switch result {
        case .failure(.noTarget) where request != nil: return Message("FXer doesn’t have “\(target)” yet", "Fetch the \(request?.kind.word ?? "MR") again, and it comes with it.", .fetchAgain)
        case .success where branch == self.target:
            return Message("Nothing to compare “\(branchTitle)” with", "Other branches go into this one. Choose one of them to see what it would change." + left, .branch)
        case .success(let changes) where changes.commits == 0:
            return Message("Nothing new on “\(branchTitle)”", "“\(target)” has all of its commits already." + (request == nil ? "" : " It was probably merged.") + left, .branch)
        case .success(let changes):
            return Message("“\(branchTitle)” changes no file", "\(changes.commitWords(names: false)), and in the end every file is as it was." + left, .branch)
        case .failure where request != nil: return Message("FXer has \(branchTitle) no more", "Fetch it again to see it.", .fetchAgain)
        case .failure(.noBranch): return Message("“\(branchTitle)” is gone", "The branch was deleted or renamed. Choose another one.", .branch)
        case .failure(.noTarget): return Message("Where would “\(branchTitle)” go?", "FXer found no main branch here. Choose the branch that it goes into.", .target)
        case .failure(.unrelated): return Message("These two have nothing in common", "“\(branchTitle)” was never a part of “\(target)”. Choose another branch that it goes into.", .target)
        case .failure(.shallow): return Message("This clone doesn’t go back far enough", "It has only the latest commits, and not the one where “\(branchTitle)” left “\(target)”.\nIn a terminal, “git fetch --unshallow” gets the others.", .again)
        case .failure(.unreadable): return Message("Git gave no answer", "It took too long, or the repository can’t be read.", .again)
        }
    }
}

extension Date {
    /// `just now` and `2 hours ago`: seconds would be counted by nobody.
    var ago: String { timeIntervalSinceNow > -60 ? "just now" : formatted(.relative(presentation: .named)) }
}

extension BranchLook.Fetching {
    /// In place of the files, as long as there are none.
    /// - Parameter here: the branch that somebody is on.
    func message(here: String?) -> BranchLook.Found.Message {
        guard let problem else {
            return .init("Fetching \(wish.title) from \(wish.remote)…", "Git gets it with the sign-in it already has on this Mac.\n" + ForgeWish.staying(on: here), .stop)
        }
        var made = BranchLook.Found.Message(problem.title, problem.text, problem.canTryAgain ? .fetchAgain : .nothing)
        made.command = problem.command
        return made
    }

    /// All that is known about what went wrong.
    var help: String? { problem.map { [$0.title + ".", $0.text, $0.command ?? ""].filter { !$0.isEmpty }.joined(separator: " ") } }

    /// Beside the names, while the files from last time are still there.
    var words: [String] { problem.map { [$0.title + ".", "This is as it was fetched before."] } ?? ["Fetching…" + (percent.map { " \($0)%" } ?? "")] }
}
