import AppKit
import HeraclesCore
import PDFKit
import SwiftUI

/// Draws the app's window into image files, using a throwaway library of
/// sample notes. A way to look at the interface without a screen recording,
/// and without anything else on the screen ending up in the picture.
/// Run with `Heracles --snapshot <folder>`.
@MainActor
public enum Snapshot {
    public static func write(to folder: String) async -> Bool {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("heracles-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        do {
            let store = try Store(dataDir: directory.path)
            let model = try AppModel(store: store)
            let (page, list) = try fill(store)
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            let file = { (name: String) in URL(fileURLWithPath: folder).appendingPathComponent("\(name).png") }
            for (name, selected) in [("page", page), ("board", list)] {
                try await draw(RootView(model: model, selecting: selected), to: file(name))
            }
            // The sidebar with every row of its tree open, and with a search
            // typed into its field.
            try await draw(RootView(model: model, selecting: page), to: file("sidebar-open")) {
                for outline in views(of: NSOutlineView.self) { outline.expandItem(nil, expandChildren: true) }
            }
            try await draw(RootView(model: model, selecting: page), to: file("search")) {
                for field in views(of: SidebarSearchFieldView.self) {
                    field.stringValue = "ferry"
                    field.delegate?.controlTextDidChange?(Notification(name: NSControl.textDidChangeNotification, object: field))
                }
            }
            // A todo list's first card, as the window that opens on it, at
            // the size that window starts with.
            if let card = try store.listTasks(todoListId: list).first(where: { $0.parentTaskId == nil }) {
                try await draw(
                    TaskDetailView(todoListID: list, rootTaskID: card.id).environment(model).frame(width: 560, height: 640),
                    to: file("task"))
            }
            // Two panes side by side, and the quick switcher over them. Then
            // three as dragging arranges them, and a drag in flight.
            let workspace = Workspace(model: model)
            workspace.open(page)
            workspace.open(list, inSplit: .right)
            try await draw(
                PaneNodeView(node: workspace.tree.root, workspace: workspace).environment(model).frame(width: 1100, height: 700),
                to: file("split"))
            try await draw(SwitcherView(workspace: workspace).padding(40), to: file("switcher"))
            try await drawArranging(model: model, page: page, list: list, to: file)
            try await drawEditor(model: model, page: page, to: file)
            try await drawTables(model: model, to: file)
            try await drawPDF(model: model, to: file)
            try await drawWhiteboard(model: model, to: file)
            try await drawMindMap(model: model, to: file)
            try await drawEmoji(to: file)
            try await drawGitHub(model: model, to: file)
            return true
        } catch {
            print("Snapshot failed: \(error)")
            return false
        }
    }

    /// Panes as dragging arranges them: two side by side over a third. Then
    /// the third held over the left of the first, with the half it would
    /// take tinted.
    private static func drawArranging(model: AppModel, page: String, list: String, to file: (String) -> URL) async throws {
        let workspace = Workspace(model: model)
        // No mouse button is down while a picture is drawn, and a drag
        // nobody holds is ended.
        workspace.isDragHeld = { true }
        workspace.open(page)
        workspace.open(list, inSplit: .right)
        if let ferry = try model.store.listNotes().first(where: { $0.title == "Ferry times" }) {
            workspace.open(ferry.id, inSplit: .right)
        }
        let third = workspace.tree.focusedLeafID
        workspace.tree.drop(.pane(leafID: third), at: .beside(nodeID: workspace.tree.root.id, side: .down))
        func panes() -> some View {
            PaneNodeView(node: workspace.tree.root, workspace: workspace).environment(model).frame(width: 1100, height: 700)
        }
        try await draw(panes(), to: file("panes-arranged"))

        if let first = workspace.tree.leaves.first {
            workspace.beginPaneDrag(.pane(leafID: third))
            workspace.hoverPaneDrag(at: .beside(nodeID: first.id, side: .left))
            try await draw(panes(), to: file("pane-drop"))
            workspace.endPaneDrag()
        }
    }

