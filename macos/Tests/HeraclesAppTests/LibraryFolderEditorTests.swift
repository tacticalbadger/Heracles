import AppKit
import Foundation
import HeraclesCore
import PDFKit
import SQLite3
import Testing

@testable import HeraclesApp

/// Typing at the moment of a join: an editor's save says what it was made
/// from, a field writes only what the person changed, and pictures and PDFs
/// that come after their note show themselves. Two Macs on one throwaway
/// folder, as in `LibraryFolderRoundTests`.
@MainActor
struct LibraryFolderEditorTests {
    private static let fromA = " (from Study MacBook)"

    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    /// Run `body` once, the first time the store says `noteID`'s document
    /// changed: during a join, after the editors handed over and before any
    /// of them is told.
    private func onFirstSave(of noteID: String, in mac: TestMac, _ body: @escaping @MainActor () -> Void) -> UInt64 {
        let done = Box(false)
        return mac.store.subscribe(
            observer: ChangesHeard { changes in
                guard !done.value else { return }
                for case .documentChanged(let id, _, _) in changes where id == noteID {
                    done.value = true
                    body()
                    return
                }
            })
    }

    /// The note of this title on a Mac, if there is one.
    private func note(_ title: String, on mac: TestMac) throws -> Note? {
        try mac.store.listNotes().first { $0.title == title }
    }

