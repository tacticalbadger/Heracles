import Foundation
import HeraclesCore

/// Choosing a folder, the question asked when it holds another library,
/// its answers, and stopping, as the design's "Choosing" and "A different
/// library" set them out.
///
/// Nothing is written to the folder, and the choice is not kept, until it
/// is certain. Everything that touches the folder runs on the round's own
/// queue; the joins run on the main thread after the editors have handed
/// over, as the round's do.
extension LibraryFolderSync {
    enum Answer { case addMine, useThat, cancel }

    /// What choosing `folder` leads to. Carries out everything but `.ask` and `.needsAnEmptyFolder`, which it returns for the sheet to show.
    func choose(_ chosen: URL) async -> FolderChoice {
        isBusy = true
        defer { isBusy = false }
        let wasWatching = watching
        stopWatching()
        await untilNoRoundRuns()
        let before = state

        var turns = 0
        while true {
            guard case let (choice, look)? = await decide(chosen) else {
                // The folder could not be looked at. It is used all the
                // same: the round says it cannot be reached, and judges
                // what it holds once it can.
                await carryOut(chosen, madeInside: nil)
                return .join(chosen)
            }
            let inside = { (used: URL) in used == chosen ? nil : used }
            switch choice {
            case .ask(let folder):
                pending = Pending(folder: folder, madeInside: inside(folder))
                if wasWatching { start() }
                return choice
            case .needsAnEmptyFolder:
                if wasWatching { start() }
                return choice
            case .write(let folder):
                let store = model.store
                let device = device
                await queue.run {
                    _ = try? store.folderBegin(device: device)
                    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                }
                await carryOut(folder, madeInside: inside(folder))
                return choice
            case .join(let folder):
                await carryOut(folder, madeInside: inside(folder))
                return choice
            case .takeTheirs(let folder):
                // This Mac's library was never used: what `folderUse` sets
                // aside holds nothing of the person's, and is not shown.
                var ahead = false
                if let copy = look.copy {
                    show(.takingIn)
                    await model.flushEditors()
                    let device = device
                    let used = try? changes.ignoring { try model.store.folderUse(path: copy, device: device) }
                    ahead = used?.join.ahead ?? false
                }
                await carryOut(folder, madeInside: inside(folder)) {
                    self.lastJoined = look.file?.fileId
                    self.owesTheFolder = ahead
                }
                return choice
            case .writeOver(let folder):
                show(.saving)
                if let written = await writeOver(folder, expecting: look.mark) {
                    await carryOut(folder, madeInside: inside(folder)) {
                        self.seen = written.mark
                        self.lastWritten = written.fileID
                    }
                    return choice
                }
                // The folder's file changed since it was looked at: the
                // choice is made again from a fresh look, not forced.
                show(before)
                turns += 1
                if turns > Self.turnsBack {
                    // Used, and left to the round, which writes over
                    // nothing that is another library's.
                    await carryOut(folder, madeInside: inside(folder))
                    return .join(folder)
                }
            }
        }
    }

    /// The answer to `.ask`, or to the state `.different`.
    func answer(_ answer: Answer) async {
        let target: URL
        let madeInside: URL?
        let wasPending = pending != nil
        if let pending {
            target = pending.folder
            madeInside = pending.madeInside
        } else if case .different = state, let folder {
            target = folder
            madeInside = self.madeInside
        } else {
            return
        }
        guard answer != .cancel else {
            if wasPending { pending = nil } else { stop() }
            return
        }

        isBusy = true
        defer { isBusy = false }
        let wasWatching = watching
        stopWatching()
        await untilNoRoundRuns()
        pending = nil

        let store = model.store
        let device = device
        let core = core
        do {
            guard let privateFolder = model.privateFolder else {
                throw CoreError.Io(message: "The library's private folder could not be made.")
            }
            let (look, libraryID, formerIDs) = try await queue.run {
                (
                    try core.look(target.path, privateFolder.path, nil, true), try store.folderLibraryId(),
                    try store.folderFormerIds()
                )
            }
            let mine: (String?) -> Bool = { id in id.map { $0 == libraryID || formerIDs.contains($0) } ?? false }
            guard let file = look.file, file.state == .good, !mine(file.libraryId), let copy = look.copy else {
                // The folder no longer holds another library: it is used,
                // and the round judges what it holds.
                await carryOut(target, madeInside: madeInside)
                return
            }

            show(.takingIn)
            await model.flushEditors()
            // Strays of this library, or of one it was before, are joined
            // first, so that the answer covers them too.
            var strays: [URL] = []
            for stray in look.strays where stray.file.state == .good && mine(stray.file.libraryId) {
                _ = try changes.ignoring { try core.join(stray.copy, device) }
                strays.append(target.appendingPathComponent(stray.name))
            }
            var setAside: URL?
            let joined: JoinReport
            switch answer {
            case .addMine:
                joined = try changes.ignoring { try store.folderAddTo(path: copy, device: device) }
            case .useThat:
                let report = try changes.ignoring { try store.folderUse(path: copy, device: device) }
                setAside = URL(fileURLWithPath: report.setAside)
                joined = report.join
            case .cancel:
                return
            }
            // What this Mac holds that the folder's file lacks is written by the round.
            let ahead = joined.ahead || !strays.isEmpty
            await carryOut(target, madeInside: madeInside, setAside: setAside) {
                self.lastJoined = file.fileId
                self.owesTheFolder = ahead
            }

            let outside = outside
            let trashing = strays
            await queue.run {
                for stray in trashing where FileManager.default.fileExists(atPath: stray.path) {
                    try? outside.trash(stray)
                }
            }
        } catch {
            // Nothing was changed on this Mac. A folder already in use
            // carries on as it was; a pending one is let go.
            if wasWatching || !wasPending { start() }
            if case CoreError.Join(let message) = error {
                show(.notJoined(message))
            } else {
                show(.unreachable(since: outside.now()))
            }
        }
    }

