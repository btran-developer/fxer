import Foundation

/// What keeps an item from being changed or read.
struct Guard: Sendable, Equatable, Codable {
    var mode: UInt16
    var isLocked: Bool

    init?(_ path: String) {
        guard let stamp = Stamp(path), let mode = Stamp.mode(path) else { return nil }
        self.mode = UInt16(mode)
        isLocked = stamp.flags & UInt32(UF_IMMUTABLE) != 0
    }
}

/// What an operation did, precisely enough to take it back.
public struct OperationRecord: Sendable, Equatable, Codable {
    enum Step: Sendable, Equatable, Codable {
        /// Something new is here. Taking it back means the Trash.
        case appeared(path: String, fingerprint: Int?)
        case trashed(path: String, inTrash: String, stamp: Stamp)
        case moved(from: String, to: String, stamp: Stamp)
        /// The lock or the permissions of an item, and nothing in it.
        case adjusted(path: String, stamp: Stamp, from: Guard, to: Guard)
        /// The note about which app opens a file.
        case opener(path: String, stamp: Stamp, from: [UInt8]?, to: [UInt8]?)
    }

    /// For the menu, after "Undo" or "Redo": `Move of 3 Items`.
    public let name: String
    var steps: [Step]
    public private(set) var date = Date.now
    /// Done before FXer was last quit.
    public internal(set) var isEarlier = false

    init(name: String, steps: [Step]) {
        self.name = name
        self.steps = steps
    }

    private enum CodingKeys: CodingKey { case name, steps, date }

    public var isEmpty: Bool { steps.isEmpty }
}

/// What can be undone and redone, newest last. One for the whole app, as in Finder.
public struct UndoLedger: Sendable {
    public private(set) var undo: [OperationRecord] = []
    public private(set) var redo: [OperationRecord] = []

    public init() {}

    /// What went into the Trash and was not taken back, with its place there.
    public var trashed: [Trashed] {
        undo.flatMap { record in record.steps.compactMap { if case .trashed(let path, let inTrash, let stamp) = $0 { Trashed(path: path, inTrash: inTrash, stamp: stamp, date: record.date) } else { nil } } }
    }

    init(earlier records: [OperationRecord]) {
        undo = records.map { var record = $0; record.isEarlier = true; return record }
    }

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
