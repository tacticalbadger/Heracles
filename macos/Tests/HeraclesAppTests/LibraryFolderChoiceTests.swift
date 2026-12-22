import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// Libraries and folders made for one test, under the temporary directory,
/// and removed with it.
@MainActor
private final class Scratch {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-folder-choice-\(UUID().uuidString)")
    let device = Device(hardware: "mac-a", name: "Study MacBook")

    deinit { try? FileManager.default.removeItem(at: root) }

    /// A new folder of that name.
    func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A library with an id. With notes, a page was made in it; without,
    /// it holds only the notebook it was born with.
    func library(withNotes: Bool) throws -> Store {
        let store = try Store(dataDir: root.appendingPathComponent("library-\(UUID().uuidString)").path)
        if withNotes {
            _ = try store.createNote(new: NewNote(title: "Trip"))
        }
        _ = try store.folderBegin(device: device)
        return store
    }

    /// Write the library's file and move it into the folder as
    /// `library.heracles`.
    func put(_ store: Store, into folder: URL) throws {
        let file = root.appendingPathComponent("outgoing-\(UUID().uuidString).heracles")
        _ = try store.folderWriteFile(path: file.path, device: device)
        let copy = try store.folderCopyId(device: device)
        _ = try folderPut(file: file.path, folder: folder.path, copyId: copy, expect: nil)
    }

    /// Something in the folder that is not Heracles's.
    func addOtherThings(to folder: URL) throws {
        try Data("receipts".utf8).write(to: folder.appendingPathComponent("Taxes.pdf"))
    }

    func look(at folder: URL) throws -> Look {
        let privateDir = try self.folder("private-\(UUID().uuidString)")
        return try folderLook(folder: folder.path, privateDir: privateDir.path, seen: nil, readAnyway: true)
    }

    /// What this Mac, holding `mine`, decides about the folder.
    func decide(_ folder: URL, for mine: Store, formerIDs: [String] = []) throws -> FolderChoice {
        let look = try self.look(at: folder)
        let innerURL = folder.appendingPathComponent("Heracles", isDirectory: true)
        let inner = FileManager.default.fileExists(atPath: innerURL.path) ? try self.look(at: innerURL) : nil
        let libraryID = try mine.folderLibraryId()
        let neverUsed = try mine.folderNeverUsed()
        return FolderChoice.decide(
            folder: folder, look: look, inner: inner, libraryID: libraryID, formerIDs: formerIDs, neverUsed: neverUsed)
    }
}

/// Preferences of their own, removed when the test ends.
private final class Preferences {
    let name = "heracles-folder-choice-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: name))
    }

    deinit { defaults.removePersistentDomain(forName: name) }
}

@MainActor
struct LibraryFolderChoiceTests {
    // MARK: Whether this run uses a folder

    @Test func aTrialOrATestUsesNoFolderWhateverWasChosen() {
        let chosen = URL(fileURLWithPath: "/Volumes/Shared/Notes", isDirectory: true)
        let environment = ["HERACLES_DATA_DIR": "/tmp/heracles-trial"]
        #expect(LibraryFolderPolicy.folder(environment: environment, chosen: chosen) == nil)
    }

    @Test func aTrialNamesItsFolderInTheEnvironment() {
        let chosen = URL(fileURLWithPath: "/Volumes/Shared/Notes", isDirectory: true)
        let environment = ["HERACLES_DATA_DIR": "/tmp/heracles-trial", "HERACLES_LIBRARY_FOLDER": "/tmp/heracles-shared"]
        let folder = LibraryFolderPolicy.folder(environment: environment, chosen: chosen)
        #expect(folder?.path == "/tmp/heracles-shared")
    }

    @Test func anOrdinaryRunUsesWhatWasChosen() {
        let chosen = URL(fileURLWithPath: "/Volumes/Shared/Notes", isDirectory: true)
        #expect(LibraryFolderPolicy.folder(environment: [:], chosen: chosen) == chosen)
        #expect(LibraryFolderPolicy.folder(environment: [:], chosen: nil) == nil)
    }

    // MARK: The choice, in the preferences

