import AppKit
import FXCore
import Synchronization

/// Runs file operations in the background, asks about conflicts, and remembers how to undo.
final class OperationCenter {
    static let shared = OperationCenter()
    /// Posted when operations start, progress or end.
    static let didChange = Notification.Name("OperationCenter.didChange")

    struct Active {
        let id = UUID()
        let title: String
        var canStop = true
        let control = OperationControl()
        let started = ContinuousClock.now
    }

    /// The self-test brings its own Trash and answers.
    var trash: any Trash = SystemTrash()
    var scriptedAnswer: ((Conflict) -> Decision)?
    var scriptedReport: ((String) -> Void)?

    #if DEBUG || FXER_TOOLS
    /// While the checks run: what is outside of it stays as it is, whoever asks.
    var ground: Ground?

    private func isRefused(_ outside: [String]?, _ what: String) -> Bool {
        guard let outside, !outside.isEmpty else { return false }
        SelfTest.onRefusal("\(what) was about to change \(outside.prefix(3).joined(separator: ", "))")
        return true
    }
    #endif

    /// Right after files were changed, before whoever asked for it is told. The app has every window look again.
    var onFilesChanged: () -> Void = {}

    private(set) var active: [Active] = []
    private(set) var ledger = UndoLedger() { didSet { save() } }
    /// Nil in test runs, unless they bring their own.
    var store: UndoStore?
    private let saving = DispatchQueue(label: "dev.btran.fxer.undo", qos: .utility)
    /// Answers for a person in the self-test.
    var scriptedConfirmation: ((OperationRecord) -> Bool)?
    private(set) var isReverting = false
    private var ticker: Task<Void, Never>?
    private let queue = DispatchQueue(label: "dev.btran.fxer.operations", qos: .userInitiated, attributes: .concurrent)

    /// What deserves a progress bar: only what already takes a while.
    var visible: [Active] { active.filter { ContinuousClock.now - $0.started > .milliseconds(500) } }

    // MARK: Keeping undo

    func restore(from store: UndoStore) {
        self.store = store
        Task {
            let found = await withCheckedContinuation { continuation in saving.async { continuation.resume(returning: store.load()) } }
            // Whatever was done meanwhile counts more.
            if ledger.undo.isEmpty, ledger.redo.isEmpty { ledger = found }
        }
    }

    private func save() {
        guard let store else { return }
        let ledger = ledger
        saving.async { store.save(ledger) }
    }

    /// Before quitting: the last save may still be under way.
    func finishSaving() { saving.sync {} }

    /// Something from before FXer was quit may be long forgotten, so its undoing gets a question.
    private func confirm(_ record: OperationRecord, in window: NSWindow?) async -> Bool {
        if let scriptedConfirmation { return scriptedConfirmation(record) }
        let alert = NSAlert()
        alert.messageText = "Undo \(record.name)?"
        alert.informativeText = "That was \(record.date.formatted(.relative(presentation: .named))), before FXer was last quit."
        alert.addButton(withTitle: "Undo")
        alert.addButton(withTitle: "Cancel")
        return await present(alert, in: window) == .alertFirstButtonReturn
    }

    // MARK: Running

    func run(_ request: Request, in window: NSWindow?, reportsFailures: Bool = true, done: ((FileOperations.Outcome) -> Void)? = nil) {
        #if DEBUG || FXER_TOOLS
        if isRefused(ground?.outside(request), Self.title(of: request)) { return }
        #endif
        let operation = begin(Self.title(of: request))
        let operations = FileOperations(trash: trash)
        let resolve = resolver(for: window)
        Task {
            let outcome = await inBackground { operations.perform(request, control: operation.control, resolve: resolve) }
            end(operation)
            ledger.add(outcome.record)
            if !outcome.record.isEmpty { Places.forgetSteps() }
            onFilesChanged()
            done?(outcome)
            // Never both at once: what went wrong comes first, and then nothing was left out that matters more.
            if reportsFailures, outcome.failures.isEmpty { report(outcome.leftOut.map { $0 + "." }, title: "Extracted, but some things were left out to keep your files safe:", in: window) }
            if reportsFailures { report(outcome.failures.map(\.error.message), title: "Some items were left as they were.", in: window) }
        }
    }

