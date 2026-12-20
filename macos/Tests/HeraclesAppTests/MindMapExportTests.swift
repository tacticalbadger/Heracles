import AppKit
import Foundation
import HeraclesCore
import PDFKit
import Testing

@testable import HeraclesApp

/// A centre with three main topics, one of them folded over two, a second
/// level under the first, a boundary, a summary, a relationship and a
/// floating topic. Each topic's title is its id.
let exportMap = mindMapJSON([
    #""id": "Holiday""#,
    #""id": "Travel", "parent": "Holiday", "color": "blue""#, #""id": "Ferry", "parent": "Travel""#,
    #""id": "Train", "parent": "Travel", "check": "done""#,
    #""id": "Packing", "parent": "Holiday", "color": "green", "folded": true"#, #""id": "Sunscreen", "parent": "Packing""#,
    #""id": "Towels", "parent": "Packing""#,
    #""id": "Budget", "parent": "Holiday", "color": "orange""#,
    #""id": "Getting", "parent": "Holiday", "summary": ["Travel", "Packing"]"#,
    #""id": "Someday", "x": 420, "y": 300"#,
], [
    #"{"type": "mindBoundary", "attrs": {"id": "bb", "topics": ["Budget"], "color": "purple"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Money"}]}]}"#,
    #"{"type": "mindRelation", "attrs": {"id": "r", "from": "Ferry", "to": "Budget"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "costs"}]}]}"#,
])

/// Writing a map out as a PDF, a picture and OPML.
@MainActor
struct MindMapExportTests {
    /// What a page of PDF looks like, drawn on white, to compare two PDFs
    /// by: their bytes differ by the time each was made.
    private func rendered(_ data: Data) throws -> Data {
        let page = try #require(PDFDocument(data: data)?.page(at: 0))
        let box = page.bounds(for: .mediaBox)
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(box.width), pixelsHigh: Int(box.height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext)
        context.setFillColor(.white)
        context.fill(CGRect(origin: .zero, size: box.size))
        page.draw(with: .mediaBox, to: context)
        return try #require(bitmap.tiffRepresentation)
    }

    private func text(ofPDF data: Data) throws -> String {
        try #require(PDFDocument(data: data)?.page(at: 0)?.string)
    }

