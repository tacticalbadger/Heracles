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
    let sync = LibraryFolderSync(
        model: mac.model, device: mac.device, folder: nil, setting: LibraryFolderSetting(defaults: preferences.defaults),
        outside: mac.sync.outside, afterAChange: .seconds(3600), every: .seconds(3600))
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
        let a = try choosingMac(place, "mac-a", "Study MacBook", preferences: preferences)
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
        try a.page("Shopping list")
        await a.sync.round()
        #expect(a.sync.state == .off)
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
            (.different(other), "The folder holds a different library."),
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
