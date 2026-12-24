import Foundation
import Testing
@testable import FXCore

/// Uses the real Trash for one clearly named file, so it only runs when asked:
/// `FXER_REAL_TRASH=1 scripts/test.sh --filter RealTrash`. Undo takes the file out again.
@Suite struct RealTrashTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FXER_REAL_TRASH"] != nil))
    func thereAndBack() throws {
        let temp = try TempFolder()
        let name = "FXer trash test - safe to delete.txt"
        try Data("hello".utf8).write(to: URL(filePath: temp.path + "/" + name))
        let ops = FileOperations()
        let outcome = ops.perform(.trash([temp.path + "/" + name]))
        #expect(outcome.failures.isEmpty)
        #expect(!Disk.exists(temp.path + "/" + name))
        guard case .trashed(_, let inTrash, _)? = outcome.record.steps.first else { Issue.record("no step"); return }
        #expect(inTrash.contains("/.Trash/"))
        #expect(ops.revert(outcome.record).failure == nil)
        #expect(try String(contentsOfFile: temp.path + "/" + name, encoding: .utf8) == "hello")
        #expect(!Disk.exists(inTrash))
    }
}
