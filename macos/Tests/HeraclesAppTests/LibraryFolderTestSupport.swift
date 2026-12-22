import AppKit
import Foundation
import HeraclesCore
import SQLite3
import Testing

@testable import HeraclesApp

/// A value shared between a test and the stand-ins it gives a round, which
/// are called off the main thread.
final class Box<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value

    init(_ value: Value) {
        stored = value
    }

    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }

    func change(_ body: (inout Value) -> Void) {
        lock.withLock { body(&stored) }
    }
}

/// Everything one test makes, under the temporary directory, and removed
/// with it.
final class TestPlace {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-folder-round-\(UUID().uuidString)")

    /// When every Mac's clock starts.
    static let start = Date(timeIntervalSinceReferenceDate: 788_000_000)

    deinit { try? FileManager.default.removeItem(at: root) }

    /// A new folder of that name.
    func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A path of its own for a file, not yet made.
    func file(_ name: String) -> URL {
        root.appendingPathComponent("\(name)-\(UUID().uuidString).heracles")
    }

    /// A Mac: its library in a data folder of its own, and a round on
    /// `folder` whose clock, Trash and iCloud are stand-ins.
    @MainActor
    func mac(_ device: Device, folder: URL?) throws -> TestMac {
        let store = try Store(dataDir: root.appendingPathComponent("data-\(device.hardware)-\(UUID().uuidString)").path)
        let model = try AppModel(store: store)
        let clock = Box(Self.start)
        let trashed = Box<[URL]>([])
        let hidden = Box<[URL]>([])
        let resolved = Box(0)
        let outside = FolderOutside(
            now: { clock.value },
            trash: { url in
                trashed.change { $0.append(url) }
                try FileManager.default.removeItem(at: url)
            },
            hiddenVersions: { _ in hidden.value },
            resolveHiddenVersions: { _, versions in
                resolved.change { $0 += 1 }
                hidden.change { $0.removeAll { versions.contains($0) } }
            })
        let sync = LibraryFolderSync(model: model, device: device, folder: folder, outside: outside)
        return TestMac(
            model: model, sync: sync, trashed: trashed, device: device, clock: clock, hidden: hidden, resolved: resolved,
            place: self)
    }

    /// A library file of another library, made on a third Mac, holding a
    /// page of that title.
    func anotherLibrary(withPage title: String) throws -> (file: URL, id: String) {
        let device = Device(hardware: "mac-c", name: "Loft iMac")
        let store = try Store(dataDir: root.appendingPathComponent("data-mac-c-\(UUID().uuidString)").path)
        _ = try store.createNote(new: NewNote(kind: .page, title: title))
        let id = try store.folderBegin(device: device)
        let file = file("loft")
        _ = try store.folderWriteFile(path: file.path, device: device)
        return (file, id)
    }

    /// The titles a library file holds, as a new library that takes it
    /// would list them. The file is copied first: nothing opens the folder's.
    func titles(in file: URL) throws -> [String] {
        let copy = self.file("reading")
        try FileManager.default.copyItem(at: file, to: copy)
        let store = try Store(dataDir: root.appendingPathComponent("data-reader-\(UUID().uuidString)").path)
        _ = try store.folderAddTo(path: copy.path, device: Device(hardware: "mac-d", name: "Reader"))
        return try store.listNotes().map(\.title).sorted()
    }

    /// What a library file was found to be, from a copy of it.
    func inspect(_ file: URL) throws -> LibraryFile {
        let copy = self.file("inspecting")
        try FileManager.default.copyItem(at: file, to: copy)
        return folderInspect(path: copy.path)
    }
}

/// One Mac in a test.
@MainActor
struct TestMac {
    let model: AppModel
    let sync: LibraryFolderSync
    let trashed: Box<[URL]>
    let device: Device
    /// The clock the round reads. The test moves it.
    let clock: Box<Date>
    /// What the stand-in for iCloud gives as hidden versions of the folder's
    /// file, and how many times it was asked to resolve them.
    let hidden: Box<[URL]>
    let resolved: Box<Int>
    let place: TestPlace

    var store: Store { model.store }

    /// The same Mac, with a round that makes the core's calls through `core`.
    func with(core: FolderCore) -> TestMac {
        let sync = LibraryFolderSync(model: model, device: device, folder: sync.folder, outside: sync.outside, core: core)
        return TestMac(
            model: model, sync: sync, trashed: trashed, device: device, clock: clock, hidden: hidden, resolved: resolved,
            place: place)
    }

