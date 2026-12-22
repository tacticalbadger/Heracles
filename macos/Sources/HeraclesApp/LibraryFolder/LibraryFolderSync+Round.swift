import Foundation
import HeraclesCore

/// The round itself: look, take in, write, carry, as the design's "When
/// things happen" sets them out.
extension LibraryFolderSync {
    /// The folder's file is read this often even when it does not look changed.
    static let readEvery: TimeInterval = 10 * 60
    /// An unreadable file is set aside once it has been so this long.
    static let setAsideAfter: TimeInterval = 10 * 60
    /// How many times the write step goes back to look before it leaves the
    /// writing to the next round.
    static let turnsBack = 3

    /// What a look found, and what the round does about it.
    private enum Found {
        /// Take in these private copies, then go on. `main` is the id of the
        /// folder's file when it is among them. `everyVersionJoined` is true
        /// when iCloud gave versions of the file and every one of them is
        /// among the copies; `versions` are those versions themselves.
        case goOn(joining: [Copy], mainFileID: String?, setAside: Bool, everyVersionJoined: Bool, versions: [URL])
        /// Nothing is taken in or written this round, and this is the state.
        case stop(State)
    }

    /// A private copy to join, and what it stands for in the folder.
    private struct Copy {
        enum Origin { case main, stray(URL), hidden }
        var path: String
        var origin: Origin
    }

    /// Go on only if quitting has not given up on the round, and the
    /// folder is still the one the round began with: a stop, a choice or an
    /// answer made meanwhile ends it.
    private func carryOn(_ turn: Int) throws {
        if givenUp { throw FolderTurn.MovedOn() }
        try self.turn.check(turn)
    }

