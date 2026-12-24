/// What dropping files should do. Finder's rule: move within a disk, copy between disks.
public enum DropRule {
    public enum Action: Sendable, Equatable { case copy, move }

    /// - Parameters:
    ///   - canCopy, canMove: what the source and the pressed keys allow. Option leaves only copy, Command only move.
    ///   - sameDisk: nil while it is not known yet. Then copy, which can do no harm.
    public static func action(for sources: [String], onto folder: String, canCopy: Bool, canMove: Bool, sameDisk: Bool?) -> Action? {
        guard !sources.isEmpty else { return nil }
        // Not onto itself, nor into itself.
        guard !sources.contains(where: { folder == $0 || folder.hasPrefix($0 + "/") }) else { return nil }
        let action: Action? = switch (canCopy, canMove) {
        case (true, true): sameDisk == true ? .move : .copy
        case (true, false): .copy
        case (false, true): .move
        case (false, false): nil
        }
        // Moving things to where they already are is not an action.
        if action == .move, sources.allSatisfy({ PathTools.parent(of: $0) == folder }) { return nil }
        return action
    }
}