    @Test func theChoiceIsKeptAndFollowsAFolderThatWasRenamed() throws {
        let scratch = Scratch()
        let preferences = try Preferences()
        let folder = try scratch.folder("Notes")
        LibraryFolderSetting(defaults: preferences.defaults).folder = folder

        let renamed = scratch.root.appendingPathComponent("Notes Shared", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: renamed)

        let read = LibraryFolderSetting(defaults: preferences.defaults).folder
        #expect(read?.resolvingSymlinksInPath().path == renamed.resolvingSymlinksInPath().path)
        // The path beside the bookmark follows it too.
        let path = preferences.defaults.string(forKey: "libraryFolderPath")
        #expect(path.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == renamed.resolvingSymlinksInPath().path)
    }

    @Test func aFolderThatIsGoneIsStillNamed() throws {
        let scratch = Scratch()
        let preferences = try Preferences()
        let folder = try scratch.folder("Notes")
        LibraryFolderSetting(defaults: preferences.defaults).folder = folder
        try FileManager.default.removeItem(at: folder)

        let read = LibraryFolderSetting(defaults: preferences.defaults).folder
        #expect(read?.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
    }

    @Test func clearingItForgetsBoth() throws {
        let scratch = Scratch()
        let preferences = try Preferences()
        let setting = LibraryFolderSetting(defaults: preferences.defaults)
        setting.folder = try scratch.folder("Notes")
        #expect(preferences.defaults.data(forKey: "libraryFolderBookmark") != nil)
        #expect(preferences.defaults.string(forKey: "libraryFolderPath") != nil)

        setting.folder = nil
        #expect(setting.folder == nil)
        #expect(preferences.defaults.object(forKey: "libraryFolderBookmark") == nil)
        #expect(preferences.defaults.object(forKey: "libraryFolderPath") == nil)
    }

    // MARK: The Device of this Mac

    @Test func theDeviceComesFromTheEnvironmentInATrial() {
        let device = ThisMac.device(
            environment: ["HERACLES_DATA_DIR": "/tmp/heracles-trial", "HERACLES_DEVICE": "mac-a|Study MacBook"])
        #expect(device == Device(hardware: "mac-a", name: "Study MacBook"))
    }

    @Test func anOrdinaryRunIsAlwaysThisMacWhateverTheEnvironmentNames() {
        let device = ThisMac.device(environment: ["HERACLES_DEVICE": "mac-a|Study MacBook"])
        #expect(device != Device(hardware: "mac-a", name: "Study MacBook"))
        let hasHardware = !device.hardware.isEmpty
        #expect(hasHardware)
    }

    @Test func withNoFolderTheMacIsNeverReadAndWithOneItIsReadOffTheMainThread() async throws {
        let place = TestPlace()
        let mac = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: nil)
        // Whether each making of the Device was on the main thread.
        let made = Box<[Bool]>([])
        let sync = LibraryFolderSync(
            model: mac.model,
            device: {
                made.change { $0.append(Thread.isMainThread) }
                return Device(hardware: "mac-a", name: "Study MacBook")
            }, folder: nil, outside: mac.sync.outside)

        // Launch, and the round quitting runs, with no folder.
        let launched = sync.launch()
        #expect(launched == nil)
        await sync.round()
        #expect(made.value.isEmpty)

