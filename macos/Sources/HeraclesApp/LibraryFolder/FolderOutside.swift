import Foundation
import HeraclesCore

/// What a round needs from the Mac, so a test can stand in for it.
struct FolderOutside: Sendable {
    var now: @Sendable () -> Date
    /// Moves a file to the Trash.
    var trash: @Sendable (URL) throws -> Void
    /// iCloud's unresolved versions of the file, each a readable URL.
    var hiddenVersions: @Sendable (URL) -> [URL]
    /// Marks resolved, and removes, the versions of the file named, which
    /// were taken in, and no others: one that came since is left for the
    /// next round.
    var resolveHiddenVersions: @Sendable (_ file: URL, _ versions: [URL]) throws -> Void

    /// The Mac itself: its clock, its Trash and iCloud's versions. Only the
    /// app uses it; a test always stands in for it.
    static let real = FolderOutside(
        now: { Date() },
        trash: { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) },
        hiddenVersions: { url in
            (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map(\.url)
        },
        resolveHiddenVersions: { url, joined in
            let named = Set(joined.map(\.standardizedFileURL))
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
            where named.contains(version.url.standardizedFileURL) {
                version.isResolved = true
                try version.remove()
            }
        })
}

/// The core's calls a round makes, so a test can stand in for one of them.
/// `real(store)` passes each straight through.
struct FolderCore: Sendable {
    var look: @Sendable (_ folder: String, _ privateDir: String, _ seen: FileMark?, _ readAnyway: Bool) throws -> Look
    var join: @Sendable (_ path: String, _ device: Device) throws -> JoinReport
    var writeFile: @Sendable (_ path: String, _ device: Device) throws -> String
    var put: @Sendable (_ file: String, _ folder: String, _ copyID: String, _ expect: FileMark?) throws -> FileMark?
    var carry: @Sendable (_ folder: String) throws -> CarryReport

    static func real(_ store: Store) -> FolderCore {
        FolderCore(
            look: { folder, privateDir, seen, readAnyway in
                try folderLook(folder: folder, privateDir: privateDir, seen: seen, readAnyway: readAnyway)
            },
            join: { path, device in try store.folderJoin(path: path, device: device) },
            writeFile: { path, device in try store.folderWriteFile(path: path, device: device) },
            put: { file, folder, copyID, expect in
                try folderPut(file: file, folder: folder, copyId: copyID, expect: expect)
            },
            carry: { folder in try store.folderCarry(folder: folder) })
    }
}