    /// A page in the first notebook.
    @discardableResult
    func page(_ title: String, _ text: String = "") throws -> Note {
        try store.createNote(new: NewNote(kind: .page, title: title, content: paragraphDocument(text)))
    }

    /// The text of a note's document.
    func text(of noteID: String) throws -> String? {
        try store.getDocument(noteId: noteID)?.content
    }

    /// Every note's title, in order.
    func titles() throws -> [String] {
        try store.listNotes().map(\.title).sorted()
    }

    /// An editor showing a note, in a window that is never shown.
    func editor(showing noteID: String) -> (EditorCoordinator, NSWindow) {
        let coordinator = EditorCoordinator(model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.editor.scrollView
        coordinator.show(noteID: noteID, editable: true, change: nil)
        window.layoutIfNeeded()
        return (coordinator, window)
    }
}

/// Type text into a library's first notebook, saved through the model as
/// its page editor saves it. Returns the notebook's id.
@MainActor
@discardableResult
func typeIntoTheFirstNotebook(_ model: AppModel, _ text: String) throws -> String {
    let notes = try model.store.listNotes()
    let notebook = try #require(notes.first { $0.kind == .notebook })
    let base = model.document(for: notebook.id)?.revision ?? 0
    let saved = model.saveDocument(notebook.id, content: paragraphDocument(text), origin: "test-editor", basedOn: base)
    try #require(saved != nil)
    return notebook.id
}

/// A document of one paragraph, `p1`.
func paragraphDocument(_ text: String) -> String {
    // A string is always encoded: the fallback is never used.
    let encoded = (try? JSONEncoder().encode(text)).map { String(decoding: $0, as: UTF8.self) } ?? #""""#
    return #"{"type":"doc","content":[{"type":"paragraph","attrs":{"blockId":"p1"},"content":[{"type":"text","text":"#
        + encoded + "}]}]}"
}

/// Two Macs on one throwaway folder, whose libraries were joined to one id
/// through the core: A began it and wrote its file, and B added its notes
/// to that. B holds A's notebook beside its own.
@MainActor
func twoMacs() throws -> (TestMac, TestMac, folder: URL) {
    let place = TestPlace()
    let folder = try place.folder("Library")
    let a = try place.mac(Device(hardware: "mac-a", name: "Study MacBook"), folder: folder)
    let b = try place.mac(Device(hardware: "mac-b", name: "Kitchen MacBook"), folder: folder)
    _ = try a.store.folderBegin(device: a.device)
    let file = place.file("joining")
    _ = try a.store.folderWriteFile(path: file.path, device: a.device)
    _ = try b.store.folderAddTo(path: file.path, device: b.device)
    return (a, b, folder)
}

/// Make a library file look as if a newer Heracles wrote it: its
/// `user_version` is set to 7 in a throwaway copy, which then takes its
/// place whole.
func makeNewer(_ file: URL) throws {
    let copy = file.deletingLastPathComponent().appendingPathComponent(".newer-\(UUID().uuidString)")
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-newer-\(UUID().uuidString).heracles")
    defer { try? FileManager.default.removeItem(at: scratch) }
    try FileManager.default.copyItem(at: file, to: scratch)
    var database: OpaquePointer?
    guard sqlite3_open(scratch.path, &database) == SQLITE_OK else {
        sqlite3_close(database)
        throw CocoaError(.fileReadCorruptFile)
    }
    let result = sqlite3_exec(database, "PRAGMA user_version = 7", nil, nil, nil)
    sqlite3_close(database)
    guard result == SQLITE_OK else { throw CocoaError(.fileWriteUnknown) }
    try FileManager.default.copyItem(at: scratch, to: copy)
    _ = try FileManager.default.replaceItemAt(file, withItemAt: copy)
}

/// How a file stands on the disk: it changes whenever the file is replaced.
struct FileStanding: Equatable {
    var number: Int
    var modified: Date
    var size: Int

    init(_ file: URL) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
        number = (attributes[.systemFileNumber] as? Int) ?? 0
        modified = (attributes[.modificationDate] as? Date) ?? .distantPast
        size = (attributes[.size] as? Int) ?? 0
    }
}