        sync.use(try place.folder("Shared"))
        await sync.round()
        await sync.round()
        #expect(made.value == [false])
    }

    @Test func withoutOneItHasAHardwareIdAndAName() {
        let device = ThisMac.device(environment: [:])
        // The hardware id is never shown, even when this fails.
        let hasHardware = !device.hardware.isEmpty
        #expect(hasHardware)
        #expect(!device.name.isEmpty)
    }

    // MARK: What to do with a folder that was chosen, one test for each row

    @Test func anEmptyFolderIsWrittenTo() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .write(folder))
    }

    @Test func aFolderHoldingThisLibraryIsJoined() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        try scratch.put(mine, into: folder)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .join(folder))
    }

    @Test func aFolderHoldingALibraryThisMacHadBeforeIsJoined() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let before = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        try scratch.put(before, into: folder)
        let formerID = try before.folderLibraryId() ?? ""
        #expect(!formerID.isEmpty)
        let asAnother = try scratch.decide(folder, for: mine)
        #expect(asAnother == .ask(folder))
        let asFormer = try scratch.decide(folder, for: mine, formerIDs: [formerID])
        #expect(asFormer == .join(folder))
    }

    @Test func aMacNeverUsedTakesTheFoldersLibrary() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: false)
        let theirs = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .takeTheirs(folder))
    }

    @Test func aLibraryNeverUsedInTheFolderIsWrittenOver() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let theirs = try scratch.library(withNotes: false)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .writeOver(folder))
    }

    @Test func aLibraryInTheFolderWhoseNotebookHasTextIsNotWrittenOver() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let theirs = try scratch.library(withNotes: false)
        try typeIntoTheFirstNotebook(AppModel(store: theirs), "Call the plumber on Tuesday")
        let neverUsed = try theirs.folderNeverUsed()
        #expect(!neverUsed)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        let inFolder = try scratch.look(at: folder).file
        #expect(inFolder?.neverUsed == false)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .ask(folder))
    }

    @Test func twoLibrariesWithNotesAreAskedAbout() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let theirs = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .ask(folder))
    }

    @Test func bothNeverUsedTakesTheFolders() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: false)
        let theirs = try scratch.library(withNotes: false)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .takeTheirs(folder))
    }

    @Test func aFolderOfOtherThingsGetsAHeraclesFolder() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Documents")
        try scratch.addOtherThings(to: folder)
        let inner = folder.appendingPathComponent("Heracles", isDirectory: true)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .write(inner))
    }

    @Test func anExistingHeraclesFolderIsJudgedByTheSameTable() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Documents")
        try scratch.addOtherThings(to: folder)
        let inner = try scratch.folder("Documents/Heracles")
        try scratch.put(mine, into: inner)
        let holdingThis = try scratch.decide(folder, for: mine)
        #expect(holdingThis == .join(inner))

        let theirs = try scratch.library(withNotes: true)
        let other = try scratch.folder("Desktop")
        try scratch.addOtherThings(to: other)
        let otherInner = try scratch.folder("Desktop/Heracles")
        try scratch.put(theirs, into: otherInner)
        let holdingAnother = try scratch.decide(other, for: mine)
        #expect(holdingAnother == .ask(otherInner))
    }

    @Test func aHeraclesFolderOfOtherThingsAsksForAnEmptyOne() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Documents")
        try scratch.addOtherThings(to: folder)
        let inner = try scratch.folder("Documents/Heracles")
        try scratch.addOtherThings(to: inner)
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .needsAnEmptyFolder)
    }

    @Test func aFolderOfOtherThingsWithALibraryThatCannotBeReadIsStillJoined() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let garbage = Data("what a service leaves while it is still bringing a file down".utf8)

        let folder = try scratch.folder("Documents")
        try Data("a list".utf8).write(to: folder.appendingPathComponent("notes.txt"))
        try garbage.write(to: folder.appendingPathComponent("library.heracles"))
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .join(folder))

        let other = try scratch.folder("Desktop")
        try Data("a list".utf8).write(to: other.appendingPathComponent("notes.txt"))
        let inner = try scratch.folder("Desktop/Heracles")
        try Data("a list".utf8).write(to: inner.appendingPathComponent("notes.txt"))
        try garbage.write(to: inner.appendingPathComponent("library.heracles"))
        let innerChoice = try scratch.decide(other, for: mine)
        #expect(innerChoice == .join(inner))
    }

    @Test func aNewerLibraryFileIsJoined() throws {
        let scratch = Scratch()
        let mine = try scratch.library(withNotes: true)
        let theirs = try scratch.library(withNotes: true)
        let folder = try scratch.folder("Notes")
        try scratch.put(theirs, into: folder)
        try makeNewer(folder.appendingPathComponent("library.heracles"))
        let choice = try scratch.decide(folder, for: mine)
        #expect(choice == .join(folder))
    }

    @Test func aFolderMovedToTheTrashIsNotFollowed() throws {
        let scratch = Scratch()
        let preferences = try Preferences()
        let folder = try scratch.folder("Notes")
        LibraryFolderSetting(defaults: preferences.defaults).folder = folder
        let bookmark = preferences.defaults.data(forKey: "libraryFolderBookmark")

        // A Trash of the test's own, never the real one.
        let trash = try scratch.folder(".Trash")
        try FileManager.default.moveItem(at: folder, to: trash.appendingPathComponent("Notes", isDirectory: true))

        let read = LibraryFolderSetting(defaults: preferences.defaults).folder
        #expect(read?.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
        // Nor is the bookmark made again where the folder now is.
        #expect(preferences.defaults.data(forKey: "libraryFolderBookmark") == bookmark)
        #expect(preferences.defaults.string(forKey: "libraryFolderPath") == folder.path)
    }
}