    /// Stop using the folder. Nothing in it is touched.
    func stop() {
        stopWatching()
        pending = nil
        use(nil)
        // Clearing the setting only removes two preferences: nothing waits on a disk.
        setting?.folder = nil
        show(.off)
    }

    /// True while the sheet asks its question: of a folder just chosen, or
    /// of the folder in use once it was found to hold another library.
    var isAsking: Bool {
        if pending != nil { return true }
        if case .different = state { return true }
        return false
    }

    // MARK: Carrying out

    /// The table's answer for a chosen folder, and the look at the folder it
    /// names. Nil if the folder could not be looked at.
    private func decide(_ chosen: URL) async -> (FolderChoice, Look)? {
        guard let privateFolder = model.privateFolder else { return nil }
        let store = model.store
        let core = core
        let found = try? await queue.run { () -> (Look, Look?, String?, [String], Bool) in
            let look = try core.look(chosen.path, privateFolder.path, nil, true)
            // The Heracles folder inside is looked at only when the one
            // chosen holds other things and no library. A second look
            // removes the copies the first made.
            var inner: Look?
            if look.mark == nil && look.file == nil && look.others {
                let innerFolder = chosen.appendingPathComponent(FolderChoice.innerName, isDirectory: true)
                var isFolder: ObjCBool = false
                if FileManager.default.fileExists(atPath: innerFolder.path, isDirectory: &isFolder), isFolder.boolValue {
                    inner = try core.look(innerFolder.path, privateFolder.path, nil, true)
                }
            }
            return (look, inner, try store.folderLibraryId(), try store.folderFormerIds(), try store.folderNeverUsed())
        }
        guard case let (look, inner, libraryID, formerIDs, neverUsed)? = found else { return nil }
        let choice = FolderChoice.decide(
            folder: chosen, look: look, inner: inner, libraryID: libraryID, formerIDs: formerIDs, neverUsed: neverUsed)
        return (choice, inner ?? look)
    }

    /// Write this Mac's library over a library never used, if the folder's
    /// file is still the one that was seen. Nil if it was not, or if the
    /// write failed.
    private func writeOver(_ folder: URL, expecting mark: FileMark?) async -> (mark: FileMark, fileID: String)? {
        guard let privateFolder = model.privateFolder else { return nil }
        let store = model.store
        let device = device
        let core = core
        let changes = changes
        let outgoing = privateFolder.appendingPathComponent("outgoing.heracles").path
        return try? await queue.run { () -> (mark: FileMark, fileID: String)? in
            _ = try store.folderBegin(device: device)
            let copyID = try store.folderCopyId(device: device)
            _ = try core.carry(folder.path)
            changes.forget()
            let fileID = try core.writeFile(outgoing, device)
            guard let put = try core.put(outgoing, folder.path, copyID, mark) else { return nil }
            return (put, fileID)
        }
    }

    /// Use the folder: everything remembered of the last is forgotten,
    /// the choice is kept, the rounds start, and one runs now.
    private func carryOut(
        _ folder: URL, madeInside: URL?, setAside: URL? = nil, remembering: () -> Void = {}
    ) async {
        pending = nil
        use(folder, madeInside: madeInside, setAside: setAside)
        remembering()
        if let setting {
            // Making a bookmark can wait on a disk.
            await queue.run { setting.folder = folder }
        }
        start()
        await round()
    }
}
