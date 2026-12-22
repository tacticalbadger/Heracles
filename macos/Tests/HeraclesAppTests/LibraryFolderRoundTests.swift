import AppKit
import Foundation
import HeraclesCore
import SQLite3
import Testing

@testable import HeraclesApp

/// The round: look, take in, write, carry, between two Macs on one
/// throwaway folder.
@MainActor
struct LibraryFolderRoundTests {
    private static let unreachableLine =
        "The folder can't be reached. Your notes are safe on this Mac and will be saved to the folder when it is back."

    private func isUpToDate(_ state: LibraryFolderSync.State) -> Bool {
        if case .upToDate = state { return true }
        return false
    }

    private func libraryFile(in folder: URL) -> URL {
        folder.appendingPathComponent("library.heracles")
    }

    // MARK: Day to day

    @Test func aPageTypedOnOneMacIsInTheFolderAndThenOnTheOther() async throws {
        let (a, b, folder) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")

        await a.sync.round()
        #expect(FileManager.default.fileExists(atPath: libraryFile(in: folder).path))

        await b.sync.round()
        #expect(b.model.library.note(page.id) != nil)
        #expect(isUpToDate(a.sync.state))
        #expect(isUpToDate(b.sync.state))
    }

    @Test func aRoundWithNothingToDoWritesNothing() async throws {
        let (a, b, folder) = try twoMacs()
        try a.page("Garden plan")
        for _ in 0..<2 {
            await a.sync.round()
            await b.sync.round()
        }
        let before = try FileStanding(libraryFile(in: folder))

        for _ in 0..<2 {
            await a.sync.round()
            await b.sync.round()
        }

        let after = try FileStanding(libraryFile(in: folder))
        #expect(after == before)
    }

    @Test func bothMacsChangingThingsEndTheSameAfterAFewRounds() async throws {
        let (a, b, _) = try twoMacs()
        try a.page("Garden plan")
        try b.page("Shopping list")

        await a.sync.round()
        await b.sync.round()
        await a.sync.round()
        await b.sync.round()

        let onA = try a.titles()
        let onB = try b.titles()
        #expect(onA == onB)
        #expect(onA.contains("Garden plan"))
        #expect(onA.contains("Shopping list"))
    }

    @Test func aPictureArrivesAndIsCounted() async throws {
        let (a, b, _) = try twoMacs()
        let picture = try a.store.storeImage(
            bytes: Data("what stands in for a picture of the bean rows".utf8), mime: "image/png")
        let content =
            #"{"type":"doc","content":[{"type":"image","attrs":{"blockId":"i1","src":"\#(picture.url)","alt":"The bean rows","title":null}}]}"#
        _ = try a.store.createNote(new: NewNote(kind: .page, title: "Garden plan", content: content))
        await a.sync.round()
        #expect(b.sync.arrivals == 0)

        await b.sync.round()

        #expect(b.sync.arrivals == 1)
        let path = try b.store.imagePath(hashOrUrl: picture.hash)
        let there = path.map { FileManager.default.fileExists(atPath: $0) } ?? false
        #expect(there)
    }

    // MARK: Typing at the moment of a join

