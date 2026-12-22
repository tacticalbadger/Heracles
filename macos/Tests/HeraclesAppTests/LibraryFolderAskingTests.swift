import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// Preferences of their own, removed when the test ends.
private final class OwnPreferences {
    let name = "heracles-folder-asking-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: name))
    }

    deinit { defaults.removePersistentDomain(forName: name) }

    /// The path kept as the chosen folder, or nil when none is.
    var chosenPath: String? { defaults.string(forKey: LibraryFolderSetting.pathKey) }
}

/// A Mac that has chosen no folder yet, whose choice is kept in preferences
/// of the test's own. Its rounds are started by the test alone: the timers
/// are an hour long and the folder is not watched.
@MainActor
private func choosingMac(
    _ place: TestPlace, _ hardware: String, _ name: String, preferences: OwnPreferences
) throws -> TestMac {
    let mac = try place.mac(Device(hardware: hardware, name: name), folder: nil)
    return mac.choosing(preferences)
}

extension TestMac {
    /// The same Mac, choosing with preferences of the test's own, its core's
    /// calls made through `core`, and rounds that start by themselves after
    /// these delays.
    fileprivate func choosing(
        _ preferences: OwnPreferences, core: FolderCore? = nil, afterAChange: Duration = .seconds(3600),
        every: Duration = .seconds(3600)
    ) -> TestMac {
        let sync = LibraryFolderSync(
            model: model, device: device, folder: nil, setting: LibraryFolderSetting(defaults: preferences.defaults),
            outside: sync.outside, core: core, afterAChange: afterAChange, every: every)
        sync.watchesFolder = false
        return TestMac(
            model: model, sync: sync, trashed: trashed, device: device, clock: clock, hidden: hidden, resolved: resolved,
            place: place)
    }
}

/// An editor that, when asked to hand over what it holds, saves a new page:
/// typing that makes a library used at the last moment.
private final class TypingEditor: Flushable {
    let store: Store
    let title: String

    init(store: Store, title: String) {
        self.store = store
        self.title = title
    }

    func flush() async {
        _ = try? store.createNote(new: NewNote(kind: .page, title: title))
    }
}

/// Wait until `done`, for at most a minute.
@MainActor
private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while !done(), ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(20))
    }
    return done()
}

/// A core whose look of the folder waits, off the main thread, until it is
/// let go. `entered` is true once a look has begun.
private func slowLook(_ store: Store, entered: Box<Bool>, letGo: Box<Bool>) -> FolderCore {
    var core = FolderCore.real(store)
    let look = core.look
    core.look = { folder, privateDir, seen, readAnyway in
        entered.value = true
        let deadline = Date().addingTimeInterval(60)
        while !letGo.value, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        return try look(folder, privateDir, seen, readAnyway)
    }
    return core
}

