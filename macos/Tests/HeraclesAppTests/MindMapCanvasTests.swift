import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// A mind map's canvas in a window nobody sees, 900 by 700, with the test
/// standing in for the app around it. Built as `BoardHarness` is.
@MainActor
final class MapHarness: MindMapHost {
    let map: MindMapController
    let window: NSWindow
    var changes = 0
    var focuses = 0
    var titles: [String: String] = ["note-1": "Trip plan"]
    var editorHost: BlockEditorHost? { pictureHost ?? pictures }
    let pictures = TestHost()
    /// Answers for pictures in place of `pictures`, when a test gives one.
    var pictureHost: BlockEditorHost?

    init(_ json: String? = nil, width: CGFloat = 900, height: CGFloat = 700) {
        _ = NSApplication.shared
        var made = 0
        map = MindMapController(ids: {
            made += 1
            return "n\(made)"
        })
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        map.host = self
        // Never the system's clipboard, whatever a test goes on to ask.
        map.pasteboard = BoardHarness.clipboard()
        if let json { map.load(json: json) }
    }

    func mindMapDidChange(_ map: MindMapController) { changes += 1 }
    func mindMapDidFocus(_ map: MindMapController) { focuses += 1 }

    /// How many times the map asked every other view of it to hand over.
    var handOvers = 0
    /// What the app does when it is asked: a test puts here what another
    /// view's hand-over would bring, such as its map read in.
    var whenAskedToHandOver: (() -> Void)?
    func mindMapWillBeUsed(_ map: MindMapController) {
        handOvers += 1
        whenAskedToHandOver?()
    }

    /// Each first title of the centre the host was told of.
    var centreTitles: [String] = []
    func mindMap(_ map: MindMapController, centreWasFirstTitled title: String) { centreTitles.append(title) }

    func mindMap(_ map: MindMapController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)? {
        titles[noteID].map { ($0, nil, "doc.text") }
    }

    /// Each link the map asked to have opened, and whether beside it.
    var opened: [(href: String, beside: Bool)] = []
    func mindMap(_ map: MindMapController, open href: String, beside: Bool) { opened.append((href, beside)) }

    /// What can be seen of the map, in the canvas's own coordinates.
    var visible: CGRect { map.canvas.visibleRect }

    func frame(_ id: String) -> CGRect { map.layout.frames[id] ?? .null }
}

/// Keeps every picture asked for, for the test to answer when it likes.
@MainActor
final class PictureHost: BlockEditorHost {
    var asked: [String] = []
    var waiting: [@MainActor (NSImage?) -> Void] = []

    func editorDidChange(_ editor: BlockEditorController) {}
    func editorDidFocus(_ editor: BlockEditorController) {}
    func editor(_ editor: BlockEditorController, openLink href: String) {}
    func editor(_ editor: BlockEditorController, storeImage data: Data, mime: String) -> String? { nil }
    func editor(_ editor: BlockEditorController, loadImage source: String, completion: @escaping @MainActor (NSImage?) -> Void) {
        asked.append(source)
        waiting.append(completion)
    }
    func editor(_ editor: BlockEditorController, documentFromHTML html: String) -> String? { nil }
    func editor(_ editor: BlockEditorController, copyLinkToBlock id: String) {}
    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {}
}

/// A centre `c` with one child `p` that has a picture.
let pictureMap = #"{"type": "doc", "content": [{"type": "mindTopic", "attrs": {"id": "c"}}, {"type": "mindTopic", "attrs": {"id": "p", "parent": "c"}, "content": [{"type": "image", "attrs": {"src": "heracles-image://local/view", "alt": null, "title": null}}]}]}"#

