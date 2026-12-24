/// What an operation did, precisely enough to take it back.
public struct OperationRecord: Sendable, Equatable {
    enum Step: Sendable, Equatable {
        /// Something new is here. Taking it back means the Trash.
        case appeared(path: String, fingerprint: Int?)
        case trashed(path: String, inTrash: String, stamp: Stamp)
        case moved(from: String, to: String, stamp: Stamp)
    }

    /// For the menu, after "Undo" or "Redo": `Move of 3 Items`.
    public let name: String
    var steps: [Step]

    public var isEmpty: Bool { steps.isEmpty }
}

/// What can be undone and redone, newest last. One for the whole app, as in Finder.
public struct UndoLedger: Sendable {
    public private(set) var undo: [OperationRecord] = []
    public private(set) var redo: [OperationRecord] = []

    public init() {}

    public mutating func add(_ record: OperationRecord) {
        guard !record.steps.isEmpty else { return }
        undo.append(record)
        if undo.count > 100 { undo.removeFirst() }
        redo = []
    }

    public mutating func takeUndo() -> OperationRecord? { undo.popLast() }
    public mutating func takeRedo() -> OperationRecord? { redo.popLast() }

    /// Files both halves of a revert: what was taken back, and what (after a failure) was not.
    public mutating func finish(_ outcome: FileOperations.RevertOutcome, wasUndo: Bool) {
        if !outcome.reverted.steps.isEmpty { if wasUndo { redo.append(outcome.reverted) } else { undo.append(outcome.reverted) } }
        if !outcome.remaining.steps.isEmpty { if wasUndo { undo.append(outcome.remaining) } else { redo.append(outcome.remaining) } }
    }
}