    func runOneRound() async {
        guard !givenUp else { return }
        await followTheSetting()
        guard let folder else {
            show(.off)
            return
        }
        // The round belongs to this folder. What is left of it once the
        // folder has changed touches nothing more.
        let turn = turn.now
        let turns = self.turn
        let before = state
        let store = model.store
        let device = await thisMac()
        guard !givenUp, turn == self.turn.now else { return }
        // Stamped first, even when the folder cannot be reached, so that the
        // times of what changed here are right. What the stamp found
        // changed is owed to the folder, whatever the change feed said: the
        // stamp is exact, and the feed's word of a write made elsewhere can
        // come while the join's own changes are being ignored. The feed's
        // word of a change starts a round; whatever it said before the
        // stamp, the stamp has found.
        changes.forget()
        let stamped = (try? await queue.run { try store.folderStamp(device: device) }) ?? false
        guard !givenUp, turn == self.turn.now else { return }
        if stamped { owesTheFolder = true }

        var arrived = false
        var strays: [URL] = []
        var resolveHidden: [URL] = []
        var setAside = false
        var gaveUp = false
        // Which step the round is in, for the log when it fails.
        var step = "beginning"
        defer { if arrived { countArrival() } }
        do {
            guard let privateFolder = model.privateFolder else {
                throw CoreError.Io(message: "The library's private folder could not be made.")
            }
            let (libraryID, formerIDs, copyID) = try await queue.run {
                (try store.folderBegin(device: device), try store.folderFormerIds(), try store.folderCopyId(device: device))
            }
            try carryOn(turn)
            let mine: (String?) -> Bool = { id in id.map { $0 == libraryID || formerIDs.contains($0) } ?? false }

            var turnsBack = 0
            while true {
                step = "looking at the folder"
                let look = try await lookAtTheFolder(folder, privateFolder)
                try carryOn(turn)
                let found = try await judge(look, folder, privateFolder, before: before, mine: mine, turn: turn)
                try carryOn(turn)
                guard case .goOn(let joining, let mainFileID, let setAsideNow, let everyVersionJoined, let versions) = found
                else {
                    unreachableSince = nil
                    await recordStanding(of: folder, turn: turn)
                    try carryOn(turn)
                    if case .stop(let stopped) = found {
                        if case .different = stopped, !Self.isDifferent(before) {
                            folderLog.notice("the folder holds another library: its question waits for an answer")
                        }
                        show(stopped)
                    }
                    return
                }
                setAside = setAside || setAsideNow

                // Take in.
                if !joining.isEmpty {
                    try carryOn(turn)
                    step = "taking in"
                    show(.takingIn)
                    await model.flushEditors()
                    try carryOn(turn)
                    joinedThisRound = true
                    for copy in joining {
                        let report = try join(copy.path, device)
                        switch copy.origin {
                        case .main:
                            owesTheFolder = owesTheFolder || report.ahead
                        case .stray(let url):
                            strays.append(url)
                            owesTheFolder = owesTheFolder || brought(report)
                        case .hidden:
                            owesTheFolder = owesTheFolder || brought(report)
                        }
                    }
                    if let mainFileID { lastJoined = mainFileID }
                }
                // iCloud's versions are let go of only when every one of
                // them was this library's and has been joined, as the last
                // look found them: one that came after an earlier look is
                // not let go of on that look's word, nor one that came
                // after the last look.
                resolveHidden = !joining.isEmpty && everyVersionJoined ? versions : []
                if look.file?.state == .good { seen = look.mark }

                // Write, when this Mac is ahead of the folder or the folder
                // has no file. A change the stamp found nothing for, as a
                // refresh of the GitHub board is, does not travel, and is
                // not by itself a reason to write.
                let expect = setAsideNow ? nil : look.mark
                guard owesTheFolder || expect == nil else { break }
                try carryOn(turn)
                step = "writing"
                show(.saving)
                let written = try await write(
                    to: folder, privateFolder, copyID: copyID, expect: expect, device: device, turn: turn)
                arrived = arrived || written.arrived
                if written.put { break }
                // The folder's file changed under the write: back to look,
                // and take it in.
                turnsBack += 1
                if turnsBack > Self.turnsBack {
                    gaveUp = true
                    break
                }
            }

            // Carry, both ways.
            try carryOn(turn)
            step = "carrying pictures and PDFs"
            let core = core
            let carried = try await queue.run {
                try turns.check(turn)
                return try core.carry(folder.path)
            }
            arrived = arrived || !carried.brought.isEmpty

            // What was taken in from the service's copies is let go of.
            try carryOn(turn)
            step = "letting go of the service's copies"
            let outside = outside
            let joinedStrays = strays
            let library = folder.appendingPathComponent("library.heracles")
            let resolve = resolveHidden
            let (now, there) = try await queue.run {
                for stray in joinedStrays {
                    try turns.check(turn)
                    try? outside.trash(stray)
                }
                try turns.check(turn)
                if !resolve.isEmpty { try? outside.resolveHiddenVersions(library, resolve) }
                try turns.check(turn)
                _ = try folderSweep(folder: folder.path, copyId: copyID)
                // How the folder stands with all of this round's own changes
                // in it, so that the watcher's word of them starts no round.
                return (FolderStanding(folder), Self.fileNumber(library))
            }
            try carryOn(turn)
            if there == seen?.number || gaveUp {
                standing = now
            } else {
                // The folder's file is not the one this round last wrote or
                // read: another Mac put its own there meanwhile, perhaps the
                // moment after this one's. The watcher's word of it is not
                // let go, and another round takes it in, after the same
                // delay as a change made here: a folder whose file a cloud
                // service keeps making again cannot drive rounds back to back.
                standing = nil
                aChangeWasMade()
            }
            unreachableSince = nil
            // Up to date only when the folder's file holds what this Mac
            // has: after a write left to the next round, the state stays.
            show(setAside ? .unreadable : gaveUp ? before : .upToDate(outside.now()))
        } catch is FolderTurn.MovedOn {
            return
        } catch CoreError.Join(let message) {
            guard !givenUp, turn == self.turn.now else { return }
            // The core's words name kinds and ids, never a title or text.
            folderLog.error("a round could not take in the folder's library: \(message, privacy: .public)")
            // Read again next round, and nothing is written while it lasts.
            unreachableSince = nil
            seen = nil
            await recordStanding(of: folder, turn: turn)
            guard turn == self.turn.now else { return }
            show(.notJoined(message))
        } catch {
            guard !givenUp, turn == self.turn.now else { return }
            folderLog.error(
                "a round failed while \(step, privacy: .public): \(String(describing: error), privacy: .public)")
            let since = unreachableSince ?? outside.now()
            unreachableSince = since
            await recordStanding(of: folder, turn: turn)
            guard turn == self.turn.now else { return }
            show(.unreachable(since: since))
        }
    }