    /// Something that is not a change of files, and can't be stopped half way, but should be seen while it lasts.
    func during<T: Sendable>(_ title: String, _ work: @escaping @Sendable () throws -> T) async throws -> T {
        let operation = begin(title, canStop: false)
        defer { end(operation) }
        return try await inBackground { Result(catching: work) }.get()
    }

    func undo(in window: NSWindow?) {
        guard let next = ledger.undo.last, !isReverting else { return }
        #if DEBUG || FXER_TOOLS
        if isRefused(ground?.outside(next), "Undo") { return }
        #endif
        guard next.isEarlier else { return revert(ledger.takeUndo(), wasUndo: true, in: window) }
        isReverting = true
        Task {
            let isWanted = await confirm(next, in: window)
            isReverting = false
            // Something else may have been done while the question was open.
            if isWanted, ledger.undo.last == next { revert(ledger.takeUndo(), wasUndo: true, in: window) }
        }
    }

    func redo(in window: NSWindow?) {
        #if DEBUG || FXER_TOOLS
        if let next = ledger.redo.last, isRefused(ground?.outside(next), "Redo") { return }
        #endif
        revert(ledger.takeRedo(), wasUndo: false, in: window)
    }

    private func revert(_ record: OperationRecord?, wasUndo: Bool, in window: NSWindow?) {
        guard let record, !isReverting else { return }
        isReverting = true
        let operation = begin("\(wasUndo ? "Undoing" : "Redoing") \(record.name)")
        let operations = FileOperations(trash: trash)
        Task {
            let outcome = await inBackground { operations.revert(record, control: operation.control) }
            isReverting = false
            end(operation)
            ledger.finish(outcome, wasUndo: wasUndo)
            onFilesChanged()
            guard let failure = outcome.failure, failure != .cancelled else { return }
            // A step that can't be taken back would block all the older ones for good.
            if outcome.reverted.isEmpty { _ = wasUndo ? ledger.takeUndo() : ledger.takeRedo() }
            report([failure.message], title: "Can’t \(wasUndo ? "undo" : "redo") \(record.name).", in: window)
        }
    }

