import Foundation
import FXCore

/// Which branch a tab looks at, what it goes into, and what it would change there. The tab's model shows the files, and this finds them.
final class BranchLook {
    /// One answer.
    struct Found: Equatable {
        /// The project it is about.
        let root: String
        /// A full reference, or the commit when no branch is checked out.
        let branch: String
        /// Nil when there is nothing it could go into.
        let target: String?
        /// The branch is the one checked out.
        let isHere: Bool
        let result: Result<BranchChanges, BranchChanges.Problem>

        var changes: BranchChanges? { try? result.get() }
        var branchTitle: String { SmallFile.displayable(Branch.title(of: branch)) }
        var targetTitle: String? { target.map { SmallFile.displayable(Branch.title(of: $0)) } }
    }

    /// What somebody picked. Nil for the branch that is checked out, whichever that is.
    var picked: String?
    private(set) var found: Found?
    private var counting: Task<Void, Never>?

    /// The answer, if it is about this project.
    func found(in project: ProjectInfo?) -> Found? { found.flatMap { $0.root == project?.root ? $0 : nil } }

    /// Where git keeps all of the repository, the same for each of its worktrees.
    static func place(of project: ProjectInfo) -> String { project.gitFolders.last ?? project.root }

    /// Finds what changed and makes rows of it. Nil when git hasn't told yet what is checked out, or somebody wants something else by now.
    func load(_ project: ProjectInfo, _ status: GitStatus, _ order: ItemOrder) async -> [FileItem]? {
        counting?.cancel()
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
        let root = project.root, branch = picked ?? here, known = found?.changes
        let chosen = Settings.branchTargets.target(of: branch, in: Self.place(of: project))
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

    /// Not one after the other with the work on kept copies, which can take long.
    private static func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) } }
    }

    /// Back to what is checked out.
    func stop() {
        counting?.cancel()
        counting = nil
        picked = nil
    }
}

extension BranchLook.Found {
    /// Why there are no files to show, in the words of the message, and what helps.
    struct Message: Equatable {
        enum Help { case branch, target, again }
        let title: String, text: String
        let help: Help
        init(_ title: String, _ text: String, _ help: Help) { (self.title, self.text, self.help) = (title, text, help) }
    }

    /// - Parameter uncommitted: how many files of the folder have changes that aren't in any commit.
    func message(uncommitted: Int) -> Message {
        let target = targetTitle ?? ""
        let left = uncommitted == 0 || !isHere ? "" : uncommitted == 1 ? "\nThe file you haven’t committed isn’t part of it." : "\nThe \(uncommitted.formatted()) files you haven’t committed aren’t part of it."
        switch result {
        case .success where branch == self.target:
            return Message("Nothing to compare “\(branchTitle)” with", "Other branches go into this one. Choose one of them to see what it would change." + left, .branch)
        case .success(let changes) where changes.commits == 0:
            return Message("Nothing new on “\(branchTitle)”", "“\(target)” has all of its commits already." + left, .branch)
        case .success(let changes):
            return Message("“\(branchTitle)” changes no file", "\(changes.commitWords(names: false)), and in the end every file is as it was." + left, .branch)
        case .failure(.noBranch): return Message("“\(branchTitle)” is gone", "The branch was deleted or renamed. Choose another one.", .branch)
        case .failure(.noTarget): return Message("Where would “\(branchTitle)” go?", "FXer found no main branch here. Choose the branch that it goes into.", .target)
        case .failure(.unrelated): return Message("These two have nothing in common", "“\(branchTitle)” was never a part of “\(target)”. Choose another branch that it goes into.", .target)
        case .failure(.shallow): return Message("This clone doesn’t go back far enough", "It has only the latest commits, and not the one where “\(branchTitle)” left “\(target)”.\nIn a terminal, “git fetch --unshallow” gets the others.", .again)
        case .failure(.unreadable): return Message("Git gave no answer", "It took too long, or the repository can’t be read.", .again)
        }
    }
}