/// A document of topics, each given as its attributes, and other nodes after.
func mindMapJSON(_ topics: [String], _ others: [String] = [], look: MapLookName? = nil) -> String {
    var nodes = topics.map { attrs -> String in
        // A topic's title is its id, the value after the first key.
        let id = attrs.split(separator: "\"").dropFirst(2).first.map(String.init) ?? "?"
        return #"{"type": "mindTopic", "attrs": {\#(attrs)}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "\#(id)"}]}]}"#
    } + others
    if let look { nodes.insert(#"{"type": "mindMap", "attrs": {"theme": "\#(look.rawValue)"}}"#, at: 0) }
    return #"{"type": "doc", "content": ["# + nodes.joined(separator: ",") + "]}"
}

/// A centre `c` with three main topics, the first with two of its own and
/// the last folded over one, a summary of the first two, a boundary round
/// the second, a relationship, and a floating topic.
func tripMap(structure: MapStructure = .map, look: MapLookName? = nil) -> String {
    mindMapJSON([
        #""id": "c", "structure": "\#(structure.rawValue)""#,
        #""id": "a", "parent": "c", "color": "blue""#, #""id": "a1", "parent": "a""#, #""id": "a2", "parent": "a", "check": "done""#,
        #""id": "b", "parent": "c", "color": "green""#,
        #""id": "d", "parent": "c", "color": "orange", "folded": true"#, #""id": "d1", "parent": "d""#,
        #""id": "s", "parent": "c", "summary": ["a", "b"]"#,
        #""id": "f", "x": 300, "y": 260"#,
    ], [
        #"{"type": "mindBoundary", "attrs": {"id": "bb", "topics": ["b"], "color": "purple"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Later"}]}]}"#,
        #"{"type": "mindRelation", "attrs": {"id": "r", "from": "a1", "to": "b"}, "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "then"}]}]}"#,
    ], look: look)
}

@MainActor
struct MindMapCanvasTests {
    @Test func aLoadedMapHasAFrameForEveryTopicThatShows() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        #expect(Set(map.layout.frames.keys) == ["c", "a", "a1", "a2", "b", "d", "s", "f"], "d1 is folded away")
        for id in map.layout.frames.keys {
            let box = try #require(map.box(of: id), "\(id)")
            #expect(box.size == harness.frame(id).size, "\(id)")
        }
        #expect(map.box(of: "d1") == nil)
        #expect(map.layout.boundaries["bb"] != nil && map.layout.braces["s"] != nil)
        // The canvas has room for all of it.
        let bounds = try #require(map.layout.bounds)
        #expect(map.canvas.frame.width >= bounds.width && map.canvas.bounds.contains(bounds))
        #expect(map.canvas.isFlipped && map.canvas.acceptsFirstResponder)
        #expect(map.canvas.hitTest(map.canvas.convert(CGPoint(x: harness.frame("a").midX, y: harness.frame("a").midY), to: map.canvas.superview)) === map.canvas)
    }

    @Test func aNewMapOpensWithItsCentreInTheMiddleAtTrueSize() throws {
        var made = 0
        let fresh = MindMapDocument(newID: {
            made += 1
            return "new\(made)"
        })
        let harness = MapHarness(fresh.json)
        #expect(harness.map.zoom == 1)
        let centre = harness.frame(harness.map.document.rootID)
        #expect(!centre.isNull)
        #expect(abs(harness.visible.midX - centre.midX) < 2 && abs(harness.visible.midY - centre.midY) < 2)
    }

    @Test func anOldOneOpensFittedAndNoCloserThanTrueSize() throws {
        // A small map is shown at its true size.
        let small = MapHarness(tripMap())
        #expect(small.map.zoom == 1)
        let smallBounds = try #require(small.map.layout.bounds)
        #expect(small.visible.contains(smallBounds))
        // A big one is fitted to the pane.
        let topics = [#""id": "c""#] + (1...60).map { #""id": "main\#($0)", "parent": "c""# }
        let big = MapHarness(mindMapJSON(topics))
        #expect(big.map.zoom < 1)
        let bounds = try #require(big.map.layout.bounds)
        #expect(big.visible.insetBy(dx: -1, dy: -1).contains(bounds))
    }

    @Test func aChangeIsAStepAndUndoPutsTheMapBack() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let before = map.document
        let beforeLayout = map.layout
        var added: String?
        map.change { added = $0.addChild(of: "b", newID: map.newID) }
        let id = try #require(added)
        #expect(map.canUndo && !map.canRedo)
        #expect(harness.changes == 1)
        #expect(map.layout.frames[id] != nil && map.box(of: id) != nil, "laid out again")
        map.undo()
        #expect(map.document == before)
        #expect(map.layout == beforeLayout)
        #expect(map.box(of: id) == nil)
        #expect(map.canRedo && !map.canUndo)
        map.redo()
        #expect(map.document.topics[id] != nil && map.layout.frames[id] != nil)

        // A step begun and added to is one step.
        map.beginStep()
        map.changeWithinStep { $0.update(["a"]) { $0.color = .red } }
        map.changeWithinStep { $0.update(["a"]) { $0.color = .pink } }
        map.undo()
        #expect(map.document.topics["a"]?.color == .blue)
        // And one that came to nothing is forgotten.
        map.beginStep()
        map.forgetStep()
        map.undo()
        #expect(map.document == before)
    }

    @Test func aChangeThatChangesNothingIsNoStep() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let measured = map.measurer.measured
        map.change { _ in }
        map.change { $0.update(["a"]) { $0.color = .blue } }
        #expect(!map.canUndo)
        #expect(harness.changes == 0)
        // Changing one topic measures only that one again.
        map.change { $0.setTitle("a1", MindMapDocument.inline("Ferry 07:40")) }
        #expect(map.measurer.measured == measured + 1)
    }

    @Test func aRefreshDropsTheStepsAndKeepsTheSelectionThatIsStillThere() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["a", "b", "r", "bb", "nothing"])
        #expect(map.selection == ["a", "b", "r", "bb"], "only what the map holds")
        map.change { $0.update(["a"]) { $0.color = .red } }
        #expect(map.canUndo)

        var elsewhere = try #require(MindMapDocument(json: map.json))
        elsewhere.remove(["b"])
        let refreshed = map.refresh(json: elsewhere.json)
        #expect(refreshed)
        #expect(!map.canUndo && !map.canRedo)
        #expect(map.selection == ["a", "c"], "b went: its nearest ancestor that shows is selected in its place, and its boundary and the relationship to it are not")
        #expect(map.layout.frames["b"] == nil)
        let readNotAMap = map.refresh(json: "not a map")
        #expect(!readNotAMap)
        #expect(map.document == elsewhere)
    }

    @Test func everyDoorThatChangesTheMapHasTheOtherViewsHandOverFirst() throws {
        let harness = MapHarness(tripMap())
        defer { harness.window.close() }
        let map = harness.map
        // The map as it was each time it asked the other views to hand over.
        var asked: [MindMapDocument] = []
        harness.whenAskedToHandOver = { asked.append(map.document) }
        func door(_ name: String, _ go: () -> Void) {
            asked = []
            let before = map.document
            go()
            #expect(map.document != before, "\(name) changes the map")
            #expect(asked.first == before, "\(name) asks before it changes the map")
        }
        door("change") { map.change { $0.update(["a"]) { $0.color = .red } } }
        door("changeQuietly") { map.changeQuietly { $0.update(["a"]) { $0.color = .teal } } }
        door("changeWithoutStep") { map.changeWithoutStep { $0.update(["a"]) { $0.color = .pink } } }
        asked = []
        map.beginStep()
        #expect(asked.count == 1, "beginStep asks")
        door("changeWithinStep") { map.changeWithinStep { $0.update(["b"]) { $0.color = .red } } }
        door("revertStep") { map.revertStep() }
        door("undo") { map.undo() }
        door("redo") { map.redo() }
    }

    @Test func aSignsImageIsMadeOnceAndKeptUntilTheAppearanceChanges() throws {
        let harness = MapHarness(treeMap)
        defer { harness.window.close() }
        let map = harness.map
        // Two main topics with a note, and one with a link.
        map.change { document in
            document.update(["b", "d"]) { $0.note = noteBlocks("Ring first") }
            document.update(["a"]) { $0.href = "https://example.com" }
        }
        #expect(map.box(of: "b")?.noteSign != nil && map.box(of: "d")?.noteSign != nil && map.box(of: "a")?.linkSign != nil)
        func draw() throws {
            let view = map.scrollView
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        try draw()
        let made = map.signImages.made
        #expect(made == 2 && map.signImages.count == 2, "one for the note's sign, which two topics show, and one for the link's")
        try draw()
        try draw()
        #expect(map.signImages.made == made, "drawn again, none is made again")
        // Written out, a sign is a picture made for that, in the light for
        // a PDF: its own, and kept too.
        let written = try #require(map.pdfData())
        #expect(!written.isEmpty && map.signImages.made == made + 2)
        _ = map.pdfData()
        #expect(map.signImages.made == made + 2)
        // The appearance changes: they were made in the colours of the one
        // that is going, and are made again.
        let isDark = map.canvas.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        harness.window.appearance = NSAppearance(named: isDark ? .aqua : .darkAqua)
        #expect(map.signImages.count == 0, "emptied")
        try draw()
        #expect(map.signImages.count == 2 && map.signImages.made == made + 4)
    }

    @Test func everyLookAndShapeIsDrawn() throws {
        let harness = MapHarness()
        let map = harness.map
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            harness.window.appearance = NSAppearance(named: appearance)
            for look in MapLookName.allCases {
                for structure in MapStructure.allCases {
                    let loaded = map.load(json: tripMap(structure: structure, look: look))
                    #expect(loaded)
                    let centre = harness.frame("c")
                    let rep = try #require(map.canvas.bitmapImageRepForCachingDisplay(in: centre))
                    map.canvas.cacheDisplay(in: centre, to: rep)
                    var colours = Set<String>()
                    for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                            guard let colour = rep.colorAt(x: x, y: y) else { continue }
                            colours.insert(String(format: "%.2f %.2f %.2f", colour.redComponent, colour.greenComponent, colour.blueComponent))
                        }
                    }
                    #expect(colours.count > 1, "\(appearance.rawValue) \(look) \(structure)")
                }
            }
        }
    }

    @Test func inInkATickedCheckboxHasNoColour() throws {
        let harness = MapHarness()
        let map = harness.map
        /// How far from grey the ticked box of `a2` is drawn, beside its
        /// tick: the largest gap between two of its colour's parts.
        func colourfulness(outline: Bool) throws -> CGFloat {
            map.setOutline(outline)
            let box = try #require(map.box(of: "a2")?.checkbox)
            let frame = harness.frame("a2")
            let rect = box.offsetBy(dx: frame.minX, dy: frame.minY)
            let rep = try #require(map.canvas.bitmapImageRepForCachingDisplay(in: rect))
            map.canvas.cacheDisplay(in: rect, to: rep)
            let scale = CGFloat(rep.pixelsWide) / rect.width
            // Below the tick, in the middle: the fill alone.
            let colour = try #require(rep.colorAt(x: Int(rect.width * 0.5 * scale), y: Int(rect.height * 0.85 * scale))?
                .usingColorSpace(.sRGB))
            let parts = [colour.redComponent, colour.greenComponent, colour.blueComponent]
            return (parts.max() ?? 0) - (parts.min() ?? 0)
        }
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            harness.window.appearance = NSAppearance(named: appearance)
            let loaded = map.load(json: tripMap(look: .classic))
            #expect(loaded)
            let classic = try colourfulness(outline: false)
            #expect(classic > 0.3, "\(appearance.rawValue): the accent colour in Classic")
            let loadedInk = map.load(json: tripMap(look: .ink))
            #expect(loadedInk)
            let ink = try colourfulness(outline: false)
            #expect(ink < 0.05, "\(appearance.rawValue): grey in Ink")
            let inkOutline = try colourfulness(outline: true)
            #expect(inkOutline < 0.05, "\(appearance.rawValue): and in its outline")
        }
    }

    /// Not a check: pictures of every look and of some shapes, in light and
    /// dark, for a person to look at, written only when
    /// `HERACLES_MAP_PICTURES` names a folder.
    @Test func picturesAreWrittenWhenAskedFor() throws {
        guard let folder = ProcessInfo.processInfo.environment["HERACLES_MAP_PICTURES"] else { return }
        let harness = MapHarness()
        let map = harness.map
        let note = [JSONValue(text: #"{"type":"paragraph","content":[{"type":"text","text":"Ring first"}]}"#)!]
        var shots: [(MapLookName, MapStructure)] = MapLookName.allCases.map { ($0, .map) }
        shots += [(.classic, .org), (.classic, .fishbone), (.boxes, .org), (.soft, .timeline), (.classic, .tree), (.bold, .left)]
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            harness.window.appearance = NSAppearance(named: appearance)
            for (look, structure) in shots {
                let loaded = map.load(json: tripMap(structure: structure, look: look))
                #expect(loaded)
                map.change {
                    $0.setTitle("c", MindMapDocument.inline("Trip to the coast"))
                    $0.setTitle("a1", MindMapDocument.inline("Ferry 07:40, and a title long enough to wrap onto a second line here"))
                    $0.update(["a2"]) {
                        $0.markers = ["🥾"]
                        $0.labels = ["Saturday", "Coast"]
                        $0.note = note
                        $0.href = "https://example.com"
                    }
                    $0.update(["b"]) { $0.title = []; $0.href = "heracles://note/note-1" }
                    $0.update(["d"]) { $0.color = .yellow }
                    _ = $0.addChild(of: "b", newID: map.newID)
                }
                map.select(["a2"])
                map.hovered = "a"
                let bounds = try #require(map.layout.bounds).insetBy(dx: -40, dy: -40).integral
                let rep = try #require(map.canvas.bitmapImageRepForCachingDisplay(in: bounds))
                map.canvas.cacheDisplay(in: bounds, to: rep)
                let name = "\(look.rawValue)-\(structure.rawValue)-\(appearance == .aqua ? "light" : "dark").png"
                try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
            }
        }
    }

    @Test func aPictureAskedForBeforeThereIsAHostIsAskedForAgainOnceThereIsOne() {
        let harness = MapHarness()
        let pictures = PictureHost()
        harness.pictureHost = pictures
        let map = harness.map
        map.host = nil
        let loaded = map.load(json: pictureMap)
        #expect(loaded)
        map.relayout()
        #expect(pictures.asked.isEmpty, "nobody to ask")
        map.host = harness
        #expect(pictures.asked == ["heracles-image://local/view"], "asked as soon as there is a host")
        map.relayout()
        #expect(pictures.asked.count == 1, "and only once")
    }

    @Test func aPictureThatArrivesIsMeasuredAndTheMapLaidOutAgain() throws {
        let harness = MapHarness()
        let pictures = PictureHost()
        harness.pictureHost = pictures
        let map = harness.map
        let loaded = map.load(json: pictureMap)
        #expect(loaded)
        let before = try #require(map.box(of: "p")?.picture)
        #expect(before.size == CGSize(width: 120, height: 90), "the stand-in")
        let measured = map.measurer.measured
        let answer = try #require(pictures.waiting.first)
        answer(NSImage(size: NSSize(width: 400, height: 200)))
        let after = try #require(map.box(of: "p")?.picture)
        #expect(after.size == CGSize(width: 240, height: 120))
        #expect(map.measurer.measured == measured + 1, "that topic alone measured again")
        #expect(map.layout.frames["p"]?.size == map.box(of: "p")?.size, "and laid out with it")
        let topic = try #require(map.document.topics["p"])
        #expect(map.picture(of: topic) != nil)
    }

    @Test func textOnASolidFillIsDarkOnALightColourAndLightOnADarkOne() throws {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            let appearance = try #require(NSAppearance(named: name))
            #expect(MindMapCanvasView.textColor(on: .systemYellow, in: appearance) == .black, "\(name.rawValue)")
            #expect(MindMapCanvasView.textColor(on: .systemPurple, in: appearance) == .white, "\(name.rawValue)")
            #expect(MindMapCanvasView.textColor(on: .controlAccentColor, in: appearance) == .white, "\(name.rawValue)")
        }
    }

    @Test func theMeasurerForgetsBoxesNoLongerInTheMap() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        let topics = map.layout.frames.count
        var typed = ""
        for letter in "Ferry at twenty" {
            typed.append(letter)
            let title = typed
            map.change { $0.setTitle("a1", MindMapDocument.inline(title)) }
        }
        #expect(map.measurer.remembered <= topics + 1, "\(map.measurer.remembered) for \(topics) topics")
    }

    @Test func aStepForgottenThatWasNeverBegunLeavesTheStepsBefore() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.change { $0.update(["a"]) { $0.color = .red } }
        map.forgetStep()
        #expect(map.canUndo, "the real step is still there")
        map.isEditable = false
        map.beginStep()
        map.forgetStep()
        map.isEditable = true
        #expect(map.canUndo, "a step begun on a map that cannot change kept nothing, and forgets nothing")
        map.undo()
        #expect(map.document.topics["a"]?.color == .blue)
    }

    @Test func smallTextIsDrawnAsABar() {
        #expect(MindMapCanvasView.drawsAsBar(fontSize: 13, zoom: 0.2))
        #expect(MindMapCanvasView.drawsAsBar(fontSize: 15, zoom: 0.2))
        #expect(!MindMapCanvasView.drawsAsBar(fontSize: 20, zoom: 0.2), "the centre's 20 points are 4 on the screen")
        for size: CGFloat in [11, 13, 14, 15, 20] {
            #expect(!MindMapCanvasView.drawsAsBar(fontSize: size, zoom: 1))
        }
    }

    @Test func aTrashedMapChangesNothing() {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.isEditable = false
        let before = map.document
        map.change { $0.remove(["a"]) }
        map.beginStep()
        map.changeWithinStep { $0.remove(["b"]) }
        #expect(map.document == before)
        #expect(harness.changes == 0)
        #expect(map.layout.frames["a"] != nil)
    }
}
