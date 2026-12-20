import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// One window's state against a real core in a throwaway folder.
@MainActor
struct WorkspaceTests {
    let directory: URL
    let store: Store
    let model: AppModel
    let workspace: Workspace

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-workspace-tests-\(UUID().uuidString)")
        store = try Store(dataDir: directory.appendingPathComponent("library").path)
        model = try AppModel(store: store)
        workspace = Workspace(model: model)
    }

    private var notebook: Note { model.library.notebooks[0].note }

    @Test func aNewNoteOpensInTheFocusedPane() throws {
        let page = try #require(workspace.createNote(.page))
        #expect(workspace.tree.activeNoteID == page.id)
        #expect(page.parentId == notebook.id, "with nothing selected it goes in the first notebook")

        let inside = try #require(workspace.createNote(.page))
        #expect(inside.parentId == page.id, "then inside the note that is open")

        let list = try #require(workspace.createNote(.todoList))
        let beside = try #require(workspace.createNote(.page))
        #expect(beside.parentId == list.parentId, "a todo list cannot hold notes, so the new one goes beside it")
    }

    @Test func aNewWhiteboardOpensAndANoteMadeNextGoesBesideIt() throws {
        let board = try #require(workspace.createNote(.whiteboard))
        #expect(board.kind == .whiteboard)
        #expect(board.title == "New whiteboard")
        #expect(workspace.tree.activeNoteID == board.id)
        let beside = try #require(workspace.createNote(.page))
        #expect(beside.parentId == board.parentId, "a whiteboard holds no notes")
    }

    @Test func aNewMindMapIsTheFreshOneForItsPaneToOpenReadyToType() throws {
        #expect(model.freshMindMap == nil)
        let mapMade = workspace.createNote(.mindMap)
        let map = try #require(mapMade)
        #expect(map.kind == .mindMap && workspace.tree.activeNoteID == map.id)
        #expect(model.freshMindMap == map.id)
        // Another kind of note is not.
        let newPage = workspace.createNote(.page)
        _ = try #require(newPage)
        #expect(model.freshMindMap == map.id)
    }

    @Test func aNotesIconIsChosenInOnePaneAtATime() throws {
        let a = try #require(workspace.createNote(.page))
        let first = workspace.tree.focusedLeafID
        #expect(workspace.iconPanel == nil)
        workspace.chooseIcon(for: a.id, in: first)
        #expect(workspace.iconPanel == Workspace.IconPanel(leafID: first, noteID: a.id))
        // The same note in a second pane: the panel moves there.
        workspace.splitFocused(.right)
        let second = workspace.tree.focusedLeafID
        workspace.chooseIcon(for: a.id, in: second)
        #expect(workspace.iconPanel == Workspace.IconPanel(leafID: second, noteID: a.id))
        // Not for a note that is not there, or one in the trash, whose
        // icon cannot be changed.
        workspace.iconPanel = nil
        workspace.chooseIcon(for: "no such note", in: first)
        #expect(workspace.iconPanel == nil)
        model.trash(a.id)
        #expect(model.library.note(a.id)?.trashed == true)
        workspace.chooseIcon(for: a.id, in: first)
        #expect(workspace.iconPanel == nil)
    }

    @Test func openingWithSplitPutsTheNoteInANewPane() throws {
        let a = try #require(workspace.createNote(.page))
        let b = try #require(model.createNote(.page, in: notebook.id))
        workspace.open(b.id, inSplit: .right)
        #expect(workspace.tree.leaves.map(\.tabs) == [[a.id], [b.id]])
        #expect(workspace.tree.activeNoteID == b.id)
    }

    @Test func notesDeletedAnywhereLeaveThisWindowsPanes() throws {
        let a = try #require(workspace.createNote(.page))
        let b = try #require(model.createNote(.page, in: notebook.id))
        workspace.open(b.id, inSplit: .right)

        // Deleted through the core, as another window would.
        _ = try store.deleteNote(id: b.id)
        workspace.libraryChanged()

        #expect(workspace.tree.leaves.map(\.tabs) == [[a.id]])
    }

    @Test func closingTheActiveTabUsesTheFocusedPane() throws {
        let a = try #require(workspace.createNote(.page))
        let b = try #require(model.createNote(.page, in: notebook.id))
        workspace.open(b.id)
        workspace.closeActiveTab()
        #expect(workspace.tree.activeNoteID == a.id)
    }

    @Test func aLinkOpensItsNoteAndRemembersTheBlockToShow() throws {
        let page = try #require(model.createNote(.page, in: notebook.id))
        workspace.follow(AppLink(noteID: page.id, blockID: "block-7"))
        #expect(workspace.tree.activeNoteID == page.id)
        #expect(workspace.blockToReveal(in: page.id) == "block-7")

        workspace.follow(AppLink(noteID: "missing", blockID: nil))
        #expect(workspace.tree.activeNoteID == page.id, "a link to nothing changes nothing")
    }

    @Test func filesAreImportedIntoTheOpenNoteAndTheLastOneIsShown() throws {
        let section = try #require(workspace.createNote(.section))
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = folder.appendingPathComponent("One.md")
        let second = folder.appendingPathComponent("Two.html")
        try "# One\n".write(to: first, atomically: true, encoding: .utf8)
        try "<p>Two</p>".write(to: second, atomically: true, encoding: .utf8)

        let imported = workspace.importFiles([first, second])

        #expect(imported.map(\.title) == ["One", "Two"])
        #expect(imported.allSatisfy { $0.parentId == section.id })
        #expect(workspace.tree.activeNoteID == imported[1].id)
    }

    @Test func theOpenPanelOffersWhatTheCoreReads() {
        #expect(Workspace.importExtensions == importExtensions())
        for kind in ["md", "html", "docx", "xlsx", "csv", "tsv"] {
            #expect(Workspace.importExtensions.contains(kind), "\(kind)")
        }
    }

    @Test func aCSVFileIsImportedAsAPageWithATable() throws {
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Kit list.csv")
        try "Item,Qty\nLantern,2\n".write(to: file, atomically: true, encoding: .utf8)

        let imported = workspace.importFiles([file])

        #expect(imported.map(\.title) == ["Kit list"])
        #expect(workspace.tree.activeNoteID == imported[0].id)
        let content = try #require(model.document(for: imported[0].id)?.content)
        var ids = BlockIDs.sequential()
        let document = try #require(EditorDocument(json: content, ids: &ids))
        #expect(document.blocks.first?.kind == .table)
        #expect(document.blocks.first?.table?.headerRow == true)
        #expect(document.blocks.first?.children.map { $0.children.map(\.text.string) } == [["Item", "Qty"], ["Lantern", "2"]])
        #expect(model.lastError == nil)
    }

    @Test func aFileThatIsNotWhatItsNameSaysIsNamedWithItsReason() throws {
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Report.docx")
        try "not a zip".write(to: file, atomically: true, encoding: .utf8)

        #expect(workspace.importFiles([file]).isEmpty)
        #expect(model.lastError == "Could not import Report.docx (not a Word document, or protected with a password)")
    }

    @Test func filesImportedBeforeANoteLandThereInOrder() throws {
        let section = try #require(model.createNote(.section, in: notebook.id, title: "Travel"))
        for title in ["Alpha", "Beta", "Gamma"] { _ = try #require(model.createNote(.page, in: section.id, title: title)) }
        let beta = try #require(model.library.notebooks[0].children[0].children.first { $0.note.title == "Beta" }).note
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let one = folder.appendingPathComponent("One.md")
        let two = folder.appendingPathComponent("Two.csv")
        try "# One\n".write(to: one, atomically: true, encoding: .utf8)
        try "a,b\n".write(to: two, atomically: true, encoding: .utf8)

        let imported = workspace.importFiles([one, two], into: section.id, before: beta.id)

        #expect(imported.map(\.title) == ["One", "Two"])
        #expect(model.library.notebooks[0].children[0].children.map(\.note.title) == ["Alpha", "One", "Two", "Beta", "Gamma"])
        #expect(workspace.tree.activeNoteID == imported[1].id)
    }

    @Test func filesImportedIntoANoteWithNoPlaceGivenGoToItsEnd() throws {
        let section = try #require(model.createNote(.section, in: notebook.id, title: "Travel"))
        _ = try #require(model.createNote(.page, in: section.id, title: "Alpha"))
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let one = folder.appendingPathComponent("One.md")
        try "# One\n".write(to: one, atomically: true, encoding: .utf8)

        workspace.importFiles([one], into: section.id)

        #expect(model.library.notebooks[0].children[0].children.map(\.note.title) == ["Alpha", "One"])
    }

    @Test func aFileThatCannotBeImportedIsNamedAndDoesNotStopTheOthers() throws {
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let missing = folder.appendingPathComponent("Missing.md")
        let alsoMissing = folder.appendingPathComponent("Gone.html")
        let good = folder.appendingPathComponent("One.md")
        try "# One\n".write(to: good, atomically: true, encoding: .utf8)

        let imported = workspace.importFiles([missing, good, alsoMissing])

        #expect(imported.map(\.title) == ["One"])
        let said = try #require(model.lastError, "a later file that came in does not hide the ones that did not")
        #expect(said.hasPrefix("Could not import "))
        #expect(said.contains("Missing.md"))
        #expect(said.contains("Gone.html"))
        #expect(!said.contains("One.md"))
    }

    @Test func anImportThatAllCameInSaysNothing() throws {
        let folder = directory.appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let good = folder.appendingPathComponent("One.md")
        try "# One\n".write(to: good, atomically: true, encoding: .utf8)
        model.rename("missing", to: "x")
        #expect(model.lastError != nil)

        workspace.importFiles([good])

        #expect(model.lastError == nil)
    }

    @Test func theOpenNoteIsExportedAsMarkdown() throws {
        let page = try #require(workspace.createNote(.page))
        model.saveDocument(
            page.id,
            content: #"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"Exported"}]}]}"#,
            origin: nil)
        let destination = directory.appendingPathComponent("out/Page.md")

        #expect(workspace.exportActiveNote(to: destination))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "Exported\n")
    }

    @Test func theSwitcherListsRecentNotesAndThenSearches() throws {
        let old = try #require(model.createNote(.page, in: notebook.id, title: "Older lantern notes"))
        Thread.sleep(forTimeInterval: 0.005)
        let recent = try #require(model.createNote(.page, in: notebook.id, title: "Newer"))
        model.trash(try #require(model.createNote(.page, in: notebook.id, title: "Trashed")).id)

        let recents = workspace.switcherResults(for: "  ").map(\.id)
        #expect(Array(recents.prefix(2)) == [recent.id, old.id], "most recently changed first")
        #expect(!recents.contains(notebook.id), "notebooks are not something to switch to")
        #expect(workspace.switcherResults(for: "trashed").isEmpty)
        #expect(workspace.switcherResults(for: "lant").map(\.id) == [old.id])
    }
}
