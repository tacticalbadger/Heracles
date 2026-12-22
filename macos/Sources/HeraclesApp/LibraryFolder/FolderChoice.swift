import Foundation
import HeraclesCore

/// What to do with a folder that was chosen, by the table in the design's
/// "Choosing". The answer names the folder to use, which is the `Heracles`
/// folder inside the chosen one when that holds other things.
enum FolderChoice: Equatable {
    case write(URL)            // empty or new: this Mac's library goes in
    case join(URL)             // holds this same library
    case takeTheirs(URL)       // holds another, and this Mac's was never used
    case writeOver(URL)        // holds another that was never used, and this Mac has notes
    case ask(URL)              // holds another, and both have notes
    case needsAnEmptyFolder
    /// The folder could not be looked at, or a step before using it failed.
    /// Nothing was kept or written. `decide` never gives it: only choosing does.
    case cannotBeReached(URL)

    /// The folder made inside one that holds other things.
    static let innerName = "Heracles"

    /// `look` is of `folder`; `inner` of its `Heracles` subfolder if there is one, nil if there is none.
    static func decide(
        folder: URL, look: Look, inner: Look?, libraryID: String?, formerIDs: [String], neverUsed: Bool
    ) -> FolderChoice {
        let mine = Mine(libraryID: libraryID, formerIDs: formerIDs, neverUsed: neverUsed)
        if let choice = judge(folder, look, mine) { return choice }
        // The folder holds other things and no library. A Heracles folder
        // is used inside it: made if it is not there, judged by the same
        // table if it is.
        let innerFolder = folder.appendingPathComponent(innerName, isDirectory: true)
        guard let inner else { return .write(innerFolder) }
        return judge(innerFolder, inner, mine) ?? .needsAnEmptyFolder
    }

    /// What this Mac holds.
    private struct Mine {
        var libraryID: String?
        var formerIDs: [String]
        var neverUsed: Bool

        /// True if a library of that id is this one, now or before.
        func isThis(_ id: String) -> Bool {
            id == libraryID || formerIDs.contains(id)
        }
    }

    /// The table for one folder, or nil if it holds other things and no
    /// library.
    private static func judge(_ folder: URL, _ look: Look, _ mine: Mine) -> FolderChoice? {
        guard look.mark != nil || look.file != nil else {
            return look.others ? nil : .write(folder)
        }
        // A file that is newer than this build, or that cannot be read yet,
        // is still a library: the folder is used, and the round shows the
        // state.
        guard let file = look.file, file.state == .good, let theirs = file.libraryId else {
            return .join(folder)
        }
        if mine.isThis(theirs) { return .join(folder) }
        if mine.neverUsed { return .takeTheirs(folder) }
        if file.neverUsed { return .writeOver(folder) }
        return .ask(folder)
    }
}
