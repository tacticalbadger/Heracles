import AppKit
import Foundation
import HeraclesCore
import PDFKit

/// An end-to-end check of the parts no unit test reaches: the editor in a
/// window, in the built app, loading a document from the core and saving
/// edits back to it. Run with `Heracles --self-test`.
@MainActor
public enum SelfTest {
    public static func run() async -> Bool {
        var failures = 0
        func check(_ label: String, _ passed: Bool) {
            print("\(passed ? "PASS" : "FAIL"): \(label)")
            if !passed { failures += 1 }
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-self-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }

        do {
            let store = try Store(dataDir: directory.path)
            let model = try AppModel(store: store)
            let image = try store.storeImage(bytes: samplePicture(), mime: "image/png")
            let original = """
                {"type":"doc","content":[
                  {"type":"heading","attrs":{"blockId":"h1","level":1},"content":[{"type":"text","text":"Trip plan"}]},
                  {"type":"paragraph","attrs":{"blockId":"p1"},"content":[
                    {"type":"text","text":"Pack the "},{"type":"text","text":"lantern","marks":[{"type":"bold"}]}]},
                  {"type":"taskList","content":[{"type":"taskItem","attrs":{"blockId":"t1","checked":true},
                    "content":[{"type":"paragraph","attrs":{"blockId":"p2"},"content":[{"type":"text","text":"Book ferry"}]}]}]},
                  {"type":"codeMirrorBlock","attrs":{"blockId":"c1","language":"rust","code":"fn main() {}"}},
                  {"type":"calloutBlock","attrs":{"blockId":"k1","emoji":"🔥"},
                    "content":[{"type":"paragraph","attrs":{"blockId":"p3"},"content":[{"type":"text","text":"Hot"}]}]},
                  {"type":"columnBlock","content":[
                    {"type":"column","attrs":{"width":1},"content":[
                      {"type":"paragraph","attrs":{"blockId":"l1"},"content":[{"type":"text","text":"Left"}]}]},
                    {"type":"column","attrs":{"width":1},"content":[
                      {"type":"paragraph","attrs":{"blockId":"r0"},"content":[{"type":"text","text":"Right"}]}]}]},
                  {"type":"image","attrs":{"blockId":"i1","src":"\(image.url)","alt":"Map","title":null}}
                ]}
                """
            let page = try store.createNote(new: NewNote(title: "Self-test", content: original))

            let coordinator = EditorCoordinator(model: model)
            let editor = coordinator.editor
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled],
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = editor.scrollView
            // Placed where no screen shows it.
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderBack(nil)
            coordinator.show(noteID: page.id, editable: true, change: nil)
            window.layoutIfNeeded()

            // What the editor holds must be the document the core stored: same
            // blocks, same ids, nothing dropped on the way in or out.
            let stored = try store.getDocument(noteId: page.id)?.content ?? ""
            check("the editor shows the stored document unchanged", sameJSON(editor.json, stored))
            check("every block has a view on the page", ["h1", "p1", "t1", "c1", "k1", "p3", "l1", "r0", "i1"].allSatisfy {
                (editor.page.frame(of: $0)?.height ?? 0) > 0
            })
            check("the text is drawn by the system's current text engine", editor.page.textView(for: "p1")?.textLayoutManager != nil)

            let pictureShown = await waitUntil {
                (editor.page.blockView(for: "i1") as? ImageBlockView)?.hasPicture == true
            }
            check("an image block shows its picture from the image store", pictureShown)

            // Opening a note is not an edit: nothing may have been saved yet.
            let opened = try store.getDocument(noteId: page.id)?.revision ?? -1
            check("opening a note saves nothing", opened == 1 && model.documentChange(for: page.id) == nil)

            editor.select(.caret("p1", 16))
            check("the caret is in the block's own text view", window.firstResponder === editor.page.textView(for: "p1"))
            editor.insertText(" typed-by-self-test")
            await coordinator.flush()
            check("an edit in the editor is saved to the core", try store.getDocument(noteId: page.id)?.revision == opened + 1)

            let content = try store.getDocument(noteId: page.id)?.content ?? ""
            check("the saved document holds the typed text", content.contains("lantern typed-by-self-test"))
            check("the saved document kept its block ids", content.contains("\"blockId\":\"c1\"") && content.contains("\"blockId\":\"h1\""))
            check("the edit is searchable", try store.searchNotes(query: "typed", limit: 5).map(\.note.id) == [page.id])
            check(
                "the editor's own save is attributed to it",
                model.documentChange(for: page.id) == DocumentChange(revision: opened + 1, origin: coordinator.editorID))

            // Typing pauses, and the note saves without being asked to.
            editor.insertText("!")
            let savedByItself = await waitUntil { (try? store.getDocument(noteId: page.id))??.revision == opened + 2 }
            check("a pause in typing saves the note", savedByItself)

            // The keys that cross from one block to the next.
            editor.select(.caret("h1", 4))
            editor.page.textView(for: "h1")?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            let split = editor.document.blocks.prefix(2).map(\.text.string)
            check("Return splits a block in two", split == ["Trip", " plan"] && editor.document.blocks[1].kind == .heading)
            (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
            check("Backspace at the start joins it back", editor.document.blocks[0].text.string == "Trip plan")

            // A save from elsewhere must replace what the editor shows.
            await coordinator.flush()
            let replacement = #"{"type":"doc","content":[{"type":"paragraph","attrs":{"blockId":"r1"},"content":[{"type":"text","text":"Replaced elsewhere"}]}]}"#
            _ = try store.saveDocument(noteId: page.id, content: replacement, origin: "another-window")
            coordinator.show(noteID: page.id, editable: true, change: model.documentChange(for: page.id))
            check("a save made elsewhere replaces what the editor shows", sameJSON(editor.json, replacement))

            // Pasted rich text is converted by the core, not taken as it comes.
            let board = NSPasteboard(name: NSPasteboard.Name("heracles-self-test-\(UUID().uuidString)"))
            defer { board.releaseGlobally() }
            board.clearContents()
            board.setString("<h6 onclick=\"x()\">Deep</h6><p>kept <a href=\"javascript:alert(1)\">bad</a></p><script>alert(1)</script>", forType: .html)
            editor.select(.caret("r1", 18))
            let pasted = editor.paste(from: board)
            let afterPaste = editor.json
            check(
                "pasted HTML is converted by the core's rules",
                pasted && afterPaste.contains("\"level\":4") && afterPaste.contains("kept")
                    && !afterPaste.contains("alert") && !afterPaste.contains("onclick"))

            editor.duplicate("r1")
            let texts = editor.document.blocks.map(\.text.string)
            let ids = Set(editor.document.allBlocks.map(\.id))
            // The original must keep its id, or links to it would break.
            check(
                "duplicating a block leaves the original's id alone",
                texts.prefix(2) == ["Replaced elsewhere", "Replaced elsewhere"] && editor.document.blocks[0].id == "r1"
                    && ids.count == editor.document.allBlocks.count)

            check("a block can be brought into view by its id", editor.reveal("r1"))
            editor.undo()
            editor.undo()
            check("undo takes the edits back", sameJSON(editor.json, replacement))

            // A screenshot on the clipboard is a picture and nothing else.
            // The Edit menu's Paste is asked of the text view with the
            // keyboard whether it can be chosen, and Command-V goes the
            // same way.
            board.clearContents()
            board.setData(samplePicture(), forType: .png)
            editor.pasteboard = board
            editor.select(.caret("r1", 0))
            let typedIn = window.firstResponder as? BlockTextView
            let pasteItem = NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
            check("with a screenshot on the clipboard, Paste can be chosen", typedIn?.validateUserInterfaceItem(pasteItem) == true)
            typedIn?.paste(nil)
            let pastedPicture = editor.document.blocks.first { $0.kind == .image }
            check("and it is pasted as an image block", pastedPicture != nil)
            let pastedShown = await waitUntil {
                pastedPicture.map { (editor.page.blockView(for: $0.id) as? ImageBlockView)?.hasPicture == true } ?? false
            }
            check("which shows the picture, kept in the image store", pastedShown)
            editor.pasteboard = .general

            // A file from elsewhere. A CSV becomes a page with a table,
            // and a cell of it is typed in like any other text.
            await coordinator.flush()
            let files = directory.appendingPathComponent("files-to-import")
            try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
            let file = files.appendingPathComponent("Kit list.csv")
            try "Item,Qty\nLantern,2\n".write(to: file, atomically: true, encoding: .utf8)
            let sheet = try store.importFile(path: file.path, parentId: nil)
            coordinator.show(noteID: sheet.id, editable: true, change: nil)
            window.layoutIfNeeded()
            let table = editor.document.blocks.first
            check(
                "an imported CSV file is a page with a table, its first row a header row",
                sheet.title == "Kit list" && table?.kind == .table && table?.children.count == 2 && table?.table?.headerRow == true)
            check("the table is one view, which draws its cells", table.map { editor.page.blockView(for: $0.id) is TableBlockView } == true)
            if let cell = table?.children.last?.children.first {
                check("a cell has a place on the page and no view of its own", (editor.page.frame(of: cell.id)?.height ?? 0) > 0 && editor.page.blockView(for: cell.id) == nil)
                editor.select(.caret(cell.id, cell.text.length))
                check("the caret is in a text view put over the cell", (window.firstResponder as? BlockTextView)?.blockID == cell.id)
                editor.insertText(" zzcelltyped")
                await coordinator.flush()
                let saved = try store.getDocument(noteId: sheet.id)?.content ?? ""
                check("what is typed in a cell is saved to the core", saved.contains("Lantern zzcelltyped") && saved.contains("tableHeader"))
                check("and is searchable", try store.searchNotes(query: "zzcelltyped", limit: 5).map(\.note.id) == [sheet.id])
                check("the editor shows the table as the core stored it", sameJSON(editor.json, saved))
                (window.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.insertTab(_:)))
                check("Tab goes to the next cell", (window.firstResponder as? BlockTextView)?.blockID == table?.children.last?.children.last?.id)
            } else {
                check("the table has cells", false)
            }
            // A PDF, kept whole. It is drawn here, read by PDFKit off the
            // main thread as the app reads one, and shown in the system's
            // PDF view in a window.
            let source = files.appendingPathComponent("Ferry timetable.pdf")
            try SamplePDF.data(pages: SamplePDF.timetable).write(to: source)
            let bytes = try Data(contentsOf: source)
            let workspace = Workspace(model: model)
            let pdfs = await workspace.importPDFs([source], into: nil, before: nil)
            check("an imported PDF is a note of its own kind, and is opened", pdfs.map(\.kind) == [.pdf] && workspace.tree.activeNoteID == pdfs.first?.id)
            if let pdf = pdfs.first, let kept = try store.noteFile(noteId: pdf.id), let path = kept.path {
                check("its file is kept whole in the library", (try? Data(contentsOf: URL(fileURLWithPath: path))) == bytes && path.hasPrefix(directory.path))
                check("search finds it by a word on its second page", try store.searchNotes(query: "midday", limit: 5).map(\.note.id) == [pdf.id])

                let pane = PDFPaneController()
                let pdfWindow = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
                pdfWindow.isReleasedWhenClosed = false
                pdfWindow.contentView = pane.view
                pdfWindow.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
                pdfWindow.orderBack(nil)
                pane.show(URL(fileURLWithPath: path))
                pdfWindow.layoutIfNeeded()
                check("the system's PDF view shows its three pages", pane.pageCount == 3 && pane.pdfView.document?.pageCount == 3 && !pane.isLocked)
                pane.findText = "midday"
                pane.find()
                // A word is looked for off to the side.
                let looked = await waitUntil { !pane.isFinding }
                check("a word is found on the page it is on", looked && pane.pageIndex == 1 && !pane.notFound)
                pdfWindow.close()

                let made = workspace.makePageOfActivePDF()
                let text = try made.flatMap { try store.getDocument(noteId: $0.id)?.content } ?? ""
                check("a page made of it holds its text and is an ordinary page", made?.title == "Ferry timetable (text)" && made?.kind == .page && text.contains("Midday 12:15"))
                workspace.open(pdf.id)
                let out = files.appendingPathComponent("out.pdf")
                check("it comes back out as the file it was", workspace.exportActivePDF(to: out) && (try? Data(contentsOf: out)) == bytes)
                _ = try store.deleteNote(id: pdf.id)
                check("deleted for good, its file leaves the library", !FileManager.default.fileExists(atPath: path))
            } else {
                check("the PDF's file is in the library", false)
            }
            // A whiteboard: made through the core, shown by its coordinator
            // in a window, a card made with the tool and typed in, saved,
            // found by search, moved and put back, and exported.
            let boardNote = try store.createNote(new: NewNote(kind: .whiteboard, title: "Self-test board"))
            let boards = WhiteboardCoordinator(model: model)
            let boardWindow = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            boardWindow.isReleasedWhenClosed = false
            boardWindow.contentView = boards.board.scrollView
            boardWindow.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            boardWindow.orderBack(nil)
            boardWindow.layoutIfNeeded()
            boards.show(noteID: boardNote.id, editable: true, change: nil)
            let canvas = boards.board
            check("a new whiteboard is a note of its own kind with nothing on it", boardNote.kind == .whiteboard && canvas.document.items.isEmpty)

            canvas.tool = .card
            canvas.pointerDown(at: CGPoint(x: 40, y: 40), modifiers: [], clicks: 1)
            canvas.pointerUp(at: CGPoint(x: 40, y: 40), modifiers: [])
            let made = canvas.document.items.first
            let cardView = made.flatMap { canvas.view(of: $0.id) as? WhiteboardCardView }
            check(
                "the card tool makes a card, which holds a real editor's page and takes the keyboard",
                made?.kind.isCard == true && cardView?.editor.page.superview === cardView && canvas.editingCard == made?.id
                    && (boardWindow.firstResponder as? BlockTextView)?.isDescendant(of: cardView ?? NSView()) == true)
            if let typing = boardWindow.firstResponder as? BlockTextView {
                for letter in "Friday zzboardtyped" { typing.insertText(String(letter), replacementRange: typing.selectedRange()) }
            }
            canvas.endEditingIfNeeded()
            await boards.flush()
            let savedBoard = try store.getDocument(noteId: boardNote.id)?.content ?? ""
            check("what is typed in a card is saved to the core as a card of the board", savedBoard.contains("boardCard") && savedBoard.contains("zzboardtyped"))
            check("and the board is found by it", try store.searchNotes(query: "zzboardtyped", limit: 5).map(\.note.kind) == [.whiteboard])

            if let made {
                let before = canvas.document.frame(of: made.id, canvas.layout)?.origin
                canvas.select([made.id])
                canvas.change { $0.move([made.id], by: CGSize(width: 300, height: 120)) }
                let movedView = canvas.view(of: made.id)?.frame.origin == CGPoint(x: 340, y: 160)
                canvas.undo()
                check("a card is moved, its view with it, and Undo puts it back", movedView && canvas.document.frame(of: made.id, canvas.layout)?.origin == before)
            }
            let boardPDF = canvas.pdfData().flatMap { PDFDocument(data: $0) }
            check(
                "the board is exported as one page of PDF whose text is text",
                boardPDF?.pageCount == 1 && boardPDF?.page(at: 0)?.string?.contains("zzboardtyped") == true)
            boardWindow.close()

            await checkMindMap(store: store, model: model, check: check)

            check("nothing went wrong along the way", model.lastError == nil)
        } catch {
            check("self-test ran to completion (\(error))", false)
        }