    private func window(showing view: NSView) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        return window
    }

    /// Type at the end of the editor's first paragraph, as the keyboard does.
    private func type(_ text: String, into coordinator: EditorCoordinator) {
        guard let paragraph = coordinator.editor.page.textView(for: "p1") else { return }
        let end = NSRange(location: (paragraph.string as NSString).length, length: 0)
        paragraph.insertText(text, replacementRange: end)
    }

    // MARK: A save says what it was made from

    @Test func aPageBeingTypedInKeepsItsTextAndTheOtherMacsIsKeptBesideIt() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")
        await a.sync.round()
        await b.sync.round()
        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: nil)
        await a.sync.round()

        let heard = onFirstSave(of: page.id, in: b) { self.type(" and peas", into: coordinator) }
        defer { b.store.unsubscribe(subscription: heard) }
        await b.sync.round()
        // The view is drawn again, as SwiftUI would after the change.
        coordinator.show(noteID: page.id, editable: true, change: b.model.documentChange(for: page.id))

        #expect(await wait { ((try? b.text(of: page.id)) ?? nil)?.contains("and peas") == true })
        let ours = try b.text(of: page.id) ?? ""
        #expect(ours.contains("Beans by the fence and peas"))
        let copy = try note("Garden plan" + Self.fromA, on: b)
        let theirs = try copy.flatMap { try b.text(of: $0.id) } ?? ""
        #expect(theirs.contains("Beans by the shed"))

        await b.sync.round()
        await a.sync.round()
        let onA = try a.titles()
        #expect(onA.contains("Garden plan"))
        #expect(onA.contains("Garden plan" + Self.fromA))
        #expect(try a.text(of: page.id)?.contains("Beans by the fence and peas") == true)
    }

    @Test func aWhiteboardBeingChangedKeepsItsChangeAndTheOtherMacsIsKeptBesideIt() async throws {
        let (a, b, _) = try twoMacs()
        let start = BoardDocument(items: [boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))])
        let note = try a.store.createNote(new: NewNote(kind: .whiteboard, title: "Trip board", content: start.json))
        await a.sync.round()
        await b.sync.round()
        let coordinator = WhiteboardCoordinator(model: b.model)
        let window = window(showing: coordinator.board.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        var theirs = start
        theirs.add(boardShape("a", CGRect(x: 200, y: 0, width: 100, height: 100)))
        _ = try a.store.saveDocument(noteId: note.id, content: theirs.json, origin: nil)
        await a.sync.round()

        let heard = onFirstSave(of: note.id, in: b) {
            coordinator.board.change { $0.add(boardShape("b", CGRect(x: 0, y: 200, width: 100, height: 100))) }
        }
        defer { b.store.unsubscribe(subscription: heard) }
        await b.sync.round()
        coordinator.show(noteID: note.id, editable: true, change: b.model.documentChange(for: note.id))

        func items(_ id: String) -> [String] {
            let content = ((try? b.store.getDocument(noteId: id)) ?? nil)?.content ?? ""
            return BoardDocument(json: content)?.items.map(\.id).sorted() ?? []
        }
        #expect(await wait { items(note.id) == ["b", "s"] })
        let copy = try self.note("Trip board" + Self.fromA, on: b)
        #expect(copy.map { items($0.id) } == ["a", "s"])

        await b.sync.round()
        await a.sync.round()
        #expect(try a.titles().contains("Trip board" + Self.fromA))
    }

    @Test func aMindMapBeingChangedKeepsItsChangeAndTheOtherMacsIsKeptBesideIt() async throws {
        let (a, b0, _) = try twoMacs()
        let note = try a.store.createNote(new: NewNote(kind: .mindMap, title: "Trip map", content: treeMap))
        await a.sync.round()
        await b0.sync.round()
        let coordinator = MindMapCoordinator(model: b0.model)
        let window = window(showing: coordinator.map.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        var theirs = try #require(MindMapDocument(json: treeMap))
        theirs.update(["a"]) { $0.color = .red }
        _ = try a.store.saveDocument(noteId: note.id, content: theirs.json, origin: nil)
        await a.sync.round()

        // A map reads the library's latest revision before each change, so
        // a change made once the join has stored the other Mac's version
        // would be made on top of it. This one lands after the editors
        // handed over and before the join: what the map holds is then
        // older than what the join stores.
        let armed = Box(true)
        var core = FolderCore.real(b0.store)
        let join = core.join
        core.join = { path, device in
            if armed.value {
                armed.value = false
                MainActor.assumeIsolated {
                    coordinator.map.change { $0.update(["b"]) { $0.color = .green } }
                }
            }
            return try join(path, device)
        }
        let b = b0.with(core: core)
        await b.sync.round()
        coordinator.show(noteID: note.id, editable: true, change: b.model.documentChange(for: note.id))

        func map(_ id: String) -> MindMapDocument? {
            ((try? b.store.getDocument(noteId: id)) ?? nil).flatMap { MindMapDocument(json: $0.content) }
        }
        #expect(await wait { map(note.id)?.topics["b"]?.color == .green })
        #expect(map(note.id)?.topics["a"]?.color != .red)
        let copy = try self.note("Trip map" + Self.fromA, on: b)
        let kept = copy.flatMap { map($0.id) }
        #expect(kept?.topics["a"]?.color == .red)
        #expect(kept?.topics["b"]?.color != .green)

        await b.sync.round()
        await a.sync.round()
        #expect(try a.titles().contains("Trip map" + Self.fromA))
    }

    @Test func anEditorThatHoldsNothingSimplyShowsTheOtherMacsText() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")
        await a.sync.round()
        await b.sync.round()
        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: nil)
        await a.sync.round()

        await b.sync.round()
        coordinator.show(noteID: page.id, editable: true, change: b.model.documentChange(for: page.id))

        #expect(coordinator.editor.json.contains("Beans by the shed"))
        // Whatever the editor would save has been saved, and waited for.
        await coordinator.flush()
        #expect(try b.text(of: page.id)?.contains("Beans by the shed") == true)
        #expect(try note("Garden plan" + Self.fromA, on: b) == nil)
    }

    @Test func twoWindowsOnOneMacBehaveAsBefore() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-two-windows-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.appendingPathComponent("library").path)
        let model = try AppModel(store: store)
        let page = try store.createNote(new: NewNote(kind: .page, title: "Garden plan", content: paragraphDocument("Beans by the fence")))
        let coordinator = EditorCoordinator(model: model)
        let window = window(showing: coordinator.editor.scrollView)
        defer { window.close() }
        coordinator.show(noteID: page.id, editable: true, change: nil)
        let before = try store.listNotes().count

        type(" and peas", into: coordinator)
        _ = try store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: "another-window")
        coordinator.show(noteID: page.id, editable: true, change: model.documentChange(for: page.id))

        #expect(await wait { ((try? store.getDocument(noteId: page.id)) ?? nil)?.content.contains("and peas") == true })
        #expect(try store.getDocument(noteId: page.id)?.content.contains("Beans by the fence and peas") == true)
        #expect(try store.listNotes().count == before)
    }

    // MARK: A save that fails

    @Test func aPageWhoseSaveFailedStillKeepsTheOtherMacsVersion() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan", "Beans by the fence")
        await a.sync.round()
        await b.sync.round()
        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        _ = try a.store.saveDocument(noteId: page.id, content: paragraphDocument("Beans by the shed"), origin: nil)
        await a.sync.round()
        let allow = try refuseSaves(containing: "and peas", on: b)

        let heard = onFirstSave(of: page.id, in: b) { self.type(" and peas", into: coordinator) }
        defer { b.store.unsubscribe(subscription: heard) }
        await b.sync.round()
        coordinator.show(noteID: page.id, editable: true, change: b.model.documentChange(for: page.id))
        #expect(await wait { b.model.lastError != nil }, "the save a moment after the typing failed")

        try allow()
        coordinator.save()

        #expect(try b.text(of: page.id)?.contains("Beans by the fence and peas") == true)
        let copy = try note("Garden plan" + Self.fromA, on: b)
        #expect(try copy.flatMap { try b.text(of: $0.id) }?.contains("Beans by the shed") == true)
    }

    @Test func aWhiteboardWhoseSaveFailedStillKeepsTheOtherMacsVersion() async throws {
        let (a, b, _) = try twoMacs()
        let start = BoardDocument(items: [boardShape("s", CGRect(x: 0, y: 0, width: 100, height: 100))])
        let note = try a.store.createNote(new: NewNote(kind: .whiteboard, title: "Trip board", content: start.json))
        await a.sync.round()
        await b.sync.round()
        let coordinator = WhiteboardCoordinator(model: b.model)
        let window = window(showing: coordinator.board.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        var theirs = start
        theirs.add(boardShape("a", CGRect(x: 200, y: 0, width: 100, height: 100)))
        _ = try a.store.saveDocument(noteId: note.id, content: theirs.json, origin: nil)
        await a.sync.round()
        let allow = try refuseSaves(containing: "zzrefused", on: b)

        let heard = onFirstSave(of: note.id, in: b) {
            coordinator.board.change { $0.add(boardShape("zzrefused", CGRect(x: 0, y: 200, width: 100, height: 100))) }
        }
        defer { b.store.unsubscribe(subscription: heard) }
        await b.sync.round()
        coordinator.show(noteID: note.id, editable: true, change: b.model.documentChange(for: note.id))
        #expect(await wait { b.model.lastError != nil }, "the save a moment after the change failed")

        try allow()
        coordinator.save()

        func items(_ id: String) -> [String] {
            let content = ((try? b.store.getDocument(noteId: id)) ?? nil)?.content ?? ""
            return BoardDocument(json: content)?.items.map(\.id).sorted() ?? []
        }
        #expect(items(note.id) == ["s", "zzrefused"])
        let copy = try self.note("Trip board" + Self.fromA, on: b)
        #expect(copy.map { items($0.id) } == ["a", "s"])
    }

    @Test func aMindMapWhoseSaveFailedStillKeepsTheOtherMacsVersion() async throws {
        let (a, b0, _) = try twoMacs()
        let note = try a.store.createNote(new: NewNote(kind: .mindMap, title: "Trip map", content: treeMap))
        await a.sync.round()
        await b0.sync.round()
        let coordinator = MindMapCoordinator(model: b0.model)
        let window = window(showing: coordinator.map.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        var theirs = try #require(MindMapDocument(json: treeMap))
        theirs.update(["a"]) { $0.color = .red }
        _ = try a.store.saveDocument(noteId: note.id, content: theirs.json, origin: nil)
        await a.sync.round()
        let allow = try refuseSaves(containing: "green", on: b0)

        // As in the test above of a map: changed after the hand-over and
        // before the join.
        let armed = Box(true)
        var core = FolderCore.real(b0.store)
        let join = core.join
        core.join = { path, device in
            if armed.value {
                armed.value = false
                MainActor.assumeIsolated {
                    coordinator.map.change { $0.update(["b"]) { $0.color = .green } }
                }
            }
            return try join(path, device)
        }
        let b = b0.with(core: core)
        await b.sync.round()
        coordinator.show(noteID: note.id, editable: true, change: b.model.documentChange(for: note.id))
        #expect(await wait { b.model.lastError != nil }, "the save a moment after the change failed")

        try allow()
        coordinator.save()

        func map(_ id: String) -> MindMapDocument? {
            ((try? b.store.getDocument(noteId: id)) ?? nil).flatMap { MindMapDocument(json: $0.content) }
        }
        #expect(map(note.id)?.topics["b"]?.color == .green)
        let copy = try self.note("Trip map" + Self.fromA, on: b)
        #expect(copy.flatMap { map($0.id) }?.topics["a"]?.color == .red)
    }

    // MARK: A field writes only what the person changed

    @Test func aTitleFieldWithTheCaretRestingInItDoesNotUndoARename() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan")
        await a.sync.round()
        await b.sync.round()
        // B's caret rests in the page's title, untouched.
        var title = FieldText(try #require(b.model.library.note(page.id)).title)
        title.focus()
        a.model.rename(page.id, to: "Vegetable garden")
        await a.sync.round()

        await b.sync.round()
        if let stored = b.model.library.note(page.id)?.title { title.stored(stored) }
        #expect(title.shown == "Vegetable garden")
        if let written = title.blur() { b.model.rename(page.id, to: written) }

        await b.sync.round()
        await a.sync.round()
        #expect(b.model.library.note(page.id)?.title == "Vegetable garden")
        #expect(a.model.library.note(page.id)?.title == "Vegetable garden")
    }

    @Test func aTasksNotesFieldLikewise() async throws {
        let (a, b, _) = try twoMacs()
        let list = try #require(a.model.createNote(.todoList, in: nil, title: "Garden jobs"))
        let column = try #require(a.model.columns(of: list.id).first)
        a.model.addCard(to: list.id, column: column.id, titled: "Water the beans")
        let task = try #require(a.model.tasks(of: list.id).first)
        a.model.updateTask(task.id, TaskPatch(description: "Every evening"))
        await a.sync.round()
        await b.sync.round()
        func notes(on mac: TestMac) -> String? { mac.model.tasks(of: list.id).first { $0.id == task.id }?.description }
        var field = FieldText(notes(on: b) ?? "")
        #expect(field.shown == "Every evening")
        field.focus()
        a.model.updateTask(task.id, TaskPatch(description: "Every morning, before the sun"))
        await a.sync.round()

        await b.sync.round()
        if let stored = notes(on: b) { field.stored(stored) }
        // The save that follows a pause in typing, then the caret leaving.
        if let written = field.write() { b.model.updateTask(task.id, TaskPatch(description: written)) }
        if let written = field.blur() { b.model.updateTask(task.id, TaskPatch(description: written)) }

        await b.sync.round()
        await a.sync.round()
        #expect(notes(on: b) == "Every morning, before the sun")
        #expect(notes(on: a) == "Every morning, before the sun")
    }

    @Test func renameInTheSidebarWithNothingChangedDoesNothing() async throws {
        let (a, b, _) = try twoMacs()
        let page = try a.page("Garden plan")
        await a.sync.round()
        await b.sync.round()
        // The alert opens on B with the title it has.
        var alert = FieldText(try #require(b.model.library.note(page.id)).title)
        alert.focus()
        a.model.rename(page.id, to: "Vegetable garden")
        await a.sync.round()
        await b.sync.round()

        // Rename, with the text as the alert opened with it.
        if let written = alert.blur() { b.model.rename(page.id, to: written) }

        await b.sync.round()
        await a.sync.round()
        #expect(b.model.library.note(page.id)?.title == "Vegetable garden")
        #expect(a.model.library.note(page.id)?.title == "Vegetable garden")
    }

    // MARK: Pictures and PDFs that come after their note

    @Test func aPictureThatArrivesLaterShowsWithoutTheNoteBeingReopened() async throws {
        let (a, b, folder) = try twoMacs()
        b.model.libraryFolder = b.sync
        let picture = try a.store.storeImage(bytes: try pictureData(), mime: "image/png")
        let content =
            #"{"type":"doc","content":[{"type":"image","attrs":{"blockId":"i1","src":"\#(picture.url)","alt":"The bean rows","title":null}}]}"#
        let page = try a.store.createNote(new: NewNote(kind: .page, title: "Garden plan", content: content))
        await a.sync.round()
        // The note reaches B before its picture does.
        let images = folder.appendingPathComponent("images", isDirectory: true)
        let away = folder.deletingLastPathComponent().appendingPathComponent("images on their way-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: images, to: away)
        await b.sync.round()
        #expect(b.model.library.note(page.id) != nil)

        let (coordinator, window) = b.editor(showing: page.id)
        defer { window.close() }
        let view = try #require(coordinator.editor.page.blockView(for: "i1") as? ImageBlockView)
        #expect(!view.hasPicture)
        let before = coordinator.editor.json

        try FileManager.default.moveItem(at: away, to: images)
        await b.sync.round()

        #expect(await wait { view.hasPicture })
        #expect(coordinator.editor.page.blockView(for: "i1") === view, "the note was not loaded again")
        #expect(coordinator.editor.json == before)
    }

    @Test func aPictureOnAWhiteboardThatArrivesLaterShowsWithoutTheBoardBeingReopened() async throws {
        let (a, b, folder) = try twoMacs()
        b.model.libraryFolder = b.sync
        let picture = try a.store.storeImage(bytes: try pictureData(), mime: "image/png")
        let block = try #require(JSONValue(text: imageBlock(picture.url)))
        let card = BoardItem(id: "c", kind: .card(frame: CGRect(x: 0, y: 0, width: 320, height: 0), color: nil, blocks: [block]))
        let note = try a.store.createNote(
            new: NewNote(kind: .whiteboard, title: "Trip board", content: BoardDocument(items: [card]).json))
        await a.sync.round()
        let away = try holdBackImages(in: folder)
        await b.sync.round()

        let coordinator = WhiteboardCoordinator(model: b.model)
        let window = window(showing: coordinator.board.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        let cardView = try #require(coordinator.board.view(of: "c") as? WhiteboardCardView)
        let view = try #require(cardView.editor.page.blockView(for: "i1") as? ImageBlockView)
        #expect(!view.hasPicture)

        try bringBack(away, to: folder)
        await b.sync.round()

        #expect(await wait { view.hasPicture })
        #expect(coordinator.board.view(of: "c") === cardView, "the board was not loaded again")
    }

    @Test func aPictureInAMindMapThatArrivesLaterShowsWithoutTheMapBeingReopened() async throws {
        let (a, b, folder) = try twoMacs()
        b.model.libraryFolder = b.sync
        let picture = try a.store.storeImage(bytes: try pictureData(), mime: "image/png")
        let content =
            #"{"type": "doc", "content": [{"type": "mindTopic", "attrs": {"id": "c"}}, {"type": "mindTopic", "attrs": {"id": "p", "parent": "c"}, "content": [{"type": "image", "attrs": {"src": "\#(picture.url)", "alt": null, "title": null}}]}]}"#
        let note = try a.store.createNote(new: NewNote(kind: .mindMap, title: "Trip map", content: content))
        await a.sync.round()
        let away = try holdBackImages(in: folder)
        await b.sync.round()

        let coordinator = MindMapCoordinator(model: b.model)
        let window = window(showing: coordinator.map.scrollView)
        defer { window.close() }
        coordinator.show(noteID: note.id, editable: true, change: nil)
        let topic = try #require(coordinator.map.document.topics["p"])
        #expect(coordinator.map.picture(of: topic) == nil)

        try bringBack(away, to: folder)
        await b.sync.round()

        #expect(await wait { coordinator.map.picture(of: topic) != nil })
        #expect(!coordinator.map.canUndo, "the map was not changed")
    }

    @Test func aPdfWhoseFileHasNotArrivedSaysSoAndThenShowsIt() async throws {
        let (a, b, folder) = try twoMacs()
        b.model.libraryFolder = b.sync
        let files = try SamplePDFFiles()
        defer { try? FileManager.default.removeItem(at: files.folder) }
        let pdf = try a.store.importPdf(path: try files.write().path, parentId: nil, text: PdfText(pages: ["Ferry"], copyable: true))
        await a.sync.round()
        let carried = folder.appendingPathComponent("files", isDirectory: true)
        let away = folder.deletingLastPathComponent().appendingPathComponent("files on their way-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: carried, to: away)
        await b.sync.round()
        #expect(b.model.library.note(pdf.id) != nil)

        let harness = PDFPaneHarness()
        defer { harness.window.close() }
        let controller = harness.controller
        controller.show(noteOf: pdf.id, in: b.model)
        #expect(controller.isMissing)
        #expect(controller.missingLine == "This PDF hasn't arrived from the folder yet.")

        try FileManager.default.moveItem(at: away, to: carried)
        await b.sync.round()

        #expect(await wait { !controller.isMissing })
        #expect(controller.pageCount == 3)
    }

    @Test func aPdfWhoseFileIsMissingWithNoFolderSaysWhatItSaidBefore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-pdf-missing-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try Store(dataDir: directory.appendingPathComponent("library").path)
        let model = try AppModel(store: store)
        let files = try SamplePDFFiles()
        defer { try? FileManager.default.removeItem(at: files.folder) }
        let pdf = try store.importPdf(path: try files.write().path, parentId: nil, text: PdfText(pages: ["Ferry"], copyable: true))
        let path = try #require(try store.noteFile(noteId: pdf.id)?.path)
        try FileManager.default.removeItem(atPath: path)

        let harness = PDFPaneHarness()
        defer { harness.window.close() }
        harness.controller.show(noteOf: pdf.id, in: model)
        #expect(harness.controller.isMissing)
        #expect(harness.controller.missingLine == "This PDF's file is missing from the library.")
    }

    /// An image block of one picture, `i1`.
    private func imageBlock(_ url: String) -> String {
        #"{"type":"image","attrs":{"blockId":"i1","src":"\#(url)","alt":"The bean rows","title":null}}"#
    }

    /// Take the folder's pictures out of it, so that a note reaches the
    /// other Mac before its picture does. Returns where they were put.
    private func holdBackImages(in folder: URL) throws -> URL {
        let away = folder.deletingLastPathComponent().appendingPathComponent("images on their way-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: folder.appendingPathComponent("images", isDirectory: true), to: away)
        return away
    }

    private func bringBack(_ away: URL, to folder: URL) throws {
        try FileManager.default.moveItem(at: away, to: folder.appendingPathComponent("images", isDirectory: true))
    }

    /// Make each save to a Mac's library of a document that holds `marker`
    /// fail, until the closure returned is called. Anything else, a join
    /// included, is stored as ever.
    private func refuseSaves(containing marker: String, on mac: TestMac) throws -> () throws -> Void {
        let database = URL(fileURLWithPath: try mac.store.folderPrivateDir()).deletingLastPathComponent()
            .appendingPathComponent("heracles.db")
        func run(_ sql: String) throws {
            var connection: OpaquePointer?
            defer { sqlite3_close(connection) }
            guard sqlite3_open(database.path, &connection) == SQLITE_OK,
                sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK
            else { throw CocoaError(.fileWriteUnknown) }
        }
        let refusal = "WHEN NEW.content LIKE '%\(marker)%' BEGIN SELECT RAISE(ABORT, 'refused in a test'); END;"
        try run(
            "CREATE TRIGGER test_refuse_insert BEFORE INSERT ON documents \(refusal)"
                + "CREATE TRIGGER test_refuse_update BEFORE UPDATE ON documents \(refusal)")
        return { try run("DROP TRIGGER test_refuse_insert; DROP TRIGGER test_refuse_update;") }
    }

    /// A small picture of its own: no other test has its bytes, so none has
    /// put it in the editor's cache of pictures.
    private func pictureData() throws -> Data {
        let made = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        let picture = try #require(made)
        for x in 0..<4 {
            for y in 0..<4 {
                let color = NSColor(
                    deviceRed: .random(in: 0...1), green: .random(in: 0...1), blue: .random(in: 0...1), alpha: 1)
                picture.setColor(color, atX: x, y: y)
            }
        }
        return try #require(picture.representation(using: .png, properties: [:]))
    }
}

/// Hears the core's change feed, on the main actor, at once when the write
/// was made there.
private final class ChangesHeard: ChangeObserver, @unchecked Sendable {
    private let handler: @MainActor ([Change]) -> Void

    init(_ handler: @escaping @MainActor ([Change]) -> Void) {
        self.handler = handler
    }

    func onChanges(changes: [Change]) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { handler(changes) }
        } else {
            let handler = handler
            Task { @MainActor in handler(changes) }
        }
    }
}
