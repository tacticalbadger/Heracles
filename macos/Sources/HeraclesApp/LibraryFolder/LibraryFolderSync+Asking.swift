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

    /// What came of an answer, for the sheet to say.
    enum Answered: Equatable {
        /// Carried out, or cancelled.
        case done
        /// It could not be done. The question still waits, and the folder
        /// was left as it was.
        case failed
        /// The folder no longer held another library with notes: what the
        /// table said of it was done instead.
        case chose(FolderChoice)
    }

    /// What choosing `folder` leads to. Carries out everything but `.ask`, `.needsAnEmptyFolder` and `.cannotBeReached`, which it returns for the sheet to show.
    /// Nil, and nothing is started, while a choice or an answer is already being carried out.
    func choose(_ chosen: URL) async -> FolderChoice? {
        // A second open panel, or another window's sheet, waits its turn.
        guard !isBusy else { return nil }
        // A trial run uses only the folder it was started with.
        guard !trial || chosen.standardizedFileURL.path == trialFolder?.standardizedFileURL.path else {
            return .cannotBeReached(chosen)
        }
        isBusy = true
        sheetClosedWhileBusy = false
        defer { isBusy = false }
        let wasWatching = watching
        stopWatching()
        await untilNoRoundRuns()
        let choice = await choosing(chosen, decided: nil, wasWatching: wasWatching, before: state)
        forgetIfNobodyIsAsked(choice)
        return choice
    }

    /// Begin, at launch. An ordinary run starts the rounds on the folder it
    /// was given. A trial run chooses its one folder, so that the design's
    /// table is applied to it: it is not waited for, and a question that
    /// comes of it is left waiting. The task is returned for a test to await.
    @discardableResult
    func launch() -> Task<Void, Never>? {
        guard let folder else { return nil }
        guard trial else {
            start()
            return nil
        }
        return Task {
            // A folder that cannot be reached now is used all the same: the
            // rounds try again, and the state says so.
            if case .cannotBeReached = await self.choose(folder) { self.start() }
        }
    }

    /// The answer to `.ask`, or to the state `.different`. A trial run's answers are for its one folder, the only one it can have chosen.
    @discardableResult
    func answer(_ answer: Answer) async -> Answered {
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
            return .done
        }
        guard answer != .cancel else {
            if wasPending {
                pending = nil
                owedByAChoiceThatCameToNothing()
            } else {
                stop()
            }
            return .done
        }

        isBusy = true
        sheetClosedWhileBusy = false
        defer { isBusy = false }
        let wasWatching = watching
        stopWatching()
        await untilNoRoundRuns()
        let before = state
        /// Nothing was done. The question still waits; a folder in use goes
        /// on as it was, and with none the state is off.
        func failed(_ why: String) -> Answered {
            folderLog.error(
                "an answer (\(String(describing: answer), privacy: .public)) came to nothing: \(why, privacy: .public)")
            owedByAChoiceThatCameToNothing()
            show(self.folder == nil ? .off : before)
            if wasWatching { start() }
            return .failed
        }

        // The folder is looked at again, and the table applied again to
        // what it holds now: the folder that was chosen is the one the
        // library was to be made inside, if it was.
        let chosen = madeInside.map { $0.deletingLastPathComponent() } ?? target
        guard let decision = await decide(chosen) else {
            return failed("the folder, or what the table needs of this Mac's library, could not be read")
        }
        let folder: URL
        switch decision.choice {
        case .ask(let asked):
            folder = asked
        case .takeTheirs(let named) where answer == .addMine:
            // An answer to add is carried out as one, even when this Mac's
            // library now counts as never used: it is never turned into a
            // replacement.
            folder = named
        default:
            pending = nil
            let choice = await choosing(chosen, decided: decision, wasWatching: wasWatching, before: before)
            forgetIfNobodyIsAsked(choice)
            return .chose(choice)
        }
        guard let file = decision.look.file, let copy = decision.look.copy else {
            return failed("the folder's library file could not be copied out")
        }

        let device = await thisMac()
        show(.takingIn)
        await model.flushEditors()
        let store = model.store
        let core = core
        var strays: [URL] = []
        var setAside: URL?
        let joined: JoinReport
        do {
            // Strays of this library, or of one it was before, are joined
            // first, so that the answer covers them too.
            for stray in decision.look.strays where stray.file.state == .good && decision.isMine(stray.file.libraryId) {
                _ = try changes.ignoring { try core.join(stray.copy, device) }
                strays.append(folder.appendingPathComponent(stray.name))
            }
            switch answer {
            case .addMine:
                joined = try changes.ignoring { try store.folderAddTo(path: copy, device: device) }
            case .useThat:
                let report = try changes.ignoring { try store.folderUse(path: copy, device: device) }
                setAside = URL(fileURLWithPath: report.setAside)
                joined = report.join
            case .cancel:
                return .done
            }
        } catch {
            return failed(String(describing: error))
        }
        // What this Mac holds that the folder's file lacks is written by the round.
        let ahead = joined.ahead || !strays.isEmpty
        await carryOut(folder, madeInside: folder == chosen ? nil : folder, setAside: setAside) {
            self.lastJoined = file.fileId
            self.owesTheFolder = ahead
        }

        // The strays go to the Trash only once the folder's file holds what
        // they held. Otherwise a later round joins them again, which changes
        // nothing, and trashes them once it has written.
        guard case .upToDate = state else { return .done }
        let outside = outside
        let trashing = strays
        await queue.run {
            for stray in trashing where FileManager.default.fileExists(atPath: stray.path) {
                try? outside.trash(stray)
            }
        }
        return .done
    }

    /// Stop using the folder. Nothing in it is touched, and a round under
    /// way touches nothing more.
    func stop() {
        guard !trial else { return }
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

    // MARK: What the sheet may offer

    /// Whether the question's answers can be given now.
    var canAnswer: Bool { !isBusy }
    /// Whether Cancel can be clicked. Never in a trial, where it would do nothing.
    var canCancel: Bool { !isBusy && !trial }
    /// Whether Choose Folder… and Stop Using This Folder can be clicked.
    var canChoose: Bool { !isBusy && !trial }

    /// The sheet was shown.
    func sheetOpened() {
        sheetClosedWhileBusy = false
    }

    /// The sheet was put away. A question that comes of a choice still
    /// being made is not left waiting where no one sees it.
    func sheetClosed() {
        if isBusy { sheetClosedWhileBusy = true }
    }

    // MARK: Carrying out

    /// What the table said of a folder, the look at the folder it names,
    /// and what this Mac's library is.
    private struct Decision {
        var choice: FolderChoice
        var look: Look
        var libraryID: String?
        var formerIDs: [String]

        /// True if a library of that id is this one, now or before.
        func isMine(_ id: String?) -> Bool {
            id.map { $0 == libraryID || formerIDs.contains($0) } ?? false
        }
    }

    /// Apply the table to `chosen`, or take what `decided` says of it, and
    /// carry that out. A refused write over a library never used is decided
    /// again from a fresh look. Whenever a step fails nothing is kept, and a
    /// folder in use goes on as before.
    private func choosing(
        _ chosen: URL, decided: Decision?, wasWatching: Bool, before: State
    ) async -> FolderChoice {
        /// Nothing was kept or written.
        func nothingDone(_ choice: FolderChoice, _ why: String) -> FolderChoice {
            folderLog.notice(
                "choosing a folder (\(chosen.lastPathComponent, privacy: .public)) came to nothing: \(why, privacy: .public)")
            owedByAChoiceThatCameToNothing()
            show(before)
            if wasWatching { start() }
            return choice
        }
        let inside = { (used: URL) in used == chosen ? nil : used }
        let device = await thisMac()
        var next = decided
        var refusals = 0
        while true {
            let decision: Decision
            if let decided = next {
                decision = decided
                next = nil
            } else {
                guard let fresh = await decide(chosen) else {
                    return nothingDone(
                        .cannotBeReached(chosen), "the folder, or what the table needs of this Mac's library, could not be read")
                }
                decision = fresh
            }
            let look = decision.look
            switch decision.choice {
            case .ask(let folder):
                pending = Pending(folder: folder, madeInside: inside(folder))
                return nothingDone(decision.choice, "it holds another library with notes: the question waits for an answer")
            case .needsAnEmptyFolder, .cannotBeReached:
                return nothingDone(decision.choice, "it holds other things, and so does the Heracles folder inside it")
            case .write(let folder):
                let store = model.store
                do {
                    try await queue.run {
                        _ = try store.folderBegin(device: device)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    }
                } catch {
                    return nothingDone(.cannotBeReached(chosen), String(describing: error))
                }
                await carryOut(folder, madeInside: inside(folder))
                return decision.choice
            case .join(let folder):
                await carryOut(folder, madeInside: inside(folder))
                return decision.choice
            case .takeTheirs(let folder):
                // This Mac's library was never used: what `folderUse` sets
                // aside holds nothing of the person's, and is not shown.
                guard let copy = look.copy else {
                    return nothingDone(.cannotBeReached(chosen), "the folder's library file could not be copied out")
                }
                show(.takingIn)
                await model.flushEditors()
                let used: UseReport
                do {
                    // Read again now, with nothing awaited between this and
                    // the replacing: something saved since the look makes
                    // the library used, and then the person is asked.
                    guard try model.store.folderNeverUsed() else {
                        pending = Pending(folder: folder, madeInside: inside(folder))
                        return nothingDone(
                            .ask(folder), "this Mac's library was used meanwhile: the question waits for an answer")
                    }
                    used = try changes.ignoring { try model.store.folderUse(path: copy, device: device) }
                } catch {
                    return nothingDone(.cannotBeReached(chosen), String(describing: error))
                }
                await carryOut(folder, madeInside: inside(folder)) {
                    self.lastJoined = look.file?.fileId
                    self.owesTheFolder = used.join.ahead
                }
                return decision.choice
            case .writeOver(let folder):
                show(.saving)
                let written: (mark: FileMark, fileID: String, number: UInt64?)?
                do {
                    written = try await writeOver(folder, expecting: look.mark, device: device)
                } catch {
                    // An error is not a refusal: nothing is kept.
                    return nothingDone(.cannotBeReached(chosen), String(describing: error))
                }
                guard let written else {
                    // The folder's file changed since it was looked at: the
                    // choice is made again from a fresh look, not forced.
                    refusals += 1
                    if refusals > Self.turnsBack {
                        return nothingDone(.cannotBeReached(chosen), "the folder's file kept changing under the write")
                    }
                    show(before)
                    continue
                }
                await carryOut(folder, madeInside: inside(folder)) {
                    // As the round's own write: the mark is this file's only
                    // if it is the same file on the disk.
                    self.seen = written.mark.number == written.number ? written.mark : nil
                    self.lastWritten = written.fileID
                }
                return decision.choice
            }
        }
    }

    /// A question, or a word about the folder, that comes of a choice made
    /// while the sheet was put away is forgotten, as Cancel forgets it.
    /// A choice or an answer that did not take a new folder into use may
    /// have written this Mac's library aside, which stamped it and let go of
    /// the word that it had changed. The folder still in use is owed a
    /// write: one more than needed is harmless.
    private func owedByAChoiceThatCameToNothing() {
        if folder != nil { owesTheFolder = true }
    }

    /// A trial's question is its driver's to answer, and is kept.
    private func forgetIfNobodyIsAsked(_ choice: FolderChoice) {
        guard sheetClosedWhileBusy, !trial else { return }
        switch choice {
        case .ask, .needsAnEmptyFolder, .cannotBeReached: pending = nil
        case .write, .join, .takeTheirs, .writeOver: break
        }
    }

    /// The table's answer for a chosen folder, and the look at the folder it
    /// names. Nil if the folder could not be looked at, or if what the
    /// table needs of this Mac's library could not be read.
    private func decide(_ chosen: URL) async -> Decision? {
        isLooking = true
        defer { isLooking = false }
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
        return Decision(choice: choice, look: inner ?? look, libraryID: libraryID, formerIDs: formerIDs)
    }

    /// Write this Mac's library over a library never used, if the folder's
    /// file is still the one that was seen. Nil if it was not: the put was
    /// refused. Throws if the writing failed. This Mac's pictures and PDFs
    /// are carried by the round that follows a put, never before it.
    private func writeOver(
        _ folder: URL, expecting mark: FileMark?, device: Device
    ) async throws -> (mark: FileMark, fileID: String, number: UInt64?)? {
        guard let privateFolder = model.privateFolder else {
            throw CoreError.Io(message: "The library's private folder could not be made.")
        }
        let store = model.store
        let core = core
        let changes = changes
        let outgoing = privateFolder.appendingPathComponent("outgoing.heracles").path
        return try await queue.run { () -> (mark: FileMark, fileID: String, number: UInt64?)? in
            _ = try store.folderBegin(device: device)
            let copyID = try store.folderCopyId(device: device)
            changes.forget()
            let fileID = try core.writeFile(outgoing, device)
            let number = Self.fileNumber(outgoing)
            guard let put = try core.put(outgoing, folder.path, copyID, mark) else { return nil }
            return (put, fileID, number)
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