    @Test func thePDFIsOnePageHoldingTheTitlesAsText() throws {
        let harness = MapHarness(exportMap)
        let bounds = try #require(harness.map.layout.bounds)
        let data = try #require(harness.map.pdfData())
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount == 1)
        let page = try #require(pdf.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(page.width - (bounds.width + 80)) <= 1 && abs(page.height - (bounds.height + 80)) <= 1, "\(page) for \(bounds)")
        let words = try text(ofPDF: data)
        for title in ["Holiday", "Travel", "Ferry", "Train", "Packing", "Budget", "Getting", "Someday", "Money", "costs"] {
            #expect(words.contains(title), "\(title) can be selected and searched: \(words.debugDescription)")
        }
        // With no margin.
        let tightData = try #require(harness.map.pdfData(margin: 0))
        let tight = try #require(PDFDocument(data: tightData)?.page(at: 0)).bounds(for: .mediaBox)
        #expect(abs(tight.width - bounds.width) <= 1)
    }

    @Test func itLeavesOutTheSelectionAndTheFoldDots() throws {
        let harness = MapHarness(exportMap)
        let map = harness.map
        let plainPDF = try rendered(try #require(map.pdfData()))
        let plainPNG = try #require(map.pngData())
        map.select(["Travel", "bb", "r"])
        map.hovered = "Budget"
        let selectedPDF = try rendered(try #require(map.pdfData()))
        let selectedPNG = try #require(map.pngData())
        #expect(plainPDF == selectedPDF, "the outline, the ＋ and the fold dots are the screen's, not the map's")
        #expect(plainPNG == selectedPNG)
        #expect(map.selection == ["Travel", "bb", "r"], "and the selection is as it was afterwards")

        // Where the folded topic's dot is on the screen, the picture shows
        // the paper.
        let dot = try #require(map.layout.toggles["Packing"])
        let bounds = try #require(map.layout.bounds)
        let picture = try #require(NSBitmapImageRep(data: plainPNG))
        let corner = picture.colorAt(x: 2, y: 2)
        let atDot = picture.colorAt(x: Int(2 * (dot.x - bounds.minX + 40)), y: Int(2 * (dot.y - bounds.minY + 40)))
        #expect(corner != nil && corner == atDot, "no dot at \(dot)")
    }

    @Test func aFoldedBranchIsNotInIt() throws {
        let harness = MapHarness(exportMap)
        let words = try text(ofPDF: try #require(harness.map.pdfData()))
        #expect(words.contains("Packing"))
        #expect(!words.contains("Sunscreen") && !words.contains("Towels"), "what is folded away is not shown: \(words.debugDescription)")
    }

    @Test func thePictureIsTwiceTheSizeAndNeverPastTheLimit() throws {
        let harness = MapHarness(exportMap)
        let bounds = try #require(harness.map.layout.bounds).insetBy(dx: -40, dy: -40).integral
        let png = try #require(harness.map.pngData())
        let picture = try #require(NSBitmapImageRep(data: png))
        #expect(picture.pixelsWide == Int(2 * bounds.width) && picture.pixelsHigh == Int(2 * bounds.height),
                "\(picture.pixelsWide) by \(picture.pixelsHigh) for \(bounds)")
        // Something was drawn: the centre is not the paper.
        let frame = harness.frame("Holiday")
        let inCentre = picture.colorAt(x: Int(2 * (frame.minX - bounds.minX + 4)), y: Int(2 * (frame.midY - bounds.minY)))
        #expect(inCentre != picture.colorAt(x: 2, y: 2))

        // A map ten thousand points wide is held to eight thousand pixels.
        let wide = MapHarness(mindMapJSON([#""id": "c""#, #""id": "far", "x": 10000, "y": 0"#]))
        let wideBounds = try #require(wide.map.layout.bounds).insetBy(dx: -40, dy: -40).integral
        #expect(wideBounds.width > 10_000)
        let wideData = try #require(wide.map.pngData())
        let held = try #require(NSBitmapImageRep(data: wideData))
        #expect(held.pixelsWide == 8_000)
        let expected = Int((8_000 * wideBounds.height / wideBounds.width).rounded())
        #expect(abs(held.pixelsHigh - expected) <= 1, "its height in proportion: \(held.pixelsHigh)")

        // The centre alone is a picture too.
        let lone = MapHarness(newMap)
        #expect(lone.map.pngData() != nil && lone.map.pdfData() != nil)
    }

    @Test func theOutlineIsExportedAsTheMap() throws {
        let harness = MapHarness(exportMap)
        let map = harness.map
        let asMap = try #require(map.pngData())
        let asMapPDF = try rendered(try #require(map.pdfData()))
        map.perform(.actualSize)
        for _ in 0..<5 { map.perform(.zoomIn) }
        #expect(map.zoom > 3)
        let atZoom = try #require(map.pngData())
        #expect(atZoom == asMap, "at its true size whatever the zoom")

        map.select(["Travel"])
        map.perform(.showBranchOnly)
        #expect(map.branch == "Travel")
        let branchAlone = try #require(map.pngData())
        #expect(branchAlone == asMap, "the whole map, not the branch shown")

        map.perform(.outline(true))
        map.select(["Ferry"])
        #expect(map.isOutline && map.layout.isOutline)
        let zoom = map.zoom
        let origin = map.scrollView.contentView.bounds.origin
        let outline = try #require(map.pngData())
        let outlinePDF = try rendered(try #require(map.pdfData()))
        #expect(outline == asMap && outlinePDF == asMapPDF, "the outline is written out as the map")
        #expect(map.isOutline && map.layout.isOutline && map.branch == "Travel" && map.selection == ["Ferry"],
                "and the pane is left as it was")
        #expect(map.zoom == zoom && map.scrollView.contentView.bounds.origin == origin)
    }

    @Test func aPictureThePaneHasNotLoadedIsLoadedForTheExport() throws {
        // A centre with a branch `a`, and a topic `p` holding a picture
        // under another branch, shown from the start as `a` alone, as a map
        // whose kept view is a branch comes back: `p`'s picture was never
        // asked for.
        let harness = MapHarness()
        let map = harness.map
        map.host = nil
        let source = "heracles-image://local/view"
        map.load(json: #"{"type": "doc", "content": [{"type": "mindTopic", "attrs": {"id": "c"}}, {"type": "mindTopic", "attrs": {"id": "a", "parent": "c"}}, {"type": "mindTopic", "attrs": {"id": "q", "parent": "c"}}, {"type": "mindTopic", "attrs": {"id": "p", "parent": "q"}, "content": [{"type": "image", "attrs": {"src": "\#(source)", "alt": null, "title": null}}]}]}"#)
        map.restoreViews(isOutline: false, branch: "a")
        let red = ImmediatePictureHost.picture(NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1), size: CGSize(width: 60, height: 40))
        let host = ImmediatePictureHost(red)
        harness.pictureHost = host
        map.host = harness
        let topic = try #require(map.document.topics["p"])
        #expect(map.picture(of: topic) == nil && host.asked.isEmpty, "never asked for")

        let png = try #require(map.pngData())
        #expect(host.asked == [source])
        #expect(map.picture(of: topic) != nil)
        #expect(map.branch == "a", "the pane still shows the branch")
        let whole = map.makeLayout(root: nil, outlineWidth: nil)
        let bounds = try #require(whole.layout.bounds).insetBy(dx: -40, dy: -40).integral
        let frame = try #require(whole.layout.frames["p"])
        let place = try #require(whole.boxes["p"]?.picture).offsetBy(dx: frame.minX, dy: frame.minY)
        #expect(place.size == CGSize(width: 60, height: 40), "measured by the picture: \(place)")
        let picture = try #require(NSBitmapImageRep(data: png))
        let colour = try #require(picture.colorAt(x: Int(2 * (place.midX - bounds.minX)), y: Int(2 * (place.midY - bounds.minY)))?.usingColorSpace(.sRGB))
        #expect(colour.redComponent > 0.9 && colour.greenComponent < 0.3 && colour.blueComponent < 0.1, "red, as the picture is, give or take the move between colour spaces, and not the grey stand-in: \(colour)")
    }

    // Through the window, with what is typed saved first.

    private func withMapInPane(_ work: (Workspace, AppModel, MindMapCoordinator, URL, Note) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let model = try AppModel(store: Store(dataDir: directory.appendingPathComponent("library").path))
        let workspace = Workspace(model: model)
        let coordinator = MindMapCoordinator(model: model)
        coordinator.map.pasteboard = BoardHarness.clipboard()
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        defer { window.close() }
        let noteMade = workspace.createNote(.mindMap)
        let note = try #require(noteMade)
        model.saveDocument(note.id, content: exportMap, origin: "test")
        coordinator.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        workspace.registerMap(coordinator.map, in: workspace.tree.focusedLeafID)
        try work(workspace, model, coordinator, directory, note)
    }

    @Test func aTitleBeingTypedIsInThePDF() throws {
        try withMapInPane { workspace, model, coordinator, directory, note in
            let map = coordinator.map
            map.select(["Budget"])
            map.perform(.editTitle)
            #expect(map.typing == "Budget")
            map.textView.selectAll(nil)
            map.textView.insertText("Spending money", replacementRange: map.textView.selectedRange())
            let out = directory.appendingPathComponent("Holiday.pdf")
            let written = workspace.exportActiveMindMap(as: .pdf, to: out)
            #expect(written)
            let words = try text(ofPDF: try Data(contentsOf: out))
            #expect(words.contains("Spending money"), "\(words.debugDescription)")
            #expect(map.typing == nil, "the typing was ended")
            let stored = try #require(model.document(for: note.id)).content
            #expect(stored.contains("Spending money"), "and saved")

            let png = directory.appendingPathComponent("Holiday.png")
            #expect(workspace.exportActiveMindMap(as: .png, to: png))
            #expect(NSBitmapImageRep(data: try Data(contentsOf: png)) != nil)

            // A file that cannot be written is said so, as other failures are.
            let nowhere = directory.appendingPathComponent("missing").appendingPathComponent("deeper").appendingPathComponent("x.pdf")
            try FileManager.default.createDirectory(at: directory.appendingPathComponent("missing"), withIntermediateDirectories: true)
            try Data().write(to: directory.appendingPathComponent("missing").appendingPathComponent("deeper"))
            #expect(!workspace.exportActiveMindMap(as: .pdf, to: nowhere))
            #expect(model.lastError != nil)

            // A page in the pane is no map.
            let newPage = workspace.createNote(.page)
            _ = try #require(newPage)
            #expect(!workspace.exportActiveMindMap(as: .pdf, to: out))
        }
    }

    @Test func opmlHoldsEveryTopicFoldedOrNot() throws {
        try withMapInPane { workspace, _, coordinator, directory, _ in
            let map = coordinator.map
            map.select(["Ferry"])
            map.perform(.editTitle)
            map.textView.selectAll(nil)
            map.textView.insertText("Night ferry", replacementRange: map.textView.selectedRange())
            let out = directory.appendingPathComponent("Holiday.opml")
            let written = workspace.exportActiveMindMap(as: .opml, to: out)
            #expect(written)
            let opml = try String(contentsOf: out, encoding: .utf8)
            for title in ["Holiday", "Travel", "Night ferry", "Packing", "Sunscreen", "Towels", "Budget"] {
                #expect(opml.contains(#"text="\#(title)""#), "\(title) in \(opml)")
            }

            // Markdown goes the way a page's does, as the page it would make.
            let markdown = directory.appendingPathComponent("Holiday.md")
            #expect(workspace.canExportMarkdown)
            #expect(workspace.exportActiveNote(to: markdown))
            let written2 = try String(contentsOf: markdown, encoding: .utf8)
            #expect(written2.contains("# Travel") && written2.contains("Night ferry") && written2.contains("Sunscreen"), "\(written2)")
        }
    }

    // For looking at: written only when `HERACLES_MAP_SHOTS` names a folder.

    /// About fifteen topics with most of what a topic carries.
    private static let lookedAtMap = mindMapJSON([
        #""id": "Summer trip""#,
        #""id": "Travel", "parent": "Summer trip", "color": "blue""#, #""id": "Ferry", "parent": "Travel", "check": "done""#,
        #""id": "Train", "parent": "Travel", "check": "todo", "markers": ["🚆", "⭐"]"#,
        #""id": "Car hire", "parent": "Travel", "href": "https://example.com""#,
        #""id": "Packing", "parent": "Summer trip", "color": "green", "folded": true"#, #""id": "Sunscreen", "parent": "Packing""#,
        #""id": "Towels", "parent": "Packing""#,
        #""id": "Budget", "parent": "Summer trip", "color": "orange""#, #""id": "Food", "parent": "Budget""#,
        #""id": "Rooms", "parent": "Budget""#,
        #""id": "People", "parent": "Summer trip", "color": "purple""#, #""id": "Ana", "parent": "People""#,
        #""id": "Ben", "parent": "People""#,
        #""id": "Getting there", "parent": "Summer trip", "summary": ["Travel", "Packing"]"#,
        #""id": "Someday: Iceland", "x": 520, "y": 320"#,
    ], [
        #"{"type": "mindBoundary", "attrs": {"id": "bb", "topics": ["Budget"], "color": "purple"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Money"}]}]}"#,
        #"{"type": "mindRelation", "attrs": {"id": "r", "from": "Ferry", "to": "Food"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "buffet on board"}]}]}"#,
    ]).replacingOccurrences(
        of: #"{"type": "text", "text": "Rooms"}]}"#,
        with: #"{"type": "text", "text": "Rooms"}]}, {"type": "mindLabel", "content": [{"type": "text", "text": "booked"}]}, {"type": "mindLabel", "content": [{"type": "text", "text": "€420"}]}, {"type": "mindNote", "content": [{"type": "paragraph", "content": [{"type": "text", "text": "Two nights"}]}]}"#)

    @Test func shotsForLooking() throws {
        guard let folder = ProcessInfo.processInfo.environment["HERACLES_MAP_SHOTS"], !folder.isEmpty else { return }
        let out = URL(fileURLWithPath: folder)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let harness = MapHarness(Self.lookedAtMap)
        let map = harness.map
        map.perform(.outline(true))
        map.select(["Rooms"])
        #expect(map.isOutline)
        try #require(map.pdfData()).write(to: out.appendingPathComponent("map.pdf"))
        try #require(map.pngData()).write(to: out.appendingPathComponent("map.png"))

        // A file of twelve main topics, imported, to see the colours.
        try withMapInPane { workspace, model, _, directory, _ in
            let outlines = (1...12).map { #"<outline text="Topic \#($0)"><outline text="Under \#($0)"/></outline>"# }.joined()
            let file = directory.appendingPathComponent("Twelve.opml")
            try #"<?xml version="1.0"?><opml version="2.0"><head/><body>\#(outlines)</body></opml>"#.write(to: file, atomically: true, encoding: .utf8)
            let note = try #require(workspace.importFiles([file]).first)
            let content = try #require(model.document(for: note.id)).content
            let imported = MapHarness(content)
            try #require(imported.map.pngData()).write(to: out.appendingPathComponent("twelve.png"))
        }
    }
}

/// Answers for a picture at once, as the library does from its image store.
@MainActor
final class ImmediatePictureHost: BlockEditorHost {
    let image: NSImage
    var asked: [String] = []

    init(_ image: NSImage) { self.image = image }

    /// A picture of one colour, held as pixels.
    static func picture(_ colour: NSColor, size: CGSize) -> NSImage {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
        context.setFillColor(colour.cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        return image
    }

    func editorDidChange(_ editor: BlockEditorController) {}
    func editorDidFocus(_ editor: BlockEditorController) {}
    func editor(_ editor: BlockEditorController, openLink href: String) {}
    func editor(_ editor: BlockEditorController, storeImage data: Data, mime: String) -> String? { nil }
    func editor(_ editor: BlockEditorController, loadImage source: String, completion: @escaping @MainActor (NSImage?) -> Void) {
        asked.append(source)
        completion(image)
    }
    func editor(_ editor: BlockEditorController, documentFromHTML html: String) -> String? { nil }
    func editor(_ editor: BlockEditorController, copyLinkToBlock id: String) {}
    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {}
}