    private func inBackground<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in queue.async { continuation.resume(returning: work()) } }
    }

    private func begin(_ title: String, canStop: Bool = true) -> Active {
        let operation = Active(title: title, canStop: canStop)
        active.append(operation)
        if ticker == nil {
            ticker = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    NotificationCenter.default.post(name: Self.didChange, object: nil)
                }
            }
        }
        return operation
    }

    private func end(_ operation: Active) {
        active.removeAll { $0.id == operation.id }
        if active.isEmpty { ticker?.cancel(); ticker = nil }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private static func title(of request: Request) -> String {
        func items(_ paths: [String]) -> String { paths.count == 1 ? "“\(PathTools.name(of: paths[0]))”" : "\(paths.count) items" }
        return switch request {
        case .copy(let paths, _), .duplicate(let paths): "Copying \(items(paths))"
        case .move(let paths, _): "Moving \(items(paths))"
        case .trash(let paths): "Moving \(items(paths)) to the Trash"
        case .rename: "Renaming"
        case .newFolder, .create: "Creating"
        case .compress(let paths): "Compressing \(items(paths))"
        case .extract(let paths, _): "Extracting \(items(paths))"
        case .putBack(let kept): "Discarding \(kept.count == 1 ? "1 change" : "\(kept.count) changes")"
        case .discardLines: "Discarding lines"
        case .setLocked, .setPermissions, .setOpener: "Changing"
        }
    }

    #if DEBUG || FXER_TOOLS
    /// As if FXer had been quit and opened again.
    func startOver() {
        finishSaving()
        let store = store
        self.store = nil
        ledger = UndoLedger()
        if let store { restore(from: store) }
    }

    /// For a picture of the progress strip.
    func addSample() {
        let sample = begin("Copying “photos”")
        sample.control.showSample()
    }
    #endif

    // MARK: Asking

    /// One answer, given on the main thread and waited for on the operation's.
    private nonisolated final class Answer: Sendable {
        let decision = Mutex(Decision(.cancel))
        let isGiven = DispatchSemaphore(value: 0)
    }

    /// Called on the operation's own thread, which waits there for the answer.
    private func resolver(for window: NSWindow?) -> FileOperations.Resolver {
        { [weak window] conflict in
            let answer = Answer()
            DispatchQueue.main.async {
                Task { @MainActor in
                    let decision = await OperationCenter.shared.ask(conflict, in: window)
                    answer.decision.withLock { $0 = decision }
                    answer.isGiven.signal()
                }
            }
            answer.isGiven.wait()
            return answer.decision.withLock { $0 }
        }
    }

    private func ask(_ conflict: Conflict, in window: NSWindow?) async -> Decision {
        if let scriptedAnswer { return scriptedAnswer(conflict) }
        let alert = NSAlert()
        alert.messageText = "“\(conflict.name)” already exists in this folder."
        alert.informativeText = Self.describe(conflict)
        // Keep Both is first, so Return does the thing that changes nothing that exists.
        var choices: [(String, Resolution)] = [("Keep Both", .keepBoth)]
        if conflict.canMerge { choices.append(("Merge Folders", .merge)) }
        choices += [("Replace", .replace), ("Skip", .skip), ("Cancel", .cancel)]
        for (title, _) in choices { alert.addButton(withTitle: title) }
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = conflict.canMerge ? "Do the same for all folders" : "Do the same for all conflicts like this"
        let response = await present(alert, in: window)
        let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        // Anything unexpected, such as the window closing, stops rather than guesses.
        let choice = choices.indices.contains(index) ? choices[index].1 : .cancel
        return Decision(choice, appliesToAll: alert.suppressionButton?.state == .on)
    }

    private static func describe(_ conflict: Conflict) -> String {
        func line(_ label: String, _ side: Conflict.Side, isNewer: Bool) -> String {
            let amount = side.size.map { $0.formatted(.byteCount(style: .file)) }
                ?? side.itemCount.map { $0 == 1 ? "folder with 1 item" : "folder with \($0) items" } ?? "folder"
            let date = side.modified.formatted(date: .abbreviated, time: .shortened)
            return "\(label): \(amount), changed \(date)\(isNewer ? " (newer)" : "")"
        }
        let incoming = conflict.incoming, existing = conflict.existing
        return line("Existing", existing, isNewer: existing.modified > incoming.modified) + "\n"
            + line("Incoming", incoming, isNewer: incoming.modified > existing.modified)
            + "\n\nReplace moves the existing one to the Trash."
    }

    private func report(_ messages: [String], title: String, in window: NSWindow?) {
        guard !messages.isEmpty else { return }
        let shown = messages.prefix(5).joined(separator: "\n") + (messages.count > 5 ? "\n…and \(messages.count - 5) more." : "")
        if let scriptedReport { return scriptedReport(shown) }
        let alert = NSAlert()
        alert.messageText = messages.count == 1 && title.hasPrefix("Some") ? messages[0] : title
        alert.informativeText = alert.messageText == title ? shown : ""
        Task { _ = await present(alert, in: window) }
    }

    private func present(_ alert: NSAlert, in window: NSWindow?) async -> NSApplication.ModalResponse {
        // The window may have been closed since, and a sheet on it would never be seen.
        guard let window = window?.isVisible == true ? window : NSApp.mainWindow else { return alert.runModal() }
        return await alert.beginSheetModal(for: window)
    }
}