    /// Every view of one kind in the windows there are, the one being drawn
    /// among them. A way to reach what SwiftUI wraps: an outline view, a
    /// search field.
    private static func views<T: NSView>(of kind: T.Type) -> [T] {
        func find(in view: NSView) -> [T] {
            (view as? T).map { [$0] } ?? [] + view.subviews.flatMap(find)
        }
        return NSApp.windows.compactMap(\.contentView).flatMap(find)
    }

    /// A small library with one of everything. Returns a page and a todo list.
    private static func fill(_ store: Store) throws -> (page: String, list: String) {
        let notebook = try store.listNotes()[0]
        _ = try store.renameNote(id: notebook.id, title: "Personal")
        let section = try store.createNote(new: NewNote(kind: .section, parentId: notebook.id, title: "Travel"))
        let picture = try store.storeImage(bytes: samplePicture(), mime: "image/png")
        let page = try store.createNote(
            new: NewNote(parentId: section.id, title: "Trip plan", icon: "🧭", content: sampleDocument(picture: picture.url)))
        _ = try store.createNote(new: NewNote(parentId: page.id, title: "Packing list"))
        _ = try store.createNote(new: NewNote(parentId: section.id, title: "Ferry times", content: tableDocument()))
        try importSamplePDF(into: section.id, store: store)
        try makeSampleWhiteboard(in: section.id, linkingTo: page.id, store: store)
        try makeSampleMindMap(in: section.id, store: store)
        _ = try store.setNoteFavorited(id: page.id, favorited: true)
        let archived = try store.createNote(new: NewNote(parentId: notebook.id, title: "Last year"))
        _ = try store.setNoteArchived(id: archived.id, archived: true)
        let trashed = try store.createNote(new: NewNote(parentId: notebook.id, title: "Old draft"))
        _ = try store.trashNote(id: trashed.id)
        _ = try store.createNote(new: NewNote(kind: .notebook, title: "Work"))

        let list = try store.createNote(new: NewNote(kind: .todoList, parentId: section.id, title: "Before we leave"))
        let columns = try store.listColumns(todoListId: list.id)
        let ferry = try store.createTask(new: NewTask(todoListId: list.id, columnId: columns[0].id, title: "Book the ferry"))
        _ = try store.updateTask(
            id: ferry.id,
            patch: TaskPatch(
                description: "Check the winter timetable first.",
                dueDate: .some("2026-12-01T14:00:00.000Z"), priority: 1, labels: ["travel", "tickets"],
                reminders: ["2026-11-30T09:00:00.000Z"], location: .some("Harbour office")))
        _ = try store.createComment(taskId: ferry.id, body: "The 9:40 sailing is the one with space for the car.")
        for (title, done) in [("Outbound", true), ("Return", false)] {
            let sub = try store.createTask(new: NewTask(todoListId: list.id, parentTaskId: ferry.id, title: title))
            _ = try store.updateTask(id: sub.id, patch: TaskPatch(completed: done))
        }
        _ = try store.createTask(new: NewTask(todoListId: list.id, columnId: columns[0].id, title: "Water the plants"))
        _ = try store.createTask(new: NewTask(todoListId: list.id, columnId: columns[1].id, title: "Pack the lantern"))
        let done = try store.createTask(new: NewTask(todoListId: list.id, columnId: columns[2].id, title: "Renew passport"))
        _ = try store.updateTask(id: done.id, patch: TaskPatch(completed: true))
        return (page.id, list.id)
    }

    /// The editor by itself, in the states a still picture can show: the
    /// block handle and the slash menu, narrowed by a few letters and with
    /// every block in it, and whole blocks selected in the dark.
    private static func drawEditor(model: AppModel, page: String, to file: (String) -> URL) async throws {
        for (name, dark, typed) in [("editor-selection", true, ""), ("editor-menu", false, " /he"), ("editor-menu-all", false, " /")] {
            let coordinator = EditorCoordinator(model: model)
            let editor = coordinator.editor
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await draw(EditorHolder(scrollView: editor.scrollView).frame(width: 820, height: 900), to: file(name), appearance: appearance) {
                coordinator.show(noteID: page, editable: true, change: nil)
                if dark {
                    editor.select(.blocks(Array(editor.document.blocks.map(\.id)[2...4])))
                } else if let last = editor.document.blocks.last {
                    editor.select(.caret(last.id, last.text.length))
                    // One key at a time, as they are typed.
                    for key in typed { editor.insertText(String(key)) }
                    if let frame = editor.page.frame(of: editor.document.blocks[1].id) {
                        editor.page.showHandle(at: NSPoint(x: frame.midX, y: frame.midY))
                    }
                }
            }
        }
    }

