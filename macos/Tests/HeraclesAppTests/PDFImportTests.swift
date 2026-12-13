import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// PDFs coming into a window's library, against a real core in a throwaway
/// folder. The PDFs are drawn here.
@MainActor
struct PDFImportTests {
    let directory: URL
    let store: Store
    let model: AppModel
    let workspace: Workspace
    let files: SamplePDFFiles

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-pdf-import-tests-\(UUID().uuidString)")
        store = try Store(dataDir: directory.appendingPathComponent("library").path)
        model = try AppModel(store: store)
        workspace = Workspace(model: model)
        files = try SamplePDFFiles()
    }

    private var notebook: Note { model.library.notebooks[0].note }

    /// The titles of a note's children, in order.
    private func children(of parentID: String) throws -> [String] {
        try store.listNotes().filter { $0.parentId == parentID }.sorted { $0.position < $1.position }.map(\.title)
    }

    @Test func aPDFIsImportedAsANoteOfItsOwnKindAndOpened() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: nil, before: nil)

        #expect(imported.map(\.title) == ["Ferry timetable"])
        let note = try #require(imported.first)
        #expect(note.kind == .pdf)
        #expect(note.parentId == notebook.id)
        #expect(workspace.tree.activeNoteID == note.id)
        #expect(model.library.note(note.id)?.kind == .pdf, "the window's copy of the library has it already")
        #expect(model.lastError == nil)
        #expect(model.importing.isEmpty)
        let file = try #require(try store.noteFile(noteId: note.id))
        #expect(file.copyable && file.hasText)
    }

    @Test func searchFindsItByItsWords() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        #expect(model.search("midday").map(\.note.id) == imported.map(\.id))
        #expect(workspace.switcherResults(for: "sundays").map(\.kind) == [.pdf])
    }

    @Test func importFilesTakesPDFsToo() async throws {
        #expect(Workspace.importExtensions.contains("pdf"))
        let returned = workspace.importFiles([try files.write("Tides.PDF")])
        #expect(returned.isEmpty, "a PDF comes in off to the side, after the call returns")
        await workspace.importsFinished()
        #expect(try children(of: notebook.id) == ["Tides"])
        let shown = try #require(workspace.tree.activeNoteID)
        #expect(model.library.note(shown)?.kind == .pdf)
    }

    @Test func aPDFAndACSVDroppedTogetherBothLandAndTheOnesThatCannotAreNamed() async throws {
        let section = try #require(model.createNote(.section, in: notebook.id, title: "Papers"))
        for title in ["Alpha", "Beta"] { _ = try #require(model.createNote(.page, in: section.id, title: title)) }
        let beta = try #require(try store.listNotes().first { $0.title == "Beta" })
        let good = try files.write("good.pdf")
        let kit = files.folder.appendingPathComponent("kit.csv")
        try "Item,Qty\nLantern,2\n".write(to: kit, atomically: true, encoding: .utf8)
        let bad = files.folder.appendingPathComponent("bad.pdf")
        try "not a PDF at all".write(to: bad, atomically: true, encoding: .utf8)
        let missing = files.folder.appendingPathComponent("missing.csv")

        workspace.importFiles([good, kit, bad, missing], into: section.id, before: beta.id)
        await workspace.importsFinished()

        #expect(try children(of: section.id) == ["Alpha", "kit", "good", "Beta"])
        let said = try #require(model.lastError)
        #expect(said.hasPrefix("Could not import "))
        #expect(said.contains("bad.pdf (could not be opened as a PDF)"))
        #expect(said.contains("missing.csv ("))
        let shown = try #require(workspace.tree.activeNoteID)
        #expect(model.library.note(shown)?.title == "good", "the last to arrive is the one shown")
    }

    @Test func aLockedPDFIsKeptWithoutText() async throws {
        let imported = await workspace.importPDFs([try files.write("Locked.pdf", password: "harbour")], into: nil, before: nil)
        let note = try #require(imported.first)
        #expect(note.kind == .pdf)
        let file = try #require(try store.noteFile(noteId: note.id))
        #expect(!file.hasText)
        #expect(file.path != nil, "the file is kept all the same")
        #expect(model.search("midday").isEmpty)
        #expect(model.lastError == nil)
    }

    @Test func aPDFThatForbidsCopyingIsFoundByItsWordsAndSaysSo() async throws {
        let imported = await workspace.importPDFs([try files.write(allowsCopying: false)], into: nil, before: nil)
        let note = try #require(imported.first)
        let file = try #require(try store.noteFile(noteId: note.id))
        #expect(!file.copyable && file.hasText)
        #expect(model.search("midday").count == 1)
    }

    @Test func whileAPDFComesInTheSidebarSaysSo() async throws {
        #expect(AppModel.importingLabel([]) == nil)
        #expect(AppModel.importingLabel(["a.pdf"]) == "Importing a.pdf…")
        #expect(AppModel.importingLabel(["a.pdf", "b.pdf", "c.pdf"]) == "Importing 3 PDFs…")

        // Named from the moment it is asked for, and not once it is in.
        workspace.importFiles([try files.write("Tides.pdf")])
        #expect(model.importing == ["Tides.pdf"])
        await workspace.importsFinished()
        #expect(model.importing.isEmpty)
    }

    @Test func aNewNoteGoesBesideAPDFNotInsideIt() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let pdf = try #require(imported.first)
        #expect(workspace.tree.activeNoteID == pdf.id)
        let page = try #require(workspace.createNote(.page))
        #expect(page.parentId == pdf.parentId)
    }

    @Test func aLinkToAPDFOpensIt() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let pdf = try #require(imported.first)
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.tree.activeNoteID != pdf.id)
        workspace.follow(AppLink(noteID: pdf.id, blockID: nil))
        #expect(workspace.tree.activeNoteID == pdf.id)
    }

    @Test func thePlaceInAPDFIsForgottenWhenItsNoteIsGone() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: nil, before: nil)
        let pdf = try #require(imported.first)
        workspace.pdfPlaces[pdf.id] = PDFPlace(pageIndex: 2, scale: 1.5)
        workspace.libraryChanged()
        #expect(workspace.pdfPlaces[pdf.id] == PDFPlace(pageIndex: 2, scale: 1.5), "kept while the note is there")
        model.delete(pdf.id)
        model.reloadLibrary()
        workspace.libraryChanged()
        #expect(workspace.pdfPlaces.isEmpty)
        #expect(workspace.tree.activeNoteID == nil, "and the pane lets go of it")
    }

    @Test func aPDFImportedIntoAParentThatIsGoneIsNamedAndNothingIsKept() async throws {
        let imported = await workspace.importPDFs([try files.write()], into: "no such note", before: nil)
        #expect(imported.isEmpty)
        #expect(model.lastError?.contains("Ferry timetable.pdf (") == true)
        #expect(model.importing.isEmpty)
    }
}