    /// How the folder stands as a round leaves it, failed or not, so that
    /// what the round itself did there starts no other round.
    private func recordStanding(of folder: URL, turn: Int) async {
        let now = await queue.run { FolderStanding(folder) }
        guard !givenUp, turn == self.turn.now else { return }
        standing = now
    }

    /// Look at the folder, reading its file when it looks changed or when
    /// it has not been read for a while.
    private func lookAtTheFolder(_ folder: URL, _ privateFolder: URL) async throws -> Look {
        let now = outside.now()
        let readAnyway = lastRead.map { now.timeIntervalSince($0) >= Self.readEvery } ?? true
        let core = core
        let seen = seen
        let look = try await queue.run { try core.look(folder.path, privateFolder.path, seen, readAnyway) }
        if look.copy != nil { lastRead = now }
        return look
    }

    /// What to take in from a look, or why nothing is.
    private func judge(
        _ look: Look, _ folder: URL, _ privateFolder: URL, before: State, mine: (String?) -> Bool, turn: Int
    ) async throws -> Found {
        var joining: [Copy] = []
        var mainFileID: String?
        var setAside = false
        if let file = look.file {
            switch file.state {
            case .newer:
                unreadableSince = nil
                seen = nil
                return .stop(.newer)
            case .unreadable:
                seen = nil
                let now = outside.now()
                let since = unreadableSince ?? now
                unreadableSince = since
                guard now.timeIntervalSince(since) >= Self.setAsideAfter else {
                    // Perhaps the service is still bringing it down. Looked
                    // at again next round, and the state stays as it was.
                    return .stop(before)
                }
                let date = Self.dayFormat.string(from: now)
                let turns = self.turn
                let setAsideAs = try await queue.run {
                    try turns.check(turn)
                    return try folderSetAside(folder: folder.path, date: date)
                }
                try carryOn(turn)
                let name = URL(fileURLWithPath: setAsideAs).lastPathComponent
                folderLog.notice("the folder's library file could not be read and was set aside as \(name, privacy: .public)")
                unreadableSince = nil
                setAside = true
            case .good:
                unreadableSince = nil
                guard mine(file.libraryId) else {
                    seen = nil
                    return .stop(.different(file))
                }
                // A file with no id of its own is joined: it cannot be told
                // from one this Mac has not seen.
                if let copy = look.copy, file.fileId == nil || (file.fileId != lastWritten && file.fileId != lastJoined) {
                    joining.append(Copy(path: copy, origin: .main))
                    mainFileID = file.fileId
                }
            }
        } else if look.mark == nil {
            unreadableSince = nil
        }

        // Other library files of this library, which a service made.
        for stray in look.strays where stray.file.state == .good && mine(stray.file.libraryId) {
            joining.append(Copy(path: stray.copy, origin: .stray(folder.appendingPathComponent(stray.name))))
        }
        // iCloud's versions of the folder's file. One that could not be
        // copied, or is not this library's, is left where it is, and then
        // none of them is resolved.
        var everyVersionJoined = false
        var joinedVersions: [URL] = []
        if look.mark != nil && !setAside {
            let versions = await hiddenVersions(of: folder, privateFolder)
            let ours = versions.compactMap { version -> (URL, String)? in
                guard let (path, file) = version.copy, file.state == .good, mine(file.libraryId) else { return nil }
                return (version.url, path)
            }
            joining += ours.map { Copy(path: $0.1, origin: .hidden) }
            joinedVersions = ours.map(\.0)
            everyVersionJoined = !versions.isEmpty && ours.count == versions.count
        }
        return .goOn(
            joining: joining, mainFileID: mainFileID, setAside: setAside, everyVersionJoined: everyVersionJoined,
            versions: joinedVersions)
    }