/// The titles in a database file that `folderUse` set aside, as the core
/// reads them when it is opened as a library of its own.
private func titles(inSetAside file: URL, _ place: TestPlace) throws -> [String] {
    let dataDir = place.root.appendingPathComponent("data-set-aside-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: file, to: dataDir.appendingPathComponent("heracles.db"))
    let store = try Store(dataDir: dataDir.path)
    return try store.listNotes().map(\.title).sorted()
}

/// A Mac in a trial run: the folder it uses is the one the environment
/// names, as the policy reads it, and it keeps no choice anywhere.
@MainActor
private func trialMac(
    _ place: TestPlace, _ hardware: String, _ name: String, given: URL, core: ((Store) -> FolderCore)? = nil
) throws -> TestMac {
    let mac = try place.mac(Device(hardware: hardware, name: name), folder: nil)
    let environment = ["HERACLES_DATA_DIR": place.root.path, "HERACLES_LIBRARY_FOLDER": given.path]
    let elsewhere = place.root.appendingPathComponent("Chosen before", isDirectory: true)
    let folder = LibraryFolderPolicy.folder(environment: environment, chosen: elsewhere)
    let sync = LibraryFolderSync(
        model: mac.model, device: mac.device, folder: folder, outside: mac.sync.outside, core: core?(mac.store),
        afterAChange: .seconds(3600), every: .seconds(3600), trial: true)
    sync.watchesFolder = false
    return TestMac(
        model: mac.model, sync: sync, trashed: mac.trashed, device: mac.device, clock: mac.clock, hidden: mac.hidden,
        resolved: mac.resolved, place: place)
}

/// The same place, whatever the symbolic links on the way to it.
private func samePlace(_ path: String?, _ url: URL) -> Bool {
    path.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == url.resolvingSymlinksInPath().path
}

private func libraryFile(in folder: URL) -> URL {
    folder.appendingPathComponent("library.heracles")
}

@MainActor
struct LibraryFolderAskingTests {
    // MARK: Choosing

    @Test func choosingAnEmptyFolderPutsTheLibraryInIt() async throws {
        let place = TestPlace()
        let preferences = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferences)
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")

        let choice = await a.sync.choose(folder)

        #expect(choice == .write(folder))
        #expect(try place.titles(in: libraryFile(in: folder)).contains("Garden plan"))
        #expect(samePlace(preferences.chosenPath, folder))
        #expect(a.sync.madeInside == nil)
        let upToDate = if case .upToDate = a.sync.state { true } else { false }
        #expect(upToDate)
    }

    @Test func choosingAFolderOfOtherThingsMakesAHeraclesFolder() async throws {
        let place = TestPlace()
        let preferences = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferences)
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let folder = try place.folder("Documents")
        let notes = folder.appendingPathComponent("notes.txt")
        let words = Data("a list of seeds".utf8)
        try words.write(to: notes)
        let inner = folder.appendingPathComponent("Heracles", isDirectory: true)

        let choice = await a.sync.choose(folder)

        #expect(choice == .write(inner))
        #expect(a.sync.madeInside == inner)
        #expect(try Data(contentsOf: notes) == words)
        #expect(!FileManager.default.fileExists(atPath: libraryFile(in: folder).path))
        #expect(try place.titles(in: libraryFile(in: inner)).contains("Garden plan"))
        #expect(samePlace(preferences.chosenPath, inner))
    }

    @Test func aSecondMacNeverUsedSimplyTakesTheLibrary() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)

        let choice = await b.sync.choose(folder)

        #expect(choice == .takeTheirs(folder))
        #expect(b.sync.pending == nil)
        #expect(try b.titles().contains("Garden plan"))
        #expect(samePlace(preferencesB.chosenPath, folder))
        // Nothing of the person's was set aside, so the sheet says nothing of it.
        #expect(b.sync.setAside == nil)
        let privateFolder = try #require(b.model.privateFolder)
        let backups = privateFolder.deletingLastPathComponent().appendingPathComponent("backups")
        let names = try FileManager.default.contentsOfDirectory(atPath: backups.path)
        #expect(names.contains { $0.hasPrefix("set-aside-") })
    }

    @Test func aSecondMacWithNotesIsAsked() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))

        let choice = await b.sync.choose(folder)

        #expect(choice == .ask(folder))
        #expect(b.sync.pending != nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
        #expect(preferencesB.chosenPath == nil)
        #expect(try !b.titles().contains("Garden plan"))

        await b.sync.answer(.addMine)

        #expect(b.sync.pending == nil)
        let onB = try b.titles()
        #expect(onB.contains("Garden plan") && onB.contains("Shopping list"))
        #expect(samePlace(preferencesB.chosenPath, folder))
        await a.sync.round()
        #expect(try a.titles().contains("Shopping list"))
    }

    @Test func usingThatLibrarySetsThisMacsNotesAsideAndSaysWhere() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))

        await b.sync.answer(.useThat)

        let setAside = try #require(b.sync.setAside)
        #expect(FileManager.default.fileExists(atPath: setAside.path))
        let onB = try b.titles()
        #expect(onB.contains("Garden plan"))
        #expect(!onB.contains("Shopping list"))
        #expect(samePlace(preferencesB.chosenPath, folder))
        // What was set aside is this Mac's library, as the core reads it.
        let keptAside = try titles(inSetAside: setAside, place)
        #expect(keptAside.contains("Shopping list"))
    }

    // MARK: Text typed into the first notebook

    @Test func aMacWhoseOnlyNotebookHasTextInItIsAsked() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        // B's first notebook, and nothing else, holds what was typed there.
        let notebook = try typeIntoTheFirstNotebook(b.model, "Call the plumber on Tuesday")
        let neverUsed = try b.store.folderNeverUsed()
        #expect(!neverUsed)

        let choice = await b.sync.choose(folder)

        #expect(choice == .ask(folder))
        #expect(b.sync.pending != nil)
        #expect(preferencesB.chosenPath == nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
        #expect(try b.text(of: notebook)?.contains("Call the plumber on Tuesday") == true)
        #expect(try !b.titles().contains("Garden plan"))
    }

    @Test func addingKeepsTheTextTypedIntoTheFirstNotebook() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let notebook = try typeIntoTheFirstNotebook(b.model, "Call the plumber on Tuesday")
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))

        let answered = await b.sync.answer(.addMine)

        #expect(answered == .done)
        #expect(b.sync.pending == nil)
        #expect(b.sync.setAside == nil)
        #expect(try b.text(of: notebook)?.contains("Call the plumber on Tuesday") == true)
        #expect(try b.titles().contains("Garden plan"))
        #expect(samePlace(preferencesB.chosenPath, folder))
        await a.sync.round()
        #expect(try a.text(of: notebook)?.contains("Call the plumber on Tuesday") == true)
        #expect(try a.titles().contains("Garden plan"))
    }

    @Test func anAnswerToAddIsNeverCarriedOutAsAReplacement() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        // The question waits, though by now the table would have B, never
        // used, simply take the folder's library.
        b.sync.pending = LibraryFolderSync.Pending(folder: folder, madeInside: nil)
        let neverUsed = try b.store.folderNeverUsed()
        #expect(neverUsed)

        let answered = await b.sync.answer(.addMine)

        #expect(answered == .done)
        #expect(b.sync.pending == nil)
        #expect(b.sync.setAside == nil)
        #expect(try b.titles().contains("Garden plan"))
        #expect(samePlace(preferencesB.chosenPath, folder))
        // `folderUse` sets this Mac's library aside before it replaces it; adding sets nothing aside.
        let privateFolder = try #require(b.model.privateFolder)
        let backups = privateFolder.deletingLastPathComponent().appendingPathComponent("backups")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: backups.path)) ?? []
        #expect(!names.contains { $0.hasPrefix("set-aside-") })
    }

    @Test func cancellingLeavesEverythingAsItWas() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        let titles = try b.titles()
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))

        await b.sync.answer(.cancel)

        #expect(b.sync.pending == nil)
        #expect(b.sync.folder == nil)
        #expect(b.sync.state == .off)
        #expect(preferencesB.chosenPath == nil)
        #expect(try b.titles() == titles)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    @Test func twoMacsPointedAtAnEmptyFolderBeforeEitherSawTheOther() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)

        // B wrote its own library to the folder before it saw A's, and the
        // service kept B's file.
        _ = try b.store.folderBegin(device: b.device)
        let written = place.file("kitchen")
        _ = try b.store.folderWriteFile(path: written.path, device: b.device)
        _ = try FileManager.default.replaceItemAt(libraryFile(in: folder), withItemAt: written)
        let bytes = try Data(contentsOf: libraryFile(in: folder))

        await a.sync.round()

        let different = if case .different = a.sync.state { true } else { false }
        #expect(different)
        #expect(a.sync.attention != nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)

        await a.sync.answer(.addMine)
        let choice = await b.sync.choose(folder)
        #expect(choice == .join(folder))
        await a.sync.round()

        let onA = try a.titles()
        let onB = try b.titles()
        #expect(onA.contains("Garden plan") && onA.contains("Shopping list"))
        #expect(onB.contains("Garden plan") && onB.contains("Shopping list"))
        let idA = try a.store.folderLibraryId()
        let idB = try b.store.folderLibraryId()
        #expect(idA != nil)
        #expect(idA == idB)
    }

    @Test func aLibraryNeverUsedInTheFolderIsWrittenOverWithoutAsking() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        let folder = try place.folder("Shared")
        // A Mac never used put its library in the folder first.
        _ = await b.sync.choose(folder)
        let before = try place.inspect(libraryFile(in: folder))
        #expect(before.neverUsed)
        try a.page("Garden plan")

        let choice = await a.sync.choose(folder)

        #expect(choice == .writeOver(folder))
        #expect(a.sync.pending == nil)
        let after = try place.inspect(libraryFile(in: folder))
        let idA = try a.store.folderLibraryId()
        #expect(after.libraryId == idA)
        #expect(try place.titles(in: libraryFile(in: folder)).contains("Garden plan"))
        #expect(samePlace(preferencesA.chosenPath, folder))
    }

    @Test func aStrayOfThisMacsFormerLibraryIsJoinedAndTrashedByTheAnswer() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)

        // A copy of B's library, which once shared a folder with it, holds a
        // page B never saw. A service left its file in this folder.
        _ = try b.store.folderBegin(device: b.device)
        let mine = place.file("kitchen")
        _ = try b.store.folderWriteFile(path: mine.path, device: b.device)
        let loft = try Store(dataDir: place.root.appendingPathComponent("data-loft-\(UUID().uuidString)").path)
        let loftDevice = Device(hardware: "mac-c", name: "Loft iMac")
        _ = try loft.folderAddTo(path: mine.path, device: loftDevice)
        _ = try loft.createNote(new: NewNote(kind: .page, title: "Packing list"))
        let strayFile = place.file("stray")
        _ = try loft.folderWriteFile(path: strayFile.path, device: loftDevice)
        let stray = folder.appendingPathComponent("library (Kitchen MacBook).heracles")
        try FileManager.default.copyItem(at: strayFile, to: stray)

        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))
        await b.sync.answer(.addMine)

        let onB = try b.titles()
        #expect(onB.contains("Packing list"))
        #expect(onB.contains("Garden plan") && onB.contains("Shopping list"))
        #expect(b.trashed.value.map(\.lastPathComponent).contains("library (Kitchen MacBook).heracles"))
        #expect(!FileManager.default.fileExists(atPath: stray.path))
        #expect(try place.titles(in: libraryFile(in: folder)).contains("Packing list"))
    }

    // MARK: Stopping

    @Test func stoppingLeavesTheFolderAlone() async throws {
        let place = TestPlace()
        let preferences = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        // Rounds that would start by themselves soon after a change, and
        // often besides, while the folder is in use.
        let a = a0.choosing(preferences, afterAChange: .milliseconds(50), every: .milliseconds(200))
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        let libraryID = try a.store.folderLibraryId()

        a.sync.stop()

        #expect(a.sync.state == .off)
        #expect(a.sync.folder == nil)
        #expect(preferences.chosenPath == nil)
        #expect(try a.store.folderLibraryId() == libraryID)
        let rounds = a.sync.roundsRun
        try a.page("Shopping list")
        // Nothing should start a round: a short wait, for something that must not happen.
        try await Task.sleep(for: .seconds(1))
        #expect(a.sync.roundsRun == rounds)
        await a.sync.round()
        #expect(a.sync.state == .off)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    @Test func stoppingDuringARoundLeavesTheFolderAlone() async throws {
        let (a, b0, folder) = try twoMacs()
        await a.sync.round()
        try a.page("Seed order")
        await a.sync.round()
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        try b0.page("Shopping list")
        let entered = Box(false)
        let letGo = Box(false)
        let joins = Box(0)
        let puts = Box(0)
        let carries = Box(0)
        var core = slowLook(b0.store, entered: entered, letGo: letGo)
        let join = core.join
        let put = core.put
        let carry = core.carry
        core.join = { path, device in
            joins.change { $0 += 1 }
            return try join(path, device)
        }
        core.put = { file, into, copyID, expect in
            puts.change { $0 += 1 }
            return try put(file, into, copyID, expect)
        }
        core.carry = { into in
            carries.change { $0 += 1 }
            return try carry(into)
        }
        let b = b0.with(core: core)
        let titles = try b.titles()

        let round = Task { await b.sync.round() }
        let looking = await wait { entered.value }
        #expect(looking)
        b.sync.stop()
        letGo.value = true
        await round.value

        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
        #expect(joins.value == 0)
        #expect(puts.value == 0)
        #expect(carries.value == 0)
        #expect(try b.titles() == titles)
        #expect(b.sync.state == .off)
        #expect(b.sync.folder == nil)
    }

    // MARK: When something fails

    @Test func aFolderThatCannotBeLookedAtIsNotUsed() async throws {
        let place = TestPlace()
        let preferences = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let unreachable = try place.folder("Unplugged")
        var core = FolderCore.real(a0.store)
        let look = core.look
        core.look = { folder, privateDir, seen, readAnyway in
            if URL(fileURLWithPath: folder).lastPathComponent == unreachable.lastPathComponent {
                throw CoreError.Io(message: "The disk was unplugged.")
            }
            return try look(folder, privateDir, seen, readAnyway)
        }
        let a = a0.choosing(preferences, core: core)
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let inUse = try place.folder("Shared")
        _ = await a.sync.choose(inUse)
        let bytes = try Data(contentsOf: libraryFile(in: inUse))
        let titles = try a.titles()
        let state = a.sync.state

        let choice = await a.sync.choose(unreachable)

        #expect(choice == .cannotBeReached(unreachable))
        #expect(samePlace(preferences.chosenPath, inUse))
        #expect(a.sync.folder == inUse)
        #expect(a.sync.state == state)
        #expect(a.sync.watching)
        #expect(a.sync.pending == nil)
        #expect(!FileManager.default.fileExists(atPath: libraryFile(in: unreachable).path))
        #expect(try Data(contentsOf: libraryFile(in: inUse)) == bytes)
        #expect(try a.titles() == titles)
    }

    @Test func aWriteOverThatFailsKeepsNothing() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        var core = FolderCore.real(a0.store)
        core.put = { _, _, _, _ in throw CoreError.Io(message: "The folder is read-only.") }
        let a = a0.choosing(preferencesA, core: core)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        let folder = try place.folder("Shared")
        _ = await b.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        try a.page("Garden plan")

        let choice = await a.sync.choose(folder)

        #expect(choice == .cannotBeReached(folder))
        #expect(preferencesA.chosenPath == nil)
        #expect(a.sync.folder == nil)
        #expect(a.sync.state == .off)
        #expect(a.sync.pending == nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    @Test func aWriteOverRefusedIsChosenAgainFromAFreshLook() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        let folder = try place.folder("Shared")
        // Between the look and the put, a third Mac's library with notes
        // takes the place of the one never used.
        let (loft, _) = try place.anotherLibrary(withPage: "Packing list")
        let replaced = Box(false)
        let carries = Box(0)
        var core = FolderCore.real(a0.store)
        let put = core.put
        let carry = core.carry
        core.put = { file, into, copyID, expect in
            if !replaced.value {
                replaced.value = true
                let arriving = URL(fileURLWithPath: into).appendingPathComponent(".arriving-\(UUID().uuidString)")
                try FileManager.default.copyItem(at: loft, to: arriving)
                _ = try FileManager.default.replaceItemAt(
                    URL(fileURLWithPath: into).appendingPathComponent("library.heracles"), withItemAt: arriving)
            }
            return try put(file, into, copyID, expect)
        }
        core.carry = { into in
            carries.change { $0 += 1 }
            return try carry(into)
        }
        let a = a0.choosing(preferencesA, core: core)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        _ = await b.sync.choose(folder)
        try a.page("Garden plan")

        let choice = await a.sync.choose(folder)

        #expect(choice == .ask(folder))
        #expect(a.sync.pending != nil)
        #expect(preferencesA.chosenPath == nil)
        let inFolder = try place.titles(in: libraryFile(in: folder))
        #expect(inFolder.contains("Packing list"))
        #expect(!inFolder.contains("Garden plan"))
        // Nothing of this Mac's was carried into a folder it did not get.
        #expect(carries.value == 0)
    }

    @Test func aMacThatGainsANoteWhileChoosingIsAskedInstead() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        // B holds nothing yet, but an open editor saves a page when asked to hand over.
        let editor = TypingEditor(store: b.store, title: "Seed order")
        b.model.register(editor)

        let choice = await b.sync.choose(folder)

        #expect(choice == .ask(folder))
        #expect(b.sync.pending != nil)
        #expect(try b.titles().contains("Seed order"))
        #expect(preferencesB.chosenPath == nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
        _ = editor
    }

    @Test func anAnswerThatFailsLeavesTheQuestionWaiting() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b0 = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: nil)
        // Once spoilt, the private copy of the folder's file is not a library:
        // the core's call to take it in fails.
        let spoilt = Box(false)
        let garbage = place.file("garbage")
        try Data("not a library".utf8).write(to: garbage)
        var core = FolderCore.real(b0.store)
        let look = core.look
        core.look = { folder, privateDir, seen, readAnyway in
            var found = try look(folder, privateDir, seen, readAnyway)
            if spoilt.value, found.copy != nil { found.copy = garbage.path }
            return found
        }
        let b = b0.choosing(preferencesB, core: core)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        let titles = try b.titles()
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))
        spoilt.value = true

        for answer in [LibraryFolderSync.Answer.addMine, .useThat] {
            let answered = await b.sync.answer(answer)

            #expect(answered == .failed)
            #expect(b.sync.pending != nil)
            #expect(b.sync.state == .off)
            #expect(b.sync.folder == nil)
            #expect(b.sync.setAside == nil)
            #expect(preferencesB.chosenPath == nil)
            #expect(try b.titles() == titles)
            #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
        }
    }

    @Test func anAnswerToAFolderThatChangedFollowsTheTableAgain() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))
        // Meanwhile a library never used took the place of A's.
        let loft = try Store(dataDir: place.root.appendingPathComponent("data-loft-\(UUID().uuidString)").path)
        _ = try loft.folderBegin(device: Device(hardware: "mac-c", name: "Loft iMac"))
        let unused = place.file("loft")
        _ = try loft.folderWriteFile(path: unused.path, device: Device(hardware: "mac-c", name: "Loft iMac"))
        _ = try FileManager.default.replaceItemAt(libraryFile(in: folder), withItemAt: unused)

        let answered = await b.sync.answer(.useThat)

        #expect(answered == .chose(.writeOver(folder)))
        #expect(b.sync.pending == nil)
        #expect(b.sync.setAside == nil)
        #expect(try b.titles().contains("Shopping list"))
        let after = try place.inspect(libraryFile(in: folder))
        let idB = try b.store.folderLibraryId()
        #expect(after.libraryId == idB)
        #expect(samePlace(preferencesB.chosenPath, folder))
    }

    @Test func closingTheSheetWhileChoosingForgetsTheQuestion() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b0 = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: nil)
        let entered = Box(false)
        let letGo = Box(false)
        let b = b0.choosing(preferencesB, core: slowLook(b0.store, entered: entered, letGo: letGo))
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        b.sync.sheetOpened()

        let choosing = Task { await b.sync.choose(folder) }
        let looking = await wait { entered.value }
        #expect(looking)
        // While the look runs the sheet says so, and its buttons are off.
        #expect(b.sync.isLooking)
        #expect(b.sync.isBusy)
        b.sync.sheetClosed()
        letGo.value = true
        let choice = await choosing.value

        #expect(choice == .ask(folder))
        #expect(b.sync.pending == nil)
        #expect(!b.sync.isAsking)
        #expect(!b.sync.isLooking)
        #expect(b.sync.state == .off)
        #expect(preferencesB.chosenPath == nil)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    @Test func aSecondChoiceWhileOneRunsStartsNothing() async throws {
        let place = TestPlace()
        let preferences = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let entered = Box(false)
        let letGo = Box(false)
        let a = a0.choosing(preferences, core: slowLook(a0.store, entered: entered, letGo: letGo))
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let folder = try place.folder("Shared")
        let other = try place.folder("Elsewhere")

        let first = Task { await a.sync.choose(folder) }
        let looking = await wait { entered.value }
        #expect(looking)
        // A second open panel's choice, made while the first is carried out.
        let second = await a.sync.choose(other)

        #expect(second == nil)
        letGo.value = true
        let choice = await first.value
        #expect(choice == .write(folder))
        #expect(samePlace(preferences.chosenPath, folder))
        let inOther = try FileManager.default.contentsOfDirectory(atPath: other.path)
        #expect(inOther.isEmpty)
    }

    @Test func aTrialRunChoosesNoOtherFolderAndDoesNotStop() async throws {
        let place = TestPlace()
        let given = try place.folder("Given")
        let a = try trialMac(place, "mac-a", "Study MacBook", given: given)
        defer { a.sync.stopWatching() }
        try a.page("Garden plan")
        let launched = a.sync.launch()
        await launched?.value
        let upToDate = if case .upToDate = a.sync.state { true } else { false }
        #expect(upToDate)
        let bytes = try Data(contentsOf: libraryFile(in: given))
        let state = a.sync.state
        let other = try place.folder("Elsewhere")

        let choice = await a.sync.choose(other)
        a.sync.stop()

        #expect(choice == .cannotBeReached(other))
        #expect(a.sync.folder == given)
        #expect(a.sync.state == state)
        #expect(a.sync.watching)
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path).isEmpty)
        #expect(try Data(contentsOf: libraryFile(in: given)) == bytes)
    }

    @Test func aSecondTrialCopyNeverUsedTakesTheFirstCopysLibraryAtLaunch() async throws {
        let place = TestPlace()
        let given = try place.folder("Given")
        let a = try trialMac(place, "mac-a", "Study MacBook", given: given)
        let b = try trialMac(place, "mac-b", "Kitchen MacBook", given: given)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        let first = a.sync.launch()
        await first?.value

        let second = b.sync.launch()
        await second?.value

        #expect(b.sync.pending == nil)
        #expect(try b.titles().contains("Garden plan"))
        #expect(b.sync.folder == given)
        let idA = try a.store.folderLibraryId()
        let idB = try b.store.folderLibraryId()
        #expect(idA == idB)
    }

    @Test func aTrialCopyWithNotesIsAskedAtLaunchAndItsDriverAnswers() async throws {
        let place = TestPlace()
        let given = try place.folder("Given")
        let a = try trialMac(place, "mac-a", "Study MacBook", given: given)
        let b = try trialMac(place, "mac-b", "Kitchen MacBook", given: given)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let first = a.sync.launch()
        await first?.value

        let second = b.sync.launch()
        await second?.value

        #expect(b.sync.pending != nil)
        #expect(b.sync.line == LibraryLocationView.question)
        #expect(b.sync.attention == LibraryLocationView.question)
        let answered = await b.sync.answer(.addMine)
        #expect(answered == .done)
        let onB = try b.titles()
        #expect(onB.contains("Garden plan") && onB.contains("Shopping list"))
    }

    // MARK: Round 2

    @Test func theQuestionCanBePutAwayWhileAnAnswerRuns() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b0 = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: nil)
        let entered = Box(false)
        let letGo = Box(true)
        let b = b0.choosing(preferencesB, core: slowLook(b0.store, entered: entered, letGo: letGo))
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))
        #expect(b.sync.canAnswer)
        #expect(b.sync.canCancel)
        b.sync.sheetOpened()
        entered.value = false
        letGo.value = false

        let answering = Task { await b.sync.answer(.addMine) }
        let looking = await wait { entered.value }
        #expect(looking)
        // The answers and Cancel are off; the sheet can still be put away.
        #expect(!b.sync.canAnswer)
        #expect(!b.sync.canCancel)
        #expect(LibraryLocationView.doneIsAlwaysEnabled)
        b.sync.sheetClosed()
        letGo.value = true
        let answered = await answering.value

        // Putting the sheet away neither stops nor forgets the answer.
        #expect(answered == .done)
        #expect(b.sync.pending == nil)
        let onB = try b.titles()
        #expect(onB.contains("Garden plan") && onB.contains("Shopping list"))
        #expect(samePlace(preferencesB.chosenPath, folder))
    }

    @Test func aChoiceThatComesToNothingLeavesTheFolderInUseOwedItsChanges() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesC = try OwnPreferences()
        let a0 = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let c = try choosingMac(place, "mac-c", "Loft iMac", preferences: preferencesC)
        let other = try place.folder("Other")
        var core = FolderCore.real(a0.store)
        let put = core.put
        core.put = { file, into, copyID, expect in
            if URL(fileURLWithPath: into).lastPathComponent == other.lastPathComponent {
                throw CoreError.Io(message: "The folder is read-only.")
            }
            return try put(file, into, copyID, expect)
        }
        let a = a0.choosing(preferencesA, core: core)
        defer {
            a.sync.stopWatching()
            c.sync.stopWatching()
        }
        // A library never used is in the other folder.
        _ = await c.sync.choose(other)
        try a.page("Garden plan")
        let inUse = try place.folder("Shared")
        _ = await a.sync.choose(inUse)
        // A note typed just before another folder is chosen.
        try a.page("Seed order")

        let choice = await a.sync.choose(other)
        #expect(choice == .cannotBeReached(other))
        await a.sync.round()

        #expect(try place.titles(in: libraryFile(in: inUse)).contains("Seed order"))
    }

    @Test func aTrialWhoseFolderCannotBeReachedAtLaunchKeepsTrying() async throws {
        let place = TestPlace()
        let given = try place.folder("Given")
        let a = try trialMac(place, "mac-a", "Study MacBook", given: given) { store in
            var core = FolderCore.real(store)
            core.look = { _, _, _, _ in throw CoreError.Io(message: "The disk was unplugged.") }
            return core
        }
        defer { a.sync.stopWatching() }

        let launched = a.sync.launch()
        await launched?.value

        #expect(a.sync.watching)
        #expect(a.sync.folder == given)
        let unreachable = await wait {
            if case .unreachable = a.sync.state { return true }
            return false
        }
        #expect(unreachable)
    }

    @Test func aTrialsQuestionIsKeptWhenTheSheetIsClosed() async throws {
        let place = TestPlace()
        let given = try place.folder("Given")
        let entered = Box(false)
        let letGo = Box(false)
        let a = try trialMac(place, "mac-a", "Study MacBook", given: given)
        let b = try trialMac(place, "mac-b", "Kitchen MacBook", given: given) { store in
            slowLook(store, entered: entered, letGo: letGo)
        }
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let first = a.sync.launch()
        await first?.value
        b.sync.sheetOpened()

        let second = b.sync.launch()
        let looking = await wait { entered.value }
        #expect(looking)
        b.sync.sheetClosed()
        letGo.value = true
        await second?.value

        #expect(b.sync.pending != nil)
        // Cancel would do nothing in a trial, and is off; the answers work.
        #expect(!b.sync.canCancel)
        #expect(b.sync.canAnswer)
    }

    @Test func strayJoinedByAnAnswerIsTrashedOnlyOnceTheFolderHoldsIt() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b0 = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: nil)
        let failing = Box(false)
        var core = FolderCore.real(b0.store)
        let put = core.put
        core.put = { file, into, copyID, expect in
            if failing.value { throw CoreError.Io(message: "No space left on the folder's disk.") }
            return try put(file, into, copyID, expect)
        }
        let b = b0.choosing(preferencesB, core: core)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        // A stray of B's own library, holding a page B never saw.
        _ = try b.store.folderBegin(device: b.device)
        let mine = place.file("kitchen")
        _ = try b.store.folderWriteFile(path: mine.path, device: b.device)
        let loft = try Store(dataDir: place.root.appendingPathComponent("data-loft-\(UUID().uuidString)").path)
        let loftDevice = Device(hardware: "mac-c", name: "Loft iMac")
        _ = try loft.folderAddTo(path: mine.path, device: loftDevice)
        _ = try loft.createNote(new: NewNote(kind: .page, title: "Packing list"))
        let strayFile = place.file("stray")
        _ = try loft.folderWriteFile(path: strayFile.path, device: loftDevice)
        let stray = folder.appendingPathComponent("library (Kitchen MacBook).heracles")
        try FileManager.default.copyItem(at: strayFile, to: stray)
        let choice = await b.sync.choose(folder)
        #expect(choice == .ask(folder))
        failing.value = true

        await b.sync.answer(.addMine)

        #expect(FileManager.default.fileExists(atPath: stray.path))
        #expect(b.trashed.value.isEmpty)
        failing.value = false
        await b.sync.round()
        #expect(b.trashed.value.map(\.lastPathComponent).contains("library (Kitchen MacBook).heracles"))
        #expect(!FileManager.default.fileExists(atPath: stray.path))
        #expect(try place.titles(in: libraryFile(in: folder)).contains("Packing list"))
    }

    @Test func cancellingTheQuestionOfAFolderInUseStopsUsingIt() async throws {
        let place = TestPlace()
        let preferencesA = try OwnPreferences()
        let preferencesB = try OwnPreferences()
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferencesA)
        let b = try choosingMac(place, "mac-b", "Kitchen MacBook", preferences: preferencesB)
        defer {
            a.sync.stopWatching()
            b.sync.stopWatching()
        }
        try a.page("Garden plan")
        try b.page("Shopping list")
        let folder = try place.folder("Shared")
        _ = await a.sync.choose(folder)
        // B's own library took the folder's place, as a service may do.
        _ = try b.store.folderBegin(device: b.device)
        let written = place.file("kitchen")
        _ = try b.store.folderWriteFile(path: written.path, device: b.device)
        _ = try FileManager.default.replaceItemAt(libraryFile(in: folder), withItemAt: written)
        let bytes = try Data(contentsOf: libraryFile(in: folder))
        await a.sync.round()
        let different = if case .different = a.sync.state { true } else { false }
        #expect(different)
        let titles = try a.titles()

        await a.sync.answer(.cancel)

        #expect(a.sync.state == .off)
        #expect(a.sync.folder == nil)
        #expect(preferencesA.chosenPath == nil)
        #expect(try a.titles() == titles)
        #expect(try Data(contentsOf: libraryFile(in: folder)) == bytes)
    }

    // MARK: What is said

    @Test func theSheetSaysTheStateInTheSpecsWords() throws {
        let place = TestPlace()
        let a = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let saved = Date(timeIntervalSinceReferenceDate: 788_000_000)
        let other = LibraryFile(state: .good, libraryId: "another", fileId: nil, writtenBy: nil, neverUsed: false)
        let lines: [(LibraryFolderSync.State, String)] = [
            (.upToDate(saved), "Up to date. Last saved to the folder at \(saved.formatted(date: .omitted, time: .shortened))."),
            (.saving, "Saving to the folder…"),
            (.takingIn, "Taking in changes…"),
            (
                .unreachable(since: saved),
                "The folder can't be reached. Your notes are safe on this Mac and will be saved to the folder when it is back."
            ),
            (
                .newer,
                "The folder's library was written by a newer version of Heracles. Update Heracles on this Mac to carry on sharing it."
            ),
            (.different(other), "This folder already holds a Heracles library."),
            (
                .unreadable,
                "The library file in the folder couldn't be read. It has been set aside, and this Mac's library saved in its place."
            ),
            (
                .notJoined("no such table"),
                "The folder's library couldn't be taken in. Nothing was changed on this Mac or in the folder."
            ),
        ]
        for (state, line) in lines {
            a.sync.show(state)
            #expect(a.sync.line == line)
        }
        // What the sheet says of a choice or an answer not carried out, and of a trial run.
        #expect(LibraryLocationView.cannotBeReached == "That folder can't be reached. Nothing was changed.")
        #expect(LibraryLocationView.couldNotBeDone == "That couldn't be done. The folder was left as it was.")
        #expect(LibraryLocationView.trialRun == "This is a trial run. It uses only the folder it was started with.")
        #expect(LibraryLocationView.looking == "Looking at the folder…")
        #expect(LibraryLocationView.notice(for: .cannotBeReached(URL(fileURLWithPath: "/x"))) == LibraryLocationView.cannotBeReached)
        #expect(LibraryLocationView.notice(for: .needsAnEmptyFolder) == LibraryLocationView.needsAnEmptyFolder)
        // The question the sheet asks, in the design's words.
        #expect(LibraryLocationView.question == "This folder already holds a Heracles library.")
        #expect(
            LibraryLocationView.addMineSays == "Add This Mac's Notes to It keeps both sets of notes in one library. Nothing is lost.")
        #expect(
            LibraryLocationView.useThatSays
                == "Use That Library sets this Mac's notes aside in a file and replaces them with the folder's.")
        #expect(
            LibraryLocationView.needsAnEmptyFolder
                == "That folder holds other things, and so does the Heracles folder inside it. Choose an empty folder.")
    }

    @Test func withAFolderChosenAndNothingShownYetTheSheetSaysItIsLooking() throws {
        let place = TestPlace()
        let folder = try place.folder("Shared")
        let a = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: folder)
        let b = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: nil)

        #expect(a.sync.state == .off)
        #expect(a.sync.line == "Looking at the folder…")
        #expect(a.sync.attention == nil)
        #expect(b.sync.line == "The library is kept on this Mac only.")
    }

    @Test func theFootOfTheSidebarSpeaksOnlyWhenSomethingIsWrong() throws {
        let place = TestPlace()
        let a = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        let now = Date(timeIntervalSinceReferenceDate: 788_000_000)
        for quiet in [LibraryFolderSync.State.off, .upToDate(now), .saving, .takingIn] {
            a.sync.show(quiet)
            #expect(a.sync.attention == nil)
        }
        let other = LibraryFile(state: .good, libraryId: "another", fileId: nil, writtenBy: nil, neverUsed: false)
        for wrong in [LibraryFolderSync.State.unreachable(since: now), .newer, .different(other), .unreadable, .notJoined("x")] {
            a.sync.show(wrong)
            #expect(a.sync.attention == a.sync.line)
        }
    }
}