    /// A note with a table in it: with the caret in a cell, which is where
    /// the table's one text view and its two buttons show, and in the dark
    /// with the table selected whole.
    private static func drawTables(model: AppModel, to file: (String) -> URL) async throws {
        guard let times = try model.store.listNotes().first(where: { $0.title == "Ferry times" }) else { return }
        for (name, dark) in [("table", false), ("table-dark", true)] {
            let coordinator = EditorCoordinator(model: model)
            let editor = coordinator.editor
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            try await draw(EditorHolder(scrollView: editor.scrollView).frame(width: 820, height: 520), to: file(name), appearance: appearance) {
                coordinator.show(noteID: times.id, editable: true, change: nil)
                guard let table = editor.document.blocks.first(where: { $0.kind == .table }) else { return }
                if dark {
                    editor.select(.blocks([table.id]))
                } else if let cell = editor.document.cell(in: table.id, row: 2, column: 0) {
                    editor.select(.caret(cell.id, cell.text.length))
                }
            }
        }
    }

    /// A whiteboard with one of everything on it: a shape behind two cards
    /// (one a sticky note), an arrow between them, a link to a page, and a
    /// stroke of the pen.
    private static func makeSampleWhiteboard(in parent: String, linkingTo page: String, store: Store) throws {
        func text(_ string: String) -> String { #"[{"type":"text","text":"\#(string)"}]"# }
        func task(_ string: String, _ done: Bool) -> String {
            #"{"type":"taskItem","attrs":{"checked":\#(done)},"content":[{"type":"paragraph","content":\#(text(string))}]}"#
        }
        let friday = [
            #"{"type":"heading","attrs":{"level":3},"content":\#(text("Friday"))}"#,
            #"{"type":"paragraph","content":\#(text("First ferry out, back on the last one."))}"#,
            #"{"type":"taskList","content":[\#(task("Book the ferry", true)),\#(task("Water the plants", false)),\#(task("Pack the lantern", false))]}"#,
        ]
        let sticky = [#"{"type":"paragraph","content":\#(text("Last ferry back is 17:40. No later one in winter."))}"#]
        let points = stride(from: 0, to: 260, by: 10).flatMap { x -> [Double] in [Double(120 + x), 470 + 14 * sin(Double(x) / 22)] }
        let things = [
            #"{"type":"boardShape","attrs":{"id":"plan","x":40,"y":40,"width":760,"height":400,"shape":"rectangle","color":"blue"}}"#,
            #"{"type":"boardCard","attrs":{"id":"friday","x":80,"y":90,"width":320,"height":0,"color":null},"content":[\#(friday.joined(separator: ","))]}"#,
            #"{"type":"boardCard","attrs":{"id":"ferry","x":540,"y":110,"width":200,"height":200,"color":"yellow"},"content":[\#(sticky.joined(separator: ","))]}"#,
            #"{"type":"boardShape","attrs":{"id":"gem","x":560,"y":480,"width":150,"height":110,"shape":"diamond","color":"green"}}"#,
            #"{"type":"boardShape","attrs":{"id":"oval","x":860,"y":120,"width":170,"height":110,"shape":"ellipse","color":"orange"}}"#,
            #"{"type":"boardLink","attrs":{"id":"link","x":80,"y":360,"width":260,"noteId":"\#(page)"}}"#,
            #"{"type":"boardArrow","attrs":{"id":"arrow","from":{"item":"friday"},"to":{"item":"ferry"},"ends":"end","color":"gray"}}"#,
            #"{"type":"boardArrow","attrs":{"id":"arrow2","from":{"item":"ferry"},"to":{"item":"oval"},"ends":"both","color":"purple"}}"#,
            #"{"type":"boardInk","attrs":{"id":"ink","points":[\#(points.map { String(format: "%.1f", $0) }.joined(separator: ","))],"width":3,"color":"red"}}"#,
        ]
        let board = try store.createNote(new: NewNote(kind: .whiteboard, parentId: parent, title: "Trip board", icon: "🗺️"))
        _ = try store.saveDocument(noteId: board.id, content: #"{"type":"doc","content":[\#(things.joined(separator: ","))]}"#, origin: nil)
    }

    /// A whiteboard in a pane: at its true size with a card selected, in
    /// the dark at a smaller size with a card being typed in, and close up.
    private static func drawWhiteboard(model: AppModel, to file: (String) -> URL) async throws {
        guard let note = try model.store.listNotes().first(where: { $0.kind == .whiteboard }) else { return }
        for (name, dark, zoom) in [("whiteboard", false, 1.0), ("whiteboard-dark", true, 0.75), ("whiteboard-zoomed", false, 2.0)] {
            let workspace = Workspace(model: model)
            workspace.open(note.id)
            try await draw(
                PaneNodeView(node: workspace.tree.root, workspace: workspace).environment(model).frame(width: 1100, height: 700),
                to: file(name), appearance: NSAppearance(named: dark ? .darkAqua : .aqua)
            ) {
                guard let board = workspace.focusedBoard else { return }
                board.zoom(to: zoom, around: nil)
                if dark {
                    board.center(on: CGPoint(x: 520, y: 320))
                    board.beginEditing("friday")
                } else if zoom > 1 {
                    board.center(on: CGPoint(x: 420, y: 230))
                    board.select(["ferry"])
                } else {
                    board.center(on: CGPoint(x: 540, y: 320))
                    board.select(["friday"])
                }
            }
        }
    }

    /// A mind map of about thirty topics with one of everything on it:
    /// markers, a checkbox ticked and one not, labels, a link, a note, a
    /// picture, a folded branch, a boundary, a summary, a relationship with
    /// words that runs past the centre, and a floating topic.
    private static func makeSampleMindMap(in parent: String, store: Store) throws {
        let picture = try store.storeImage(bytes: samplePicture(), mime: "image/png")
        func text(_ string: String) -> String { #"[{"type":"text","text":"\#(string)"}]"# }
        func topic(_ id: String, _ title: String, _ attrs: String = "", labels: [String] = [], extra: [String] = []) -> String {
            let content = [#"{"type":"mindTitle","content":\#(text(title))}"#]
                + labels.map { #"{"type":"mindLabel","content":\#(text($0))}"# } + extra
            return #"{"type":"mindTopic","attrs":{"id":"\#(id)"\#(attrs.isEmpty ? "" : "," + attrs)},"content":[\#(content.joined(separator: ","))]}"#
        }
        let note = #"{"type":"mindNote","content":[{"type":"paragraph","content":\#(text("Leave by seven. The harbour car park fills by half past eight."))}]}"#
        let image = #"{"type":"image","attrs":{"src":"\#(picture.url)","alt":null,"title":null}}"#
        let nodes = [
            #"{"type":"mindMap","attrs":{"theme":"classic"}}"#,
            topic("c", "Coast trip"),
            topic("fri", "Friday", #""parent":"c","side":"right","color":"blue""#),
            topic("ferry", "Book the ferry", #""parent":"fri","check":"done","markers":["⭐"],"href":"https://example.com/ferries""#),
            topic("car", "Pack the car", #""parent":"fri""#, labels: ["boots", "tent"]),
            topic("tent", "Tent and pegs", #""parent":"car""#),
            topic("stove", "Stove and gas", #""parent":"car""#),
            topic("lantern", "The lantern", #""parent":"car","check":"todo""#),
            topic("drive", "Drive to the harbour", #""parent":"fri""#, extra: [note]),
            topic("sat", "Saturday", #""parent":"c","side":"right","color":"green""#),
            topic("path", "Coast path", #""parent":"sat","markers":["🥾"]"#),
            topic("lunch", "Lunch at the inn", #""parent":"sat""#, extra: [image]),
            topic("swim", "Swim if it is warm", #""parent":"sat","check":"todo""#),
            topic("sun", "Sunday", #""parent":"c","side":"right","color":"orange","folded":true"#),
            topic("museum", "Museum", #""parent":"sun""#),
            topic("last", "Last ferry 17:40", #""parent":"sun""#),
            topic("budget", "Budget", #""parent":"c","side":"left","color":"purple""#),
            topic("fare", "Ferry 18.50", #""parent":"budget""#),
            topic("camp", "Camping 24.00", #""parent":"budget""#),
            topic("food", "Food 40.00", #""parent":"budget""#),
            topic("total", "About 80 in all", #""parent":"budget","summary":["fare","camp","food"]"#),
            topic("pack", "Packing", #""parent":"c","side":"left","color":"red""#),
            topic("boots", "Boots", #""parent":"pack""#),
            topic("rain", "Rain jackets", #""parent":"pack""#),
            topic("camera", "Camera", #""parent":"pack","markers":["📷"]"#),
            topic("map", "The paper map", #""parent":"pack""#),
            topic("ideas", "Ideas", #""parent":"c","side":"left","color":"teal""#),
            topic("kayak", "Kayak hire", #""parent":"ideas""#),
            topic("light", "Lighthouse tour", #""parent":"ideas","markers":["💡"]"#),
            topic("dog", "Ask about the dog", #""x":300,"y":220"#),
            #"{"type":"mindBoundary","attrs":{"id":"wear","topics":["boots","rain"],"color":"gray"},"content":[{"type":"mindTitle","content":\#(text("Wear on the day"))}]}"#,
            #"{"type":"mindRelation","attrs":{"id":"needs","from":"path","to":"boots"},"content":[{"type":"mindTitle","content":\#(text("needs"))}]}"#,
        ]
        let map = try store.createNote(new: NewNote(kind: .mindMap, parentId: parent, title: "Coast trip", icon: "🧭"))
        _ = try store.saveDocument(noteId: map.id, content: #"{"type":"doc","content":[\#(nodes.joined(separator: ","))]}"#, origin: nil)
    }

    /// The sample mind map in a pane: each of the seven shapes in Classic,
    /// each of the five looks as a mind map, the map in the dark, as an
    /// outline, and with the caret in a title and the slash menu open. Each
    /// shape and look is set without a step and without saving, so that
    /// each picture starts from the map as it was made.
    private static func drawMindMap(model: AppModel, to file: (String) -> URL) async throws {
        guard let note = try model.store.listNotes().first(where: { $0.kind == .mindMap }) else { return }
        enum Extra { case none, outline, typing }
        var pictures: [(name: String, shape: MapStructure, look: MapLookName, dark: Bool, extra: Extra)] = []
        for shape in MapStructure.allCases { pictures.append(("mindmap-\(shape.rawValue)", shape, .classic, false, .none)) }
        for look in MapLookName.allCases { pictures.append(("mindmap-\(look.rawValue)", .map, look, false, .none)) }
        pictures.append(("mindmap-dark", .map, .classic, true, .none))
        pictures.append(("mindmap-outline", .map, .classic, false, .outline))
        pictures.append(("mindmap-typing", .map, .classic, false, .typing))
        for picture in pictures {
            let workspace = Workspace(model: model)
            workspace.open(note.id)
            try await draw(
                PaneNodeView(node: workspace.tree.root, workspace: workspace).environment(model).frame(width: 1100, height: 700),
                to: file(picture.name), appearance: NSAppearance(named: picture.dark ? .darkAqua : .aqua)
            ) {
                guard let map = workspace.focusedMap else { return }
                map.changeQuietly { document in
                    document.look = picture.look
                    document.update([document.rootID]) { $0.structure = picture.shape }
                }
                switch picture.extra {
                case .none:
                    map.perform(.zoomToFit)
                case .outline:
                    map.perform(.outline(true))
                    map.select(["car"])
                case .typing:
                    map.perform(.actualSize)
                    map.select(["swim"])
                    map.perform(.editTitle)
                    for key in " /" {
                        map.textView.insertText(String(key), replacementRange: map.textView.selectedRange())
                    }
                }
            }
        }
    }

    /// A PDF drawn here, imported the way the app imports one: read by
    /// PDFKit, and kept whole by the core.
    private static func importSamplePDF(into parent: String, store: Store) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-snapshot-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Ferry timetable.pdf")
        let sailings = ["07:40  Harbour to the island", "09:10  Island to the harbour", "12:15  Harbour to the island",
                        "13:45  Island to the harbour", "17:40  Harbour to the island", "19:10  Island to the harbour"]
        let pages = [
            ["Ferry timetable", "Winter, from the first of November", ""] + sailings
                + ["", "Cars are booked a week ahead at the harbour office.", "The last sailing back is the 19:10. There is no later one in winter."],
            ["Weekdays", ""] + sailings + ["", "Fares", "Car and two adults, return: 18.50", "Foot passenger, return: 6.00"],
            ["Sundays and holidays", ""] + sailings.prefix(4) + ["", "No sailing after dark."],
        ]
        try SamplePDF.data(pages: pages).write(to: file)
        guard let reading = PDFReader.read(file) else { throw CocoaError(.fileReadCorruptFile) }
        _ = try store.importPdf(path: file.path, parentId: parent, text: PdfText(pages: reading.pages, copyable: reading.copyable))
    }

    /// A PDF note in a pane: its bar, its thumbnails and its pages, on its
    /// second page, and the same in the dark.
    private static func drawPDF(model: AppModel, to file: (String) -> URL) async throws {
        guard let pdf = try model.store.listNotes().first(where: { $0.kind == .pdf }) else { return }
        for (name, dark) in [("pdf", false), ("pdf-dark", true)] {
            let workspace = Workspace(model: model)
            workspace.pdfPlaces[pdf.id] = PDFPlace(pageIndex: 1, scale: nil)
            workspace.open(pdf.id)
            try await draw(
                PaneNodeView(node: workspace.tree.root, workspace: workspace).environment(model).frame(width: 1100, height: 700),
                to: file(name), appearance: NSAppearance(named: dark ? .darkAqua : .aqua)
            ) {
                for pane in views(of: PDFPaneView.self) { pane.controller?.thumbnailsShown = true }
            }
        }
    }

    /// Draw the pages of every PDF view under `host` into a picture of it.
    ///
    /// PDFKit draws its pages in tiles that a picture of a window which is
    /// not on the screen does not reach: they come out blank. The view the
    /// pages sit in draws them when it is asked to draw as it would to
    /// print, and that is laid over where the view sits.
    private static func drawPDFPages(under host: NSView, into bitmap: NSBitmapImageRep) {
        func find(in view: NSView) -> [PDFView] {
            ((view as? PDFView).map { [$0] } ?? []) + view.subviews.flatMap(find)
        }
        let views = find(in: host).filter { !$0.isHiddenOrHasHiddenAncestor && $0.document?.isLocked == false }
        guard !views.isEmpty, let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        defer { NSGraphicsContext.restoreGraphicsState() }
        for pdfView in views {
            guard let pages = pdfView.documentView, let image = NSImage(data: pages.dataWithPDF(inside: pages.visibleRect)) else { continue }
            var place = pages.convert(pages.visibleRect, to: host)
            // The picture is drawn from its bottom edge up.
            if host.isFlipped { place.origin.y = host.bounds.height - place.maxY }
            image.draw(in: place)
        }
    }

    /// A page with a table: a header row, a column aligned right, a cell of
    /// two lines, and a mark and a link in cells.
    private static func tableDocument() -> String {
        func text(_ string: String, _ marks: String...) -> String {
            let list = marks.map { $0.hasPrefix("http") ? #"{"type":"link","attrs":{"href":"\#($0)"}}"# : #"{"type":"\#($0)"}"# }
            return #"{"type":"text","text":"\#(string)""# + (list.isEmpty ? "" : #","marks":[\#(list.joined(separator: ","))]"#) + "}"
        }
        func cell(_ type: String, align: String? = nil, _ parts: String...) -> String {
            let attrs = align.map { #","attrs":{"align":"\#($0)"}"# } ?? ""
            return #"{"type":"\#(type)"\#(attrs),"content":[{"type":"paragraph","content":[\#(parts.joined(separator: ","))]}]}"#
        }
        func row(_ cells: String...) -> String { #"{"type":"tableRow","content":[\#(cells.joined(separator: ","))]}"# }
        let lineBreak = #"{"type":"hardBreak"}"#
        let rows = [
            row(
                cell("tableHeader", text("Sailing")), cell("tableHeader", text("Leaves")), cell("tableHeader", text("Arrives")),
                cell("tableHeader", align: "right", text("Fare"))),
            row(
                cell("tableCell", text("Morning")), cell("tableCell", text("07:40")), cell("tableCell", text("09:10")),
                cell("tableCell", align: "right", text("£18.50"))),
            row(
                cell("tableCell", text("Midday"), lineBreak, text("Not on Sundays", "italic")), cell("tableCell", text("12:15")),
                cell("tableCell", text("13:45")), cell("tableCell", align: "right", text("£18.50"))),
            row(
                cell("tableCell", text("Last one back", "bold")), cell("tableCell", text("17:40")), cell("tableCell", text("19:10")),
                cell("tableCell", align: "right", text("£21.00"))),
        ]
        let blocks = [
            #"{"type":"heading","attrs":{"level":2},"content":[\#(text("Winter timetable"))]}"#,
            #"{"type":"paragraph","content":[\#(text("From the ")),\#(text("harbour site", "https://example.com/ferries")),\#(text(", checked in November."))]}"#,
            #"{"type":"table","content":[\#(rows.joined(separator: ","))]}"#,
            #"{"type":"paragraph","content":[\#(text("Book the car a week ahead."))]}"#,
        ]
        return #"{"type":"doc","content":[\#(blocks.joined(separator: ","))]}"#
    }

    /// The panel emoji are chosen from, as it opens for a note's icon, and
    /// in the dark with a word typed and a skin tone chosen.
    private static func drawEmoji(to file: (String) -> URL) async throws {
        let size = EmojiPickerController.size
        for (name, dark, typed, tone) in [("emoji-panel", false, "", 0), ("emoji-search", true, "hand", 3)] {
            // Remembered for the picture, and not in the app's preferences.
            let memory = EmojiMemory(defaults: nil)
            memory.tone = tone
            for chosen in ["🎉", "👍🏽", "🧭"] { memory.note(chosen) }
            let picker = EmojiPickerController(purpose: .noteIcon, current: "🧭", canRemove: true, memory: memory) { _ in }
            try await draw(
                ControllerHolder(controller: picker).frame(width: size.width, height: size.height),
                to: file(name), appearance: NSAppearance(named: dark ? .darkAqua : .aqua), size: size
            ) {
                guard !typed.isEmpty else { return }
                picker.searchField.stringValue = typed
                picker.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: picker.searchField))
            }
        }
    }

    private struct ControllerHolder: NSViewControllerRepresentable {
        let controller: NSViewController
        func makeNSViewController(context: Context) -> NSViewController { controller }
        func updateNSViewController(_ controller: NSViewController, context: Context) {}
    }

    private struct EditorHolder: NSViewRepresentable {
        let scrollView: NSScrollView
        func makeNSView(context: Context) -> NSScrollView { scrollView }
        func updateNSView(_ view: NSScrollView, context: Context) {}
    }

    /// A picture to put in the sample note: a soft gradient with a sun.
    private static func samplePicture() -> Data {
        let image = NSImage(size: NSSize(width: 640, height: 220), flipped: false) { rect in
            NSGradient(starting: NSColor.systemTeal, ending: NSColor.systemIndigo)?.draw(in: rect, angle: 20)
            NSColor.systemYellow.setFill()
            NSBezierPath(ovalIn: NSRect(x: 470, y: 90, width: 90, height: 90)).fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
            let png = bitmap.representation(using: .png, properties: [:])
        else { return Data() }
        return png
    }

    /// One of every kind of block.
    private static func sampleDocument(picture: String) -> String {
        func text(_ string: String, _ marks: String...) -> String {
            let list = marks.map { $0.hasPrefix("http") ? #"{"type":"link","attrs":{"href":"\#($0)"}}"# : #"{"type":"\#($0)"}"# }
            return #"{"type":"text","text":"\#(string)""# + (list.isEmpty ? "" : #","marks":[\#(list.joined(separator: ","))]"#) + "}"
        }
        func block(_ type: String, _ attrs: String = "", _ content: String...) -> String {
            #"{"type":"\#(type)""# + (attrs.isEmpty ? "" : #","attrs":{\#(attrs)}"#)
                + (content.isEmpty ? "" : #","content":[\#(content.joined(separator: ","))]"#) + "}"
        }
        func para(_ parts: String...) -> String { #"{"type":"paragraph","content":[\#(parts.joined(separator: ","))]}"# }
        func item(_ type: String, _ attrs: String, _ parts: String...) -> String { block(type, attrs, parts.joined(separator: ",")) }
        let blocks = [
            block("heading", #""level":1"#, text("Three days on the coast")),
            para(
                text("We leave on "), text("Friday morning", "bold"), text(" and take the "), text("first ferry", "italic"),
                text(". The timetable is on the "), text("harbour site", "https://example.com/ferries"),
                text(", and the car booking code is "), text("FX-2291", "code"), text(". The old plan is "),
                text("off", "strike"), text(".")),
            block("heading", #""level":2"#, text("What to bring")),
            block(
                "bulletList", "",
                item("listItem", "", para(text("Tent and pegs")), block("bulletList", "", item("listItem", "", para(text("Spare guy lines"))))),
                item("listItem", "", para(text("Stove, gas and the lantern")))),
            block("orderedList", "", item("listItem", "", para(text("Load the car"))), item("listItem", "", para(text("Drive to the harbour")))),
            block(
                "taskList", "", item("taskItem", #""checked":true"#, para(text("Book the ferry"))),
                item("taskItem", #""checked":false"#, para(text("Water the plants")))),
            block("blockquote", "", para(text("The sea, once it casts its spell, holds one in its net of wonder forever."))),
            block("calloutBlock", #""emoji":"⚠️""#, para(text("The last ferry back is at 17:40. There is no later one in winter."))),
            block("toggleBlock", #""open":true"#, para(text("If it rains")), para(text("Museum in the morning, then the long lunch."))),
            block("heading", #""level":3"#, text("Costs")),
            block(
                "columnBlock", "",
                block("column", #""width":1"#, para(text("Ferry", "bold")), para(text("Car and two adults, return."))),
                block("column", #""width":1"#, para(text("Camping", "bold")), para(text("Two nights, pitch with a view.")))),
            block("codeMirrorBlock", #""language":"python","code":"total = ferry + 2 * pitch\nprint(round(total, 2))""#),
            block("horizontalRule"),
            block("image", #""src":"\#(picture)","alt":"The bay at dusk","title":null"#),
            para(text("More notes to come.")),
        ]
        return #"{"type":"doc","content":[\#(blocks.joined(separator: ","))]}"#
    }

    static func draw(
        _ view: some View, to file: URL, appearance: NSAppearance? = nil, size: NSSize = NSSize(width: 1100, height: 700),
        prepare: @MainActor () -> Void = {}
    ) async throws {
        defer { print("Wrote \(file.path)") }
        let frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        // Swift owns the window. AppKit must not also release it on close.
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        // An offscreen drawing has no window behind it, so paint one in.
        let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        window.contentView = host
        // Laid out as a real window, placed where no screen shows it.
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        try await Task.sleep(for: .seconds(1))
        prepare()
        try await Task.sleep(for: .seconds(1))

        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        drawPDFPages(under: host, into: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: file)
        window.close()
    }
}
