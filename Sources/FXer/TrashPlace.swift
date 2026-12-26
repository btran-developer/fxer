import AppKit
import FXCore

/// The Trash as a place, and emptying it.
///
/// Every file goes there through `Trash`, never by a plain move, so that it can be put back.
enum TrashPlace {
    /// Test runs never look at the real one: theirs is a folder of their own, or none at all.
    static var path = Settings.isEphemeral ? NSTemporaryDirectory() + "fxer-no-trash" : NSHomeDirectory() + "/.Trash"
    /// The self-test brings a pretend Finder.
    static var emptier: EmptyTrash? = Settings.isEphemeral ? nil : .system
    /// Answers for a person in the self-test.
    static var scriptedAnswer: ((EmptyTrash.Question) -> EmptyTrash.Question.Button)?
    static var scriptedReport: ((String) -> Void)?
    private static var isBusy = false
    static var obstacle: String? { isBusy ? "The Trash is being emptied" : nil }

    /// What moves into the Trash like into any folder would lose the way back. Nil when it makes no sense.
    static func proper(_ request: Request) -> Request? {
        switch request {
        case .move(let paths, to: path): .trash(paths)
        case .copy(_, let folder) where contains(folder), .move(_, let folder) where contains(folder): nil
        case .trash(let paths) where paths.contains(where: contains): nil
        case .extract(let paths, _) where paths.contains(where: contains), .compress(let paths) where paths.contains(where: contains): nil
        default: request
        }
    }

    /// Whether it is the Trash or something in it.
    static func contains(_ other: String) -> Bool { other == path || other.hasPrefix(path + "/") }

    static func openInFinder() {
        NSWorkspace.shared.open([URL(filePath: path)], withApplicationAt: URL(filePath: "/System/Library/CoreServices/Finder.app"), configuration: .init(), completionHandler: nil)
    }

    // MARK: Emptying

    /// Only ever because somebody chose Empty Trash. `say` gets what there is to say when it needs no answer.
    static func empty(in window: NSWindow, say: @escaping (String, Bool) -> Void) async {
        guard !isBusy, let emptier else { return }
        isBusy = true
        defer { isBusy = false }
        if scriptedAnswer == nil { guard await mayAskFinder(window) else { return } }
        say("Asking Finder what is in the Trash…", false)
        do {
            var isAgain = false, contents = try await inBackground { try emptier.look() }
            while true {
                guard let question = emptier.question(about: contents, again: isAgain) else { return say("The Trash is empty already", false) }
                guard let consent = question.answered(await ask(question, in: window)) else { return }
                do {
                    let outcome = try await OperationCenter.shared.during("Emptying the Trash") { try emptier.empty(consent) }
                    OperationCenter.shared.onFilesChanged()
                    if let message = outcome.message { await tell("Not everything could be deleted.", message, in: window) } else { say("The Trash is empty", true) }
                    return
                } catch EmptyTrash.Failure.changed(let now) {
                    // More is in there than was agreed to, so the same question with the new numbers.
                    contents = now
                    isAgain = true
                }
            }
        } catch EmptyTrash.Failure.notAllowed {
            await refused(in: window)
        } catch {
            await tell("The Trash was not emptied.", (error as? EmptyTrash.Failure)?.message ?? error.localizedDescription, in: window)
        }
    }

    private static func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in DispatchQueue.global(qos: .userInitiated).async { continuation.resume(with: Result(catching: work)) } }
    }

    private enum Permission { case given, refused, open }

    /// Asks macOS without anything showing up.
    @concurrent private static func permission() async -> Permission {
        let finder = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        return switch AEDeterminePermissionToAutomateTarget(finder.aeDesc, typeWildCard, typeWildCard, false) {
        case noErr: .given
        case OSStatus(errAEEventNotPermitted): .refused
        default: .open
        }
    }

    /// macOS asks once whether FXer may control Finder. What for is said before, so that its question is no surprise.
    private static func mayAskFinder(_ window: NSWindow) async -> Bool {
        switch await permission() {
        case .given: return true
        case .refused: await refused(in: window); return false
        case .open: break
        }
        let alert = NSAlert()
        alert.messageText = "Finder empties the Trash for FXer."
        alert.informativeText = "So macOS will now ask whether FXer may control Finder, which FXer uses for nothing else."
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        return await alert.beginSheetModal(for: window) == .alertFirstButtonReturn
    }

    private static func refused(in window: NSWindow) async {
        if let scriptedReport { return scriptedReport(EmptyTrash.Failure.notAllowed.message) }
        let alert = NSAlert()
        alert.messageText = "FXer may not ask Finder to empty the Trash."
        alert.informativeText = "You can allow it in System Settings, under Privacy & Security ▸ Automation. Or empty the Trash in Finder."
        alert.addButton(withTitle: "Open Trash in Finder")
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        switch await alert.beginSheetModal(for: window) {
        case .alertFirstButtonReturn: openInFinder()
        case .alertSecondButtonReturn: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
        default: break
        }
    }

    static func alert(for question: EmptyTrash.Question) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = question.title
        alert.informativeText = question.message
        // Called Cancel, it gets only Escape from AppKit. Return should be as safe.
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\r"
        let empty = alert.addButton(withTitle: question.emptyTitle)
        empty.hasDestructiveAction = true
        empty.keyEquivalent = ""
        return alert
    }

    private static func ask(_ question: EmptyTrash.Question, in window: NSWindow) async -> EmptyTrash.Question.Button {
        if let scriptedAnswer { return scriptedAnswer(question) }
        let alert = alert(for: question)
        // A button has one key, and Cancel has Return already.
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53, event.window === alert.window else { return event }
            window.endSheet(alert.window, returnCode: .alertFirstButtonReturn)
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        return await alert.beginSheetModal(for: window) == .alertSecondButtonReturn ? .empty : .cancel
    }

    private static func tell(_ title: String, _ text: String, in window: NSWindow) async {
        if let scriptedReport { return scriptedReport(text) }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        await alert.beginSheetModal(for: window)
    }
}