        // The build script puts the icon into the bundle, so only a built
        // app can be asked for it.
        if Bundle.main.bundleURL.pathExtension == "app" {
            check("the app carries its icon", appIconIsPresent())
        }

        print(failures == 0 ? "\nSELF-TEST PASSED" : "\nSELF-TEST FAILED (\(failures))")
        return failures == 0
    }

    /// A mind map: made through the model, shown by its coordinator in a
    /// window off the screen, a centre and two topics typed with Tab and
    /// Return through the real text view, a checkbox ticked with a click,
    /// saved, found by search, named for its centre, undone, and exported.
    private static func checkMindMap(store: Store, model: AppModel, check: (String, Bool) -> Void) async {
        guard let note = model.createNote(.mindMap, in: model.library.notebooks.first?.note.id) else {
            check("a mind map is made", false)
            return
        }
        let maps = MindMapCoordinator(model: model)
        let map = maps.map
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        defer { window.close() }
        maps.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        let centre = map.document.rootID
        check("a new mind map is a note of its own kind holding only its centre",
              note.kind == .mindMap && note.title == MindMapCoordinator.defaultTitle && map.document.topics.count == 1)

        func typing() -> TopicTextView? { window.firstResponder as? TopicTextView }
        func type(_ text: String) {
            for letter in text {
                guard let view = typing() else { return }
                view.insertText(String(letter), replacementRange: view.selectedRange())
            }
        }
        map.select([centre])
        map.perform(.editTitle)
        type("Self-test trip zzmaptyped")
        typing()?.doCommand(by: #selector(NSResponder.insertTab(_:)))
        type("[] Ferry")
        typing()?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        type("Boots")
        typing()?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        let children = map.document.children(of: centre)
        check("a centre and two topics are typed with Tab and Return through the text view",
              map.typing == nil && children.count == 2 && children.map(map.document.plainTitle) == ["Ferry", "Boots"]
                  && map.document.plainTitle(of: centre) == "Self-test trip zzmaptyped")

        let ferry = children.first ?? ""
        if let box = map.box(of: ferry), let tick = box.checkbox, let frame = map.layout.frames[ferry] {
            let point = CGPoint(x: frame.minX + tick.midX, y: frame.minY + tick.midY)
            map.pointerDown(at: point, modifiers: [], clicks: 1)
            map.pointerUp(at: point, modifiers: [])
        }
        check("a click on a topic's checkbox ticks it", map.document.topics[ferry]?.check == .done)

        await maps.flush()
        let saved = (try? store.getDocument(noteId: note.id)?.content) ?? ""
        check("the map is saved to the core with its three topics",
              saved.components(separatedBy: #""mindTopic""#).count - 1 == 3 && saved.contains("Boots"))
        check("and the map is found by a title on it",
              (try? store.searchNotes(query: "zzmaptyped", limit: 5).map(\.note.kind)) == [.mindMap])
        let renamed = await waitUntil { model.library.note(note.id)?.title == "Self-test trip zzmaptyped" }
        check("a new map takes the name of its centre", renamed)

        map.undo()
        let untick = map.document.topics[ferry]?.check == .todo
        map.undo()
        check("Undo takes back the tick, and then the last topic",
              untick && map.document.children(of: centre).map(map.document.plainTitle) == ["Ferry"])

        let pdf = map.pdfData().flatMap { PDFDocument(data: $0) }
        check("the map is exported as one page of PDF holding its centre's title as text",
              pdf?.pageCount == 1 && pdf?.page(at: 0)?.string?.contains("zzmaptyped") == true)
        await maps.flush()
    }

    /// Whether the bundle holds both forms of its icon: the layered one in
    /// the asset archive, which macOS 26 and later draw in their light, dark,
    /// clear and tinted styles, and the plain icon file for everything else.
    private static func appIconIsPresent() -> Bool {
        guard let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconName") as? String,
            let file = Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String,
            Bundle.main.url(forResource: "Assets", withExtension: "car") != nil,
            let plain = Bundle.main.url(forResource: file, withExtension: "icns"),
            NSImage(contentsOf: plain)?.isValid == true,
            let layered = NSImage(named: name)
        else { return false }
        return layered.isValid
    }

    /// A real picture, small: a 4 by 4 blue square as PNG.
    private static func samplePicture() -> Data {
        let image = NSImage(size: NSSize(width: 4, height: 4), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
        else { return Data() }
        return png
    }

    private static func waitUntil(timeout: Duration = .seconds(10), _ condition: () async -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return await condition()
    }

    private static func sameJSON(_ a: String, _ b: String) -> Bool {
        guard let first = JSONValue(text: a), let second = JSONValue(text: b) else { return false }
        return first == second
    }
}
