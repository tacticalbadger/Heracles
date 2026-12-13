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

    // MARK: Its commands

    /// Import one PDF and leave it open.
    private func open(_ name: String = "Ferry timetable.pdf", password: String? = nil, allowsCopying: Bool = true) async throws -> Note {
        let file = try files.write(name, password: password, allowsCopying: allowsCopying)
        let imported = await workspace.importPDFs([file], into: nil, before: nil)
        return try #require(imported.first)
    }

    @Test func aPageIsMadeOfTheOpenPDFAndOpened() async throws {
        let pdf = try await open()
        _ = try #require(model.createNote(.page, in: notebook.id, title: "After"))
        let made = try #require(workspace.makePageOfActivePDF())

        #expect(made.title == "Ferry timetable (text)")
        #expect(made.kind == .page)
        #expect(workspace.tree.activeNoteID == made.id)
        #expect(try children(of: notebook.id) == ["Ferry timetable", "Ferry timetable (text)", "After"])
        let content = try #require(model.document(for: made.id)?.content)
        #expect(content.contains("Midday 12:15"))
        #expect(model.library.note(pdf.id)?.kind == .pdf, "the PDF is as it was")
        #expect(model.lastError == nil)
    }

    @Test func theCommandIsOnlyThereForAPDFWithTextThatMayBeCopied() async throws {
        #expect(!workspace.canMakePageOfActivePDF, "with nothing open")
        let page = try #require(workspace.createNote(.page))
        #expect(workspace.tree.activeNoteID == page.id)
        #expect(!workspace.canMakePageOfActivePDF, "a page is no PDF")
        #expect(workspace.makePageOfActivePDF() == nil)

        let pdf = try await open()
        #expect(workspace.canMakePageOfActivePDF)
        _ = try await open("Locked.pdf", password: "harbour")
        #expect(!workspace.canMakePageOfActivePDF, "a locked PDF has no text")
        _ = try await open("Statement.pdf", allowsCopying: false)
        #expect(!workspace.canMakePageOfActivePDF, "and one that forbids copying is not copied")

        workspace.open(pdf.id)
        #expect(workspace.canMakePageOfActivePDF)
        model.trash(pdf.id)
        #expect(workspace.activeNote?.trashed == true)
        #expect(!workspace.canMakePageOfActivePDF, "nor is one in the trash")
    }

    @Test func aPDFThatForbidsCopyingIsNotExportedAsMarkdown() async throws {
        #expect(!workspace.canExportMarkdown, "with nothing open")
        _ = try #require(workspace.createNote(.page))
        #expect(workspace.canExportMarkdown)
        _ = try await open()
        #expect(workspace.canExportMarkdown, "its text may be copied, so it may be written out")
        _ = try await open("Statement.pdf", allowsCopying: false)
        #expect(!workspace.canExportMarkdown)
        #expect(!workspace.exportActiveNote(to: files.folder.appendingPathComponent("Statement.md")))
        #expect(model.lastError == "this PDF does not allow its text to be copied")
    }

    @Test func thePDFIsExportedAsTheFileItWas() async throws {
        let source = try files.write()
        _ = await workspace.importPDFs([source], into: nil, before: nil)
        let copy = files.folder.appendingPathComponent("copy.pdf")
        #expect(workspace.exportActivePDF(to: copy))
        #expect(try Data(contentsOf: copy) == Data(contentsOf: source))

        _ = try #require(workspace.createNote(.page))
        #expect(!workspace.exportActivePDF(to: files.folder.appendingPathComponent("page.pdf")), "a page is not a PDF to export")
        #expect(!FileManager.default.fileExists(atPath: files.folder.appendingPathComponent("page.pdf").path))
    }

    @Test func findInPDFAsksThePaneWithTheKeyboard() async throws {
        let before = workspace.pdfFindRequests
        workspace.findInPDF()
        #expect(workspace.pdfFindRequests == before, "nothing to find in with no PDF open")
        _ = try await open()
        workspace.findInPDF()
        #expect(workspace.pdfFindRequests == before + 1)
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
