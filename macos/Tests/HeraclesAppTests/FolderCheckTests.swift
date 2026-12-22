import Foundation
import Testing

@testable import HeraclesApp

/// The folder check's own refusal: its data and library folders must be
/// inside its folder of turns, judged with symbolic links resolved.
@Suite struct FolderCheckTests {
    let copy = "com.heracles.notes.native.folder-check"

    /// A folder of turns with a data folder and a library folder in it, and
    /// a folder outside it. Removed by the caller.
    private func folders() throws -> (root: URL, turns: URL, outside: URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("folder-check-tests-\(UUID().uuidString)", isDirectory: true)
        let turns = root.appendingPathComponent("turns", isDirectory: true)
        let outside = root.appendingPathComponent("outside", isDirectory: true)
        for folder in ["a-data", "library"] {
            try FileManager.default.createDirectory(
                at: turns.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        return (root, turns, outside)
    }

    private func refusal(turns: URL, data: String, library: String) -> String? {
        FolderCheck.refusal(
            arguments: ["Heracles", FolderCheck.argument, "a", turns.path],
            environment: ["HERACLES_DATA_DIR": data, "HERACLES_LIBRARY_FOLDER": library],
            bundleIdentifier: copy)
    }

    @Test func foldersInsideTheFolderOfTurnsAreAccepted() throws {
        let (root, turns, _) = try folders()
        defer { try? FileManager.default.removeItem(at: root) }
        let answer = refusal(
            turns: turns, data: turns.appendingPathComponent("a-data").path,
            library: turns.appendingPathComponent("library").path)
        #expect(answer == nil)
    }

    @Test func aLinkInsideTheFolderOfTurnsThatLeadsOutsideIsRefused() throws {
        let (root, turns, outside) = try folders()
        defer { try? FileManager.default.removeItem(at: root) }
        let link = turns.appendingPathComponent("elsewhere")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)

        let data = refusal(
            turns: turns, data: link.path, library: turns.appendingPathComponent("library").path)
        #expect(data != nil)
        let library = refusal(
            turns: turns, data: turns.appendingPathComponent("a-data").path, library: link.path)
        #expect(library != nil)
    }
}