    /// iCloud's hidden versions of the folder's file, each with its private
    /// copy and what it was found to be: nil for one that could not be copied.
    private func hiddenVersions(
        of folder: URL, _ privateFolder: URL
    ) async -> [(url: URL, copy: (String, LibraryFile)?)] {
        let outside = outside
        return await queue.run {
            outside.hiddenVersions(folder.appendingPathComponent("library.heracles")).map {
                version -> (url: URL, copy: (String, LibraryFile)?) in
                // Named as the look names its copies, so the next look
                // removes them.
                let copy = privateFolder.appendingPathComponent("incoming-\(UUID().uuidString.lowercased()).heracles")
                guard (try? FileManager.default.copyItem(at: version, to: copy)) != nil else { return (version, nil) }
                return (version, (copy.path, folderInspect(path: copy.path)))
            }
        }
    }

    /// Join a private copy, on the main thread. What the join changes is
    /// not a change for the folder: it came from there.
    private func join(_ path: String, _ device: Device) throws -> JoinReport {
        try changes.ignoring { try core.join(path, device) }
    }

    /// True if a join of a service's copy stored anything, which the
    /// folder's own file then lacks.
    private func brought(_ report: JoinReport) -> Bool {
        report.taken > 0 || report.deleted > 0 || !report.keptTwice.isEmpty
    }

    /// Copy the pictures and PDFs in, make the library file, and put it in
    /// place if the folder's file is still `expect`. `put` is false if it
    /// was not.
    private func write(
        to folder: URL, _ privateFolder: URL, copyID: String, expect: FileMark?, device: Device, turn: Int
    ) async throws -> (put: Bool, arrived: Bool) {
        owesTheFolder = true
        let core = core
        let changes = changes
        let turns = self.turn
        let outgoing = privateFolder.appendingPathComponent("outgoing.heracles").path
        let (mark, fileID, brought, number) = try await queue.run {
            try turns.check(turn)
            let carried = try core.carry(folder.path)
            // A change made from here on is not in the file, and is written next time.
            changes.forget()
            let fileID = try core.writeFile(outgoing, device)
            try turns.check(turn)
            let number = Self.fileNumber(outgoing)
            let mark = try core.put(outgoing, folder.path, copyID, expect)
            return (mark, fileID, carried.brought, number)
        }
        try carryOn(turn)
        guard let mark else { return (false, !brought.isEmpty) }
        // The mark is of what is there once the file was moved in. It is
        // this file's only if it is the same file on the disk: one another
        // Mac put there the moment after is read at the next look. A file
        // copied in from another disk is read once more too, and is then
        // found to be this Mac's own.
        seen = mark.number == number ? mark : nil
        lastWritten = fileID
        owesTheFolder = false
        return (true, !brought.isEmpty)
    }

    /// True if the state is the question of another library in the folder.
    private static func isDifferent(_ state: State) -> Bool {
        if case .different = state { return true }
        return false
    }

    /// The file's number on its disk, or nil if there is nothing there.
    nonisolated static func fileNumber(_ url: URL) -> UInt64? {
        fileNumber(url.path)
    }

    nonisolated static func fileNumber(_ path: String) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        return (attributes?[.systemFileNumber] as? NSNumber)?.uint64Value
    }

    /// The date in a set-aside file's name.
    private static let dayFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd"
        return format
    }()
}
