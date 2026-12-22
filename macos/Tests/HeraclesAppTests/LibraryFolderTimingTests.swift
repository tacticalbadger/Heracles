import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// What starts a round by itself, and the last round before quitting.
///
/// Serialized: a test here posts the app's own notifications, which every
/// sync that is watching hears, and another test counts its rounds.
@MainActor
@Suite(.serialized)
struct LibraryFolderTimingTests {
    /// Long, because every test that waits takes its turn on the one main
    /// thread. It returns as soon as the thing is so.
    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// What `folderHolds` last read, and the mark of the file it read.
    private let lastRead = Box<(mark: String, title: String, holds: Bool)?>(nil)

    /// Whether the folder's library file holds a note of that title, as a
    /// copy of it read through the core says. Polled often, so the file is
    /// read only when its mark (number, date and size) has changed since
    /// the last read: until then the answer is the last one.
    private func folderHolds(_ title: String, _ mac: TestMac, _ folder: URL) -> Bool {
        let file = folder.appendingPathComponent("library.heracles")
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path) else { return false }
        let number = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        let date = (attributes[.modificationDate] as? Date)?.timeIntervalSinceReferenceDate ?? 0
        let size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        let mark = "\(file.path) \(number) \(date) \(size)"
        if let last = lastRead.value, last.mark == mark, last.title == title { return last.holds }
        let holds = ((try? mac.place.titles(in: file)) ?? []).contains(title)
        lastRead.value = (mark, title, holds)
        return holds
    }

    private func isUpToDate(_ mac: TestMac) -> Bool {
        if case .upToDate = mac.sync.state { return true }
        return false
    }

    /// Long enough for the watcher's one second of gathering, and a little more.
    private static let quiet: Duration = .seconds(2)

    // MARK: A change made here

    @Test func aChangeIsInTheFolderAMomentAfterItIsMade() async throws {
        let (a0, _, folder) = try twoMacs()
        let a = a0.timed()
        a.sync.start()
        defer { a.sync.stopWatching() }

        try a.page("Garden plan")

        let there = await wait { folderHolds("Garden plan", a, folder) }
        #expect(there)
    }

    @Test func aChangeMadeOnAnotherThreadAsAJoinEndsStillStartsARound() async throws {
        let (a0, b, folder) = try twoMacs()
        // The folder holds a page of B's, which A's first round joins.
        try b.page("Shopping list")
        await b.sync.round()
        // As a PDF is imported, off the main thread: a page made just after
        // the join's own write, whose word arrives while the round is still
        // not counting the join's changes.
        let made = Box(false)
        var core = FolderCore.real(a0.store)
        let join = core.join
        let store = a0.store
        core.join = { path, device in
            let report = try join(path, device)
            if !made.value {
                made.value = true
                DispatchQueue.global().sync {
                    _ = try? store.createNote(new: NewNote(kind: .page, title: "Garden plan"))
                }
            }
            return report
        }
        // No tick: only the round that follows the change can write it.
        let a = a0.timed(every: .seconds(3600), core: core)
        a.sync.start()
        defer { a.sync.stopWatching() }

        let there = await wait { folderHolds("Garden plan", a, folder) }
        #expect(made.value)
        #expect(there)
    }

    @Test func typingThatGoesOnIsSavedOnceAfterItStops() async throws {
        let (a0, _, folder) = try twoMacs()
        let page = try a0.page("Garden plan", "Beans")
        let puts = Box(0)
        var core = FolderCore.real(a0.store)
        let put = core.put
        core.put = { file, folder, copyID, expect in
            let mark = try put(file, folder, copyID, expect)
            if mark != nil { puts.change { $0 += 1 } }
            return mark
        }
        // A pause of half a second ends the typing here, so that a slow run,
        // whose saves come late, still types without a pause.
        let a = a0.timed(afterAChange: .milliseconds(500), every: .seconds(3600), core: core)
        a.sync.start()
        defer { a.sync.stopWatching() }
        let started = await wait { a.sync.roundsRun >= 1 && isUpToDate(a) }
        #expect(started)
        let before = puts.value
        let roundsBefore = a.sync.roundsRun

        var text = "Beans"
        for letter in " by the fence".prefix(10) {
            text.append(letter)
            _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument(text), origin: nil)
            try await Task.sleep(for: .milliseconds(10))
        }
        // No round began, and nothing was put, while the saves went on.
        #expect(a.sync.roundsRun == roundsBefore)
        #expect(puts.value == before)
        let saved = await wait {
            guard puts.value > before, isUpToDate(a) else { return false }
            let file = folder.appendingPathComponent("library.heracles")
            return (try? a.place.text(of: page.id, in: file))?.contains(text) ?? false
        }

        #expect(saved)
        #expect(puts.value - before <= 2)
    }

    // MARK: A change in the folder

    @Test func aChangeInTheFolderIsTakenInWithoutBeingAskedFor() async throws {
        let (a, b0, _) = try twoMacs()
        // No tick: only the watcher can bring the page.
        let b = b0.timed(every: .seconds(3600))
        b.sync.start()
        defer { b.sync.stopWatching() }
        let started = await wait { b.sync.roundsRun >= 1 && isUpToDate(b) }
        #expect(started)

        let page = try a.page("Garden plan")
        await a.sync.round()

        let arrived = await wait { b.model.library.note(page.id) != nil }
        #expect(arrived)
    }

    @Test func aFilePutThereJustAfterThisMacsOwnIsTakenIn() async throws {
        let (a, page) = try await writingAtOnce(saying: { mine, _ in mine })
        defer { a.sync.stopWatching() }

        let arrived = await wait { a.model.library.note(page.id) != nil }
        #expect(arrived)
    }

    @Test func aFilePutThereJustAfterThisMacsOwnIsTakenInWhenThePutGaveItsMark() async throws {
        // The put read the mark of what was there after the other Mac's
        // file had taken the place of this one's.
        let (a, page) = try await writingAtOnce(saying: { _, theirs in theirs })
        defer { a.sync.stopWatching() }

        let arrived = await wait { a.model.library.note(page.id) != nil }
        #expect(arrived)
    }

    /// A writes a page of its own, and B's library file, holding a page A
    /// lacks, takes the place of A's the moment A's is put, within the
    /// round. `saying` picks the mark A's put returns: of A's file, or of
    /// B's. A watches the folder, with no tick. Returns A, started, and B's
    /// page.
    private func writingAtOnce(
        saying: @escaping @Sendable (_ mine: FileMark?, _ theirs: FileMark?) -> FileMark?
    ) async throws -> (TestMac, Note) {
        let (a0, b, _) = try twoMacs()
        let theirs = try b.page("Shopping list")
        let kitchen = b.place.file("kitchen")
        _ = try b.store.folderWriteFile(path: kitchen.path, device: b.device)
        let copyB = try b.store.folderCopyId(device: b.device)
        let done = Box(false)
        var core = FolderCore.real(a0.store)
        let put = core.put
        core.put = { file, into, copyID, expect in
            let mine = try put(file, into, copyID, expect)
            guard !done.value else { return mine }
            done.value = true
            let replaced = try folderPut(file: kitchen.path, folder: into, copyId: copyB, expect: mine)
            return saying(mine, replaced)
        }
        let a = a0.timed(every: .seconds(3600), core: core)
        try a.page("Garden plan")
        a.sync.start()
        let replaced = await wait { done.value }
        #expect(replaced)
        return (a, theirs)
    }

    @Test func theTickCatchesWhatTheWatcherMissed() async throws {
        let (a, b0, _) = try twoMacs()
        let b = b0.timed()
        b.sync.watchesFolder = false
        b.sync.start()
        defer { b.sync.stopWatching() }
        // B's first round is over before A writes: A is not started, and
        // would not write again over a file B put there meanwhile.
        let started = await wait { b.sync.roundsRun >= 1 && isUpToDate(b) }
        #expect(started)

        let page = try a.page("Garden plan")
        await a.sync.round()

        let arrived = await wait { b.model.library.note(page.id) != nil }
        #expect(arrived)
    }

    @Test func leavingTheAppSavesAtOnce() async throws {
        let (a0, _, folder) = try twoMacs()
        let a = a0.timed(afterAChange: .seconds(3600), every: .seconds(3600))
        a.sync.start()
        defer { a.sync.stopWatching() }
        let started = await wait { a.sync.roundsRun >= 1 && isUpToDate(a) }
        #expect(started)

        try a.page("Garden plan")
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)

        let there = await wait { folderHolds("Garden plan", a, folder) }
        #expect(there)
    }

    // MARK: A round does not start another

    @Test func whatTheRoundItselfTookInDoesNotStartAnother() async throws {
        let (a, b0, folder) = try twoMacs()
        let b = b0.timed(every: .seconds(3600))
        b.sync.start()
        defer { b.sync.stopWatching() }
        let started = await wait { b.sync.roundsRun >= 1 && isUpToDate(b) }
        #expect(started)

        let page = try a.page("Garden plan")
        await a.sync.round()
        let arrived = await wait { b.model.library.note(page.id) != nil && isUpToDate(b) }
        #expect(arrived)
        let mark = try FileStanding(folder.appendingPathComponent("library.heracles"))
        let rounds = b.sync.roundsRun

        try await Task.sleep(for: Self.quiet)

        #expect(try FileStanding(folder.appendingPathComponent("library.heracles")) == mark)
        #expect(b.sync.roundsRun == rounds)
    }

    @Test func whatTheRoundItselfWroteDoesNotStartAnother() async throws {
        let (a0, _, folder) = try twoMacs()
        let a = a0.timed(every: .seconds(3600))
        a.sync.start()
        defer { a.sync.stopWatching() }
        let started = await wait { a.sync.roundsRun >= 1 && isUpToDate(a) }
        #expect(started)

        try a.page("Garden plan")
        let written = await wait { a.sync.roundsRun >= 2 && folderHolds("Garden plan", a, folder) && isUpToDate(a) }
        #expect(written)
        let rounds = a.sync.roundsRun

        try await Task.sleep(for: Self.quiet)

        #expect(a.sync.roundsRun == rounds)
    }

    @Test func stoppingWatchingStopsEverything() async throws {
        let (a0, _, folder) = try twoMacs()
        // No tick: no round can be under way when the watching stops.
        let a = a0.timed(every: .seconds(3600))
        a.sync.start()
        let started = await wait { a.sync.roundsRun >= 1 && isUpToDate(a) }
        #expect(started)

        a.sync.stopWatching()
        let rounds = a.sync.roundsRun
        try a.page("Garden plan")
        try Data("a file another program put there".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: nil)
        try await Task.sleep(for: Self.quiet)

        #expect(a.sync.roundsRun == rounds)
    }

    // MARK: Quitting

    @Test func quittingSavesWhatWasJustTyped() async throws {
        let (a0, _, folder) = try twoMacs()
        let a = a0.timed(afterAChange: .seconds(3600), every: .seconds(3600))
        a.model.libraryFolder = a.sync
        try a.page("Garden plan")

        await a.model.prepareToQuit()

        #expect(folderHolds("Garden plan", a, folder))
    }

    @Test func quittingDoesNotWaitLongerThanItsLimit() async throws {
        let (a0, b, folder) = try twoMacs()
        // The folder holds a page of B's that A has not taken in.
        let theirs = try b.page("Shopping list")
        let written = b.place.file("kitchen")
        _ = try b.store.folderWriteFile(path: written.path, device: b.device)
        _ = try folderPut(file: written.path, folder: folder.path, copyId: b.store.folderCopyId(device: b.device), expect: nil)

        let looked = Box(false)
        let joins = Box(0)
        let puts = Box(0)
        var core = FolderCore.real(a0.store)
        let look = core.look
        let join = core.join
        let put = core.put
        core.look = { folder, privateDir, seen, readAnyway in
            // A folder on a service that does not answer.
            Thread.sleep(forTimeInterval: 5)
            defer { looked.value = true }
            return try look(folder, privateDir, seen, readAnyway)
        }
        core.join = { path, device in
            joins.change { $0 += 1 }
            return try join(path, device)
        }
        core.put = { file, folder, copyID, expect in
            puts.change { $0 += 1 }
            return try put(file, folder, copyID, expect)
        }
        let a = a0.timed(core: core)
        let page = try a.page("Garden plan")
        let state = a.sync.state
        let began = ContinuousClock.now

        let finished = await a.sync.lastRound(limit: .milliseconds(200))

        #expect(!finished)
        #expect(ContinuousClock.now - began < .seconds(2))
        let rounds = a.sync.roundsRun
        let returned = await wait { looked.value }
        #expect(returned)
        // What is left of the round, once the folder answers, does nothing.
        try await Task.sleep(for: .milliseconds(500))
        #expect(a.sync.state == state)
        #expect(a.sync.roundsRun == rounds)
        #expect(joins.value == 0)
        #expect(puts.value == 0)
        #expect(a.model.library.note(theirs.id) == nil)
        let kept = try a.store.getNote(id: page.id)
        #expect(kept?.title == "Garden plan")
    }

    // MARK: A folder that keeps failing

    @Test func aFolderThatKeepsFailingDoesNotStartRoundAfterRound() async throws {
        let (a0, _, _) = try twoMacs()
        let failing = Box(true)
        var core = FolderCore.real(a0.store)
        let put = core.put
        core.put = { file, into, copyID, expect in
            if failing.value {
                // A full folder: the attempt stirs it, as the core's own
                // partial file does, and then fails.
                let partial = URL(fileURLWithPath: into).appendingPathComponent(".heracles-test-\(UUID().uuidString).partial")
                try Data("half a library".utf8).write(to: partial)
                try? FileManager.default.removeItem(at: partial)
                throw CoreError.Io(message: "No space left on the folder's disk.")
            }
            return try put(file, into, copyID, expect)
        }
        // No tick, and no round after a change: only the watcher could start one.
        let a = a0.timed(afterAChange: .seconds(3600), every: .seconds(3600), core: core)
        a.sync.watcherGathers = .milliseconds(100)
        a.sync.start()
        defer { a.sync.stopWatching() }
        let failed = await wait {
            if case .unreachable = a.sync.state { return true }
            return false
        }
        #expect(failed)

        try await Task.sleep(for: Self.quiet)

        #expect(a.sync.roundsRun <= 3)
        failing.value = false
        NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        let recovered = await wait { isUpToDate(a) }
        #expect(recovered)
    }
}

extension TestMac {
    /// The same Mac, with a round that starts by itself after these delays.
    fileprivate func timed(
        afterAChange: Duration = .milliseconds(50), every: Duration = .milliseconds(200), core: FolderCore? = nil
    ) -> TestMac {
        let sync = LibraryFolderSync(
            model: model, device: device, folder: sync.folder, outside: sync.outside, core: core,
            afterAChange: afterAChange, every: every)
        return TestMac(
            model: model, sync: sync, trashed: trashed, device: device, clock: clock, hidden: hidden, resolved: resolved,
            place: place)
    }
}

extension TestPlace {
    /// The text of a note's document in a library file, as a new library
    /// that takes it holds it. The file is copied first.
    fileprivate func text(of noteID: String, in file: URL) throws -> String? {
        let copy = self.file("reading")
        try FileManager.default.copyItem(at: file, to: copy)
        let store = try Store(dataDir: root.appendingPathComponent("data-reader-\(UUID().uuidString)").path)
        _ = try store.folderAddTo(path: copy.path, device: Device(hardware: "mac-d", name: "Reader"))
        return try store.getDocument(noteId: noteID)?.content
    }
}
