import AppKit
import FXCore

/// Copy As: the selection as text, in the form that another place wants.
extension BrowserWindowController {
    private func copyText(_ texts: [String], _ what: String, separator: String = "\n") {
        FileClipboard.shared.put(text: texts.joined(separator: separator))
        list.pathBar.flash(texts.count == 1 ? "\(what) copied" : "\(texts.count) copied")
    }

    @objc func copyPath(_ sender: Any?) { copyText(subjects.map(\.path), "Path") }
    @objc func copyShellPath(_ sender: Any?) { copyText(subjects.map { PathFormats.shell($0.path) }, "Shell path", separator: " ") }
    @objc func copyName(_ sender: Any?) { copyText(subjects.map(\.name), "Name") }

    @objc func copyProjectPath(_ sender: Any?) {
        guard let root = projectRoot else { return }
        copyText(subjects.map { PathFormats.relative($0.path, to: root) ?? $0.path }, "Project path")
    }

    /// Relative to the project where there is one, so the link works in its README.
    @objc func copyMarkdown(_ sender: Any?) {
        copyText(subjects.map { item in
            PathFormats.markdown(name: item.name, destination: projectRoot.flatMap { PathFormats.relative(item.path, to: $0) } ?? item.path)
        }, "Markdown link")
    }

    @objc func copyGitHubLink(_ sender: Any?) {
        checkGitHub { [weak self] in
            guard let self, subjects.count == 1 else { return }
            switch gitHub.answer(for: subjects[0].path) {
            case .success(let link): copyText([link], "GitHub link")
            case .failure(let reason): list.pathBar.flash(reason.text)
            case nil: break
            }
        }
    }

    /// Sent by the menu as it opens.
    @objc func checkGitHubLink(_ sender: Any?) {
        checkGitHub { (sender as? NSMenu)?.update() }
    }

    func checkGitHub(then: @escaping () -> Void) {
        guard subjects.count == 1, let item = subjects.first else { return then() }
        Task {
            let answer = await GitHubAnswer.ask(for: item)
            // The selection may have moved on meanwhile.
            guard subjects.map(\.path) == [item.path] else { return }
            gitHub = answer
            then()
        }
    }

    func copyingObstacle(to action: Selector) -> String? {
        if action == #selector(copyProjectPath) { return projectRoot == nil ? "Not in a project" : nil }
        guard action == #selector(copyGitHubLink) else { return nil }
        guard subjects.count == 1 else { return "Select one item" }
        // Not asked yet is no reason: asking takes git a moment, and copying asks again.
        if case .failure(let reason) = gitHub.answer(for: subjects[0].path) { return reason.text }
        return nil
    }
}

/// What git said about one file's place on GitHub. It is never given for another file.
struct GitHubAnswer {
    private var last: (path: String, result: Result<String, GitHubLink.Reason>)?

    func answer(for path: String) -> Result<String, GitHubLink.Reason>? { last?.path == path ? last?.result : nil }

    static func ask(for item: FileItem) async -> GitHubAnswer {
        let path = item.path, isFolder = item.isFolder
        // May wait for git, so on a queue of its own and not among the threads all tasks share.
        let result = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: GitHubLink.make(for: path, isFolder: isFolder)) }
        }
        var answer = GitHubAnswer()
        answer.last = (path, result)
        return answer
    }
}