    @Test func anOpenEditorHandsOverBeforeTheJoin() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")
        await a.sync.round()
        await b.sync.round()
        _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: nil)
        await a.sync.round()

        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        try type(" and peas", into: coordinator)

        await b.sync.round()

        let notes = try b.store.listNotes()
        let copy = notes.first { $0.title == "Garden plan (from Study MacBook)" }
        #expect(copy != nil)
        let texts = try notes.filter { $0.title.hasPrefix("Garden plan") }.compactMap { try b.text(of: $0.id) }
        #expect(texts.contains { $0.contains("Beans by the shed") })
        #expect(texts.contains { $0.contains("and peas") })
    }

    @Test func anOpenEditorSavesItsTypingBeforeTheJoin() async throws {
        let (a, b0, _) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")
        await a.sync.round()
        // What the store holds of the page each time the round joins.
        let heldAtTheJoin = Box<String?>(nil)
        let store = b0.store
        var core = FolderCore.real(store)
        let join = core.join
        core.join = { path, device in
            heldAtTheJoin.value = (try? store.getDocument(noteId: page.id))??.content
            return try join(path, device)
        }
        let b = b0.with(core: core)
        await b.sync.round()
        _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: nil)
        await a.sync.round()

        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        try type(" and peas", into: coordinator)
        let savedAlready = try b.text(of: page.id)?.contains("and peas") ?? false
        #expect(!savedAlready)
        heldAtTheJoin.value = nil

        await b.sync.round()

        let held = heldAtTheJoin.value ?? ""
        #expect(held.contains("and peas"))
    }

    /// Type at the end of the editor's first paragraph, without a save.
    private func type(_ text: String, into coordinator: EditorCoordinator) throws {
        let paragraph = try #require(coordinator.editor.page.textView(for: "p1"))
        let end = NSRange(location: (paragraph.string as NSString).length, length: 0)
        paragraph.insertText(text, replacementRange: end)
    }

    // MARK: A folder that goes away, and files that are not what they say

    @Test func aFolderThatIsGoneIsSaidSoAndCaughtUpWithLater() async throws {
        let (a, _, folder) = try twoMacs()
        await a.sync.round()
        let away = folder.deletingLastPathComponent().appendingPathComponent("Library moved", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: away)

        let first = a.clock.value
        await a.sync.round()
        #expect(a.sync.state == .unreachable(since: first))
        #expect(a.sync.attention == Self.unreachableLine)

        let page = try a.page("Written while away")
        a.clock.value = first.addingTimeInterval(60)
        await a.sync.round()
        #expect(a.sync.state == .unreachable(since: first))
        #expect(a.model.library.note(page.id) != nil)

        try FileManager.default.moveItem(at: away, to: folder)
        await a.sync.round()
        #expect(isUpToDate(a.sync.state))
        let titles = try a.place.titles(in: libraryFile(in: folder))
        #expect(titles.contains("Written while away"))
    }

    @Test func aNewerFileStopsTheSharingAndChangesNothing() async throws {
        let (a, _, folder) = try twoMacs()
        let page = try a.page("Garden plan")
        await a.sync.round()
        let file = libraryFile(in: folder)
        try makeNewer(file)
        let bytes = try Data(contentsOf: file)
        // Something this Mac would otherwise write.
        try a.page("Shopping list")

        await a.sync.round()
        await a.sync.round()

        #expect(a.sync.state == .newer)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(a.model.library.note(page.id) != nil)
    }

    @Test func anUnreadableFileFoundBeforeSleepGetsItsTenMinutesAfterWaking() async throws {
        let (a, _, folder) = try twoMacs()
        let file = libraryFile(in: folder)
        let garbage = Data("what a service leaves while it is still bringing a file down".utf8)
        try garbage.write(to: file)
        await a.sync.round()

        // The Mac slept for an hour, and woke.
        a.clock.value = TestPlace.start.addingTimeInterval(60 * 60)
        a.sync.woke()
        await a.sync.round()

        #expect(try Data(contentsOf: file) == garbage)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(!names.contains { $0.hasPrefix("library (unreadable") })
        a.clock.value = TestPlace.start.addingTimeInterval(71 * 60)
        await a.sync.round()
        #expect(a.sync.state == .unreadable)
    }

    @Test func anUnreadableFileIsSetAsideOnlyAfterTenMinutes() async throws {
        let (a, _, folder) = try twoMacs()
        let file = libraryFile(in: folder)
        let garbage = Data("what a service leaves while it is still bringing a file down".utf8)
        try garbage.write(to: file)
        let setAside: () throws -> [String] = {
            try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("library (unreadable") }
        }

        await a.sync.round()
        #expect(try setAside().isEmpty)
        #expect(try Data(contentsOf: file) == garbage)
        // While it waits, the state stays what it was.
        #expect(a.sync.state == .off)

        a.clock.value = TestPlace.start.addingTimeInterval(9 * 60)
        await a.sync.round()
        #expect(try setAside().isEmpty)
        #expect(try Data(contentsOf: file) == garbage)

        a.clock.value = TestPlace.start.addingTimeInterval(11 * 60)
        await a.sync.round()
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let name = "library (unreadable \(day.string(from: a.clock.value))).heracles"
        #expect(try setAside() == [name])
        #expect(try Data(contentsOf: folder.appendingPathComponent(name)) == garbage)
        let written = try a.place.inspect(file)
        #expect(written.state == .good)
        #expect(a.sync.state == .unreadable)
    }

    @Test func aLibraryOfAnotherIdIsNotJoinedAndNotWrittenOver() async throws {
        let (a, _, folder) = try twoMacs()
        try a.page("Garden plan")
        let other = try a.place.anotherLibrary(withPage: "Loft plans")
        let file = libraryFile(in: folder)
        try FileManager.default.copyItem(at: other.file, to: file)
        let bytes = try Data(contentsOf: file)
        let notes = try a.store.listNotes()

        await a.sync.round()
        await a.sync.round()

        guard case .different(let found) = a.sync.state else {
            Issue.record("the state is \(a.sync.state)")
            return
        }
        #expect(found.libraryId == other.id)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(try a.store.listNotes() == notes)
    }

    @Test func aJoinThatFailsWritesNothing() async throws {
        let (a, b0, folder) = try twoMacs()
        await a.sync.round()
        var core = FolderCore.real(b0.store)
        core.join = { _, _ in throw CoreError.Join(message: "FOREIGN KEY constraint failed") }
        let b = b0.with(core: core)
        try b.page("Shopping list")
        let file = libraryFile(in: folder)
        let bytes = try Data(contentsOf: file)

        await b.sync.round()
        await b.sync.round()

        #expect(b.sync.state == .notJoined("FOREIGN KEY constraint failed"))
        #expect(try Data(contentsOf: file) == bytes)
    }

    // MARK: Conflict copies the service makes

    @Test func aConflictCopyIsJoinedAndGoesToTheTrash() async throws {
        let (a, b, folder) = try twoMacs()
        await a.sync.round()
        let page = try b.page("Shopping list")
        let made = a.place.file("kitchen")
        _ = try b.store.folderWriteFile(path: made.path, device: b.device)
        let conflict = folder.appendingPathComponent("library-Kitchen MacBook.heracles")
        try FileManager.default.copyItem(at: made, to: conflict)
        let other = try a.place.anotherLibrary(withPage: "Loft plans")
        let otherCopy = folder.appendingPathComponent("library-Loft iMac.heracles")
        try FileManager.default.copyItem(at: other.file, to: otherCopy)

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
        #expect(a.trashed.value.map(\.lastPathComponent) == ["library-Kitchen MacBook.heracles"])
        #expect(FileManager.default.fileExists(atPath: otherCopy.path))
        #expect(try !a.titles().contains("Loft plans"))
        let inTheFolder = try a.place.titles(in: libraryFile(in: folder))
        #expect(inTheFolder.contains("Shopping list"))
    }

    @Test func aHiddenVersionIsJoinedAndResolved() async throws {
        let (a, b, _) = try twoMacs()
        await a.sync.round()
        let page = try b.page("Shopping list")
        let version = a.place.file("version")
        _ = try b.store.folderWriteFile(path: version.path, device: b.device)
        a.hidden.value = [version]

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
        #expect(a.resolved.value == 1)
        // Its private copy is named as the core names its own.
        let privateFolder = try #require(a.model.privateFolder)
        let copies = try FileManager.default.contentsOfDirectory(atPath: privateFolder.path)
            .filter { $0.hasPrefix("incoming-") }
        #expect(!copies.isEmpty)
        #expect(copies.allSatisfy { $0 == $0.lowercased() })
    }

    @Test func aHiddenVersionThatCameAfterTheLookIsNotResolved() async throws {
        let (first, b, _) = try twoMacs()
        await first.sync.round()
        let page = try b.page("Shopping list")
        let version = first.place.file("version")
        _ = try b.store.folderWriteFile(path: version.path, device: b.device)
        first.hidden.value = [version]
        // iCloud delivers another version once the round has looked, while
        // it carries pictures and PDFs.
        let late = first.place.file("late")
        let hidden = first.hidden
        var core = FolderCore.real(first.store)
        let carry = core.carry
        core.carry = { folder in
            hidden.change { if !$0.contains(late) { $0.append(late) } }
            return try carry(folder)
        }
        let a = first.with(core: core)

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
        #expect(a.resolved.value == 1)
        #expect(a.hidden.value == [late])
    }

    @Test func aHiddenVersionOfAnotherLibraryIsLeftAndNoneIsResolved() async throws {
        let (a, b, _) = try twoMacs()
        await a.sync.round()
        let page = try b.page("Shopping list")
        let version = a.place.file("version")
        _ = try b.store.folderWriteFile(path: version.path, device: b.device)
        let other = try a.place.anotherLibrary(withPage: "Loft plans")
        a.hidden.value = [version, other.file]

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
        #expect(a.resolved.value == 0)
        #expect(try !a.titles().contains("Loft plans"))
    }

    @Test func aHiddenVersionThatCannotBeCopiedIsSkipped() async throws {
        let (a, b, _) = try twoMacs()
        await a.sync.round()
        let page = try b.page("Shopping list")
        let version = a.place.file("version")
        _ = try b.store.folderWriteFile(path: version.path, device: b.device)
        a.hidden.value = [a.place.file("gone"), version]

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
        #expect(a.resolved.value == 0)
        #expect(isUpToDate(a.sync.state))
    }

    // MARK: The write step

    @Test func aChangeTheStampFindsNothingForDoesNotRewriteTheFile() async throws {
        let (a, _, folder) = try twoMacs()
        await a.sync.round()
        await a.sync.round()
        let mark = LibraryFolderSync.fileNumber(libraryFile(in: folder))
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        // The feed's word of a change that stores nothing that travels, as
        // a refresh of the GitHub board is.
        a.sync.changes.onChanges(changes: [])
        let heard = a.sync.changes.any
        #expect(heard)

        await a.sync.round()

        #expect(isUpToDate(a.sync.state))
        #expect(LibraryFolderSync.fileNumber(libraryFile(in: folder)) == mark)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    @Test func theWriteStepTurnsBackWhenTheFileChangedUnderIt() async throws {
        let (a0, b, folder) = try twoMacs()
        try a0.page("Garden plan")
        let shopping = try b.page("Shopping list")
        let once = Box(false)
        let kitchen = b.store
        let kitchenDevice = b.device
        let kitchenCopy = try b.store.folderCopyId(device: b.device)
        let kitchenFile = a0.place.file("kitchen")
        var core = FolderCore.real(a0.store)
        let put = core.put
        core.put = { file, folder, copyID, expect in
            if !once.value {
                once.value = true
                // B replaces the folder's file just before A's goes in.
                _ = try kitchen.folderWriteFile(path: kitchenFile.path, device: kitchenDevice)
                _ = try folderPut(file: kitchenFile.path, folder: folder, copyId: kitchenCopy, expect: expect)
            }
            return try put(file, folder, copyID, expect)
        }
        let a = a0.with(core: core)

        await a.sync.round()

        #expect(isUpToDate(a.sync.state))
        #expect(a.model.library.note(shopping.id) != nil)
        let titles = try a.place.titles(in: libraryFile(in: folder))
        #expect(titles.contains("Garden plan"))
        #expect(titles.contains("Shopping list"))
    }

    @Test func aRoundAskedForDuringARoundRunsOnceAfter() async throws {
        let (a0, _, _) = try twoMacs()
        try a0.page("Garden plan")
        let writes = Box(0)
        // Looks begun, looks under way, and the most ever under way at once.
        let looks = Box((begun: 0, now: 0, most: 0))
        var core = FolderCore.real(a0.store)
        let writeFile = core.writeFile
        core.writeFile = { path, device in
            writes.change { $0 += 1 }
            return try writeFile(path, device)
        }
        let look = core.look
        core.look = { folder, privateDir, seen, readAnyway in
            looks.change {
                $0.begun += 1
                $0.now += 1
                $0.most = max($0.most, $0.now)
            }
            defer { looks.change { $0.now -= 1 } }
            // Long enough for a second look, if one could start, to overlap.
            Thread.sleep(forTimeInterval: 0.05)
            return try look(folder, privateDir, seen, readAnyway)
        }
        let a = a0.with(core: core)
        let sync = a.sync

        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask { await sync.round() }
            }
        }

        #expect(writes.value >= 1)
        #expect(writes.value <= 2)
        #expect(looks.value.begun == 2)
        #expect(looks.value.most == 1)
    }

    @Test func aWriteLeftToTheNextRoundLeavesTheStateAsItWas() async throws {
        let (a0, _, _) = try twoMacs()
        var core = FolderCore.real(a0.store)
        let put = core.put
        let refusing = Box(false)
        core.put = { file, folder, copyID, expect in
            // As if the folder's file changed under every write.
            if refusing.value { return nil }
            return try put(file, folder, copyID, expect)
        }
        let a = a0.with(core: core)
        await a.sync.round()
        let first = a.clock.value
        #expect(a.sync.state == .upToDate(first))

        try a.page("Garden plan")
        refusing.value = true
        a.clock.value = first.addingTimeInterval(60)
        await a.sync.round()

        #expect(a.sync.state == .upToDate(first))
    }

    @Test func aFolderThatFailsUnderTheWriteKeepsTheFirstTime() async throws {
        let (a0, _, _) = try twoMacs()
        var core = FolderCore.real(a0.store)
        core.put = { _, _, _, _ in throw CoreError.Io(message: "The disk is full.") }
        let a = a0.with(core: core)
        try a.page("Garden plan")
        let first = a.clock.value

        await a.sync.round()
        #expect(a.sync.state == .unreachable(since: first))
        try a.page("Shopping list")
        a.clock.value = first.addingTimeInterval(60)
        await a.sync.round()

        #expect(a.sync.state == .unreachable(since: first))
    }

    @Test func aLibraryFileWithNoIdIsJoined() async throws {
        let (a, b, folder) = try twoMacs()
        await a.sync.round()
        let page = try b.page("Shopping list")
        let made = a.place.file("kitchen")
        _ = try b.store.folderWriteFile(path: made.path, device: b.device)
        try removeFileID(made)
        let inspected = try a.place.inspect(made)
        #expect(inspected.state == .good)
        #expect(inspected.fileId == nil)
        _ = try FileManager.default.replaceItemAt(libraryFile(in: folder), withItemAt: made)

        await a.sync.round()

        #expect(a.model.library.note(page.id) != nil)
    }

    @Test func aChangeTheFeedDidNotCountStillReachesTheFolder() async throws {
        let (a, _, folder) = try twoMacs()
        await a.sync.round()
        // Made while the round's own changes are being ignored, as a write
        // from another thread can be.
        _ = try a.sync.changes.ignoring { try a.page("Garden plan") }

        await a.sync.round()

        let titles = try a.place.titles(in: libraryFile(in: folder))
        #expect(titles.contains("Garden plan"))
    }

    /// Take the library file's own id out of it, in place.
    private func removeFileID(_ file: URL) throws {
        var database: OpaquePointer?
        guard sqlite3_open(file.path, &database) == SQLITE_OK else {
            sqlite3_close(database)
            throw CocoaError(.fileReadCorruptFile)
        }
        let result = sqlite3_exec(database, "DELETE FROM folder_meta WHERE key = 'file'", nil, nil, nil)
        sqlite3_close(database)
        guard result == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    }

    @Test func withNoFolderARoundDoesNothing() async throws {
        let place = TestPlace()
        let mac = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let calls = Box(0)
        let real = FolderCore.real(mac.store)
        let counting = FolderCore(
            look: { folder, privateDir, seen, readAnyway in
                calls.change { $0 += 1 }
                return try real.look(folder, privateDir, seen, readAnyway)
            },
            join: { path, device in
                calls.change { $0 += 1 }
                return try real.join(path, device)
            },
            writeFile: { path, device in
                calls.change { $0 += 1 }
                return try real.writeFile(path, device)
            },
            put: { file, folder, copyID, expect in
                calls.change { $0 += 1 }
                return try real.put(file, folder, copyID, expect)
            },
            carry: { folder in
                calls.change { $0 += 1 }
                return try real.carry(folder)
            })
        let quiet = mac.with(core: counting)

        await quiet.sync.round()

        #expect(quiet.sync.state == .off)
        #expect(quiet.sync.attention == nil)
        #expect(calls.value == 0)
    }
}
