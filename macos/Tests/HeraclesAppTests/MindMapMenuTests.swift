import AppKit
import Foundation
import Testing

@testable import HeraclesApp

/// Every panel a map showed, kept in place of a popover.
@MainActor
final class MapPanels {
    var all: [NSViewController] = []
    var anchors: [NSRect] = []
    var last: NSViewController? { all.last }
    var picker: EmojiPickerController? { last as? EmojiPickerController }
}

/// Stores pictures in a dictionary, and gives them back when asked.
@MainActor
final class StoringPictureHost: BlockEditorHost {
    var stored: [String: Data] = [:]
    var mimes: [String: String] = [:]

    func editorDidChange(_ editor: BlockEditorController) {}
    func editorDidFocus(_ editor: BlockEditorController) {}
    func editor(_ editor: BlockEditorController, openLink href: String) {}
    func editor(_ editor: BlockEditorController, storeImage data: Data, mime: String) -> String? {
        let source = "heracles-image://local/picture\(stored.count + 1)"
        stored[source] = data
        mimes[source] = mime
        return source
    }
    func editor(_ editor: BlockEditorController, loadImage source: String, completion: @escaping @MainActor (NSImage?) -> Void) {
        completion(stored[source].flatMap(NSImage.init(data:)))
    }
    func editor(_ editor: BlockEditorController, documentFromHTML html: String) -> String? { nil }
    func editor(_ editor: BlockEditorController, copyLinkToBlock id: String) {}
    func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?) {}
}

extension MapHarness {
    /// Panels are kept for the test, and what is chosen in them is not for
    /// anyone's preferences.
    func keepPanels() -> MapPanels {
        let panels = MapPanels()
        map.showPanel = { controller, anchor, _ in
            panels.all.append(controller)
            panels.anchors.append(anchor)
        }
        map.emojiMemory = EmojiMemory(defaults: nil)
        map.emojiCatalog = EmojiCatalog(draws: { _ in true })
        return panels
    }

    /// The titles the open menu lists.
    var menuTitles: [String] { map.menuItems?.map(\.title) ?? [] }

    /// A picture of a given size, as a PNG file holds it.
    static func png(width: Int, height: Int) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2)).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}

@MainActor
struct MindMapMenuTests {
    private var returnKey: Selector { #selector(NSResponder.insertNewline(_:)) }
    private var tabKey: Selector { #selector(NSResponder.insertTab(_:)) }
    private var escapeKey: Selector { #selector(NSResponder.cancelOperation(_:)) }
    private var downKey: Selector { #selector(NSResponder.moveDown(_:)) }
    private var upKey: Selector { #selector(NSResponder.moveUp(_:)) }
    private var deleteKey: Selector { #selector(NSResponder.deleteBackward(_:)) }

    /// A map with the caret at the end of the title of `id`.
    private func typing(in id: String, _ json: String = treeMap) -> MapHarness {
        let harness = MapHarness(json)
        harness.map.select([id])
        harness.key(36, "\r", .command)
        return harness
    }

    // MARK: The menu in a title

    @Test func aSlashAtTheStartOrAfterASpaceOpensTheMenu() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /")
        #expect(map.menuItems != nil)
        #expect(harness.menuTitles.first == "Checkbox")
        #expect(map.menuView.superview === map.floatingView && !map.menuView.isHidden)
        // Under the topic, in the layer that is not magnified.
        let topic = map.canvas.convert(harness.frame("b"), to: map.floatingView)
        #expect(map.menuView.frame.minY >= topic.maxY || map.menuView.frame.maxY <= topic.minY)
        harness.press(escapeKey)
        #expect(map.menuItems == nil && map.menuView.isHidden)

        // At the start of a topic just made.
        map.endTyping()
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.type("/")
        #expect(map.menuItems != nil)
        #expect(harness.title(made) == "/")
        // After a line break.
        harness.press(escapeKey)
        harness.press(#selector(NSResponder.insertLineBreak(_:)))
        harness.type("/")
        #expect(map.menuItems != nil)
    }

    @Test func aSlashInsideAWordIsASlash() throws {
        let harness = typing(in: "b")
        harness.type("/")
        #expect(harness.map.menuItems == nil)
        #expect(harness.title("b") == "b/")
        harness.type("ch")
        #expect(harness.map.menuItems == nil)
        // Not on a relationship's words either: what the menu gives is a topic's.
        let relation = typing(in: "r", tripMap())
        #expect(relation.map.typing == "r")
        relation.type(" /")
        #expect(relation.map.menuItems == nil)
    }

    @Test func typingNarrowsIt() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /ch")
        #expect(harness.menuTitles.first == "Checkbox")
        harness.press(deleteKey)
        harness.press(deleteKey)
        #expect(harness.menuTitles.count > 20, "the slash alone lists everything that can be done")
        harness.type("tag")
        #expect(harness.menuTitles.first == "Label…")
        harness.press(deleteKey)
        harness.press(deleteKey)
        harness.press(deleteKey)
        harness.type("zzz")
        #expect(map.menuItems == [])
        #expect(map.menuView.shownInsteadOfRows == "Nothing by that name")
        // A space closes it, and the slash stays a slash.
        harness.type(" ")
        #expect(map.menuItems == nil)
        #expect(harness.title("b") == "b /zzz ")
        // So does the caret leaving the run.
        harness.type("/co")
        #expect(map.menuItems != nil)
        harness.typingIn?.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(map.menuItems == nil)
        // And a run past 24 characters.
        harness.typingIn?.setSelectedRange(NSRange(location: harness.title("b").count, length: 0))
        harness.type(" /")
        harness.type(String(repeating: "x", count: 24))
        #expect(map.menuItems != nil)
        harness.type("x")
        #expect(map.menuItems == nil)
    }

    @Test func theMatchesAreInTheEditorsOrder() {
        let titles = { (query: String) in MapMenuItem.matching(query, among: MapMenuItem.all).map(\.title) }
        #expect(MapMenuItem.matching("", among: MapMenuItem.all) == MapMenuItem.all)
        // Titles that begin with it, then titles that hold it, then other names.
        #expect(titles("li").prefix(2) == ["Link…", "List"])
        #expect(titles("link") == ["Link…", "Relationship"])
        #expect(titles("map") == ["Mind Map", "Same as the Map"])
        #expect(titles("colour").count == 10 && titles("color").first == "Grey")
        #expect(titles("tree") == ["Tree to the Right", "Tree to the Left"])
        #expect(MapMenuItem.all.prefix(9).map(\.title) == [
            "Checkbox", "Marker…", "Label…", "Link…", "Picture…", "Note", "Relationship", "Boundary", "Summary",
        ])
    }

    @Test func theArrowsMoveAndReturnOrTabChoose() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /")
        harness.press(downKey)
        #expect(map.menuView.selected == 1)
        harness.press(upKey)
        harness.press(upKey)
        #expect(map.menuView.selected == (map.menuItems?.count ?? 0) - 1, "round to the last")
        harness.press(downKey)
        harness.press(downKey)
        // Tab chooses as Return does: the second, Marker….
        let panels = harness.keepPanels()
        harness.press(tabKey)
        #expect(map.menuItems == nil)
        #expect(panels.picker != nil)
        #expect(harness.title("b") == "b", "the space typed to open the menu goes with it")
        #expect(harness.children("b").isEmpty, "Tab chose, and made no child")
    }

    @Test func choosingTakesTheSlashOutOfTheTitle() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /ch")
        harness.press(returnKey)
        #expect(map.menuItems == nil)
        // The run was at the end, and takes the space before its slash.
        #expect(harness.title("b") == "b")
        #expect(map.document.topics["b"]?.check == .todo)
        // The caret stays where it was, in the title.
        #expect(map.typing == "b" && harness.typingIn != nil)
        #expect(harness.typingIn?.selectedRange() == NSRange(location: 1, length: 0))
        #expect(harness.children("b").isEmpty, "Return chose, and made no sibling")
        harness.press(escapeKey)
        // The checkbox is one step.
        map.undo()
        #expect(map.document.topics["b"]?.check == nil)
        #expect(harness.title("b") == "b")
        #expect(!map.canUndo)

        // A run in the middle of a title keeps the space before it.
        harness.key(36, "\r", .command)
        harness.typingIn?.setSelectedRange(NSRange(location: 0, length: 0))
        harness.type("x /pur")
        harness.press(returnKey)
        #expect(harness.title("b") == "x b")
        #expect(map.document.topics["b"]?.color == .purple)
    }

    @Test func choosingAColourOrAShapeLeavesTheCaretAndARelationshipEndsTheTyping() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /pur")
        harness.press(returnKey)
        #expect(map.document.topics["b"]?.color == .purple)
        #expect(map.typing == "b" && harness.title("b") == "b")
        harness.type(" /org")
        harness.press(returnKey)
        #expect(map.document.topics["b"]?.structure == .org)
        #expect(map.typing == "b")
        harness.type(" /rel")
        harness.press(returnKey)
        #expect(map.typing == nil)
        #expect(map.isDrawingRelationship)
        #expect(harness.title("b") == "b")
    }

    @Test func escapeClosesItAndKeepsWhatWasTyped() throws {
        let harness = typing(in: "b")
        let map = harness.map
        harness.type(" /ch")
        harness.press(escapeKey)
        #expect(map.menuItems == nil)
        #expect(map.typing == "b")
        #expect(harness.title("b") == "b /ch")
        #expect(map.document.topics["b"]?.check == nil)
        harness.press(escapeKey)
        #expect(map.typing == nil)
        #expect(harness.title("b") == "b /ch")
    }

    @Test func returnWithNothingMatchingIsTheTitles() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(48, "\t")
        harness.type("/zzz")
        #expect(map.menuItems == [])
        harness.press(returnKey)
        #expect(map.menuItems == nil)
        let children = harness.children("b")
        #expect(children.map(harness.title) == ["/zzz", ""], "Return ended the title and began the next")
        #expect(map.typing == children[1])
    }

    // MARK: The menu with no caret

    @Test func aSlashWithNoCaretOpensTheMenuForWhatIsSelected() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let used = harness.key(44, "/")
        #expect(!used, "with nothing selected it does nothing")
        #expect(map.menuItems == nil)

        map.select(["b"])
        let used2 = harness.key(44, "/")
        #expect(used2)
        #expect(map.typing == nil && map.menuItems != nil)
        #expect(!map.menuView.isHidden && map.menuView.superview === map.floatingView)
        let topic = map.canvas.convert(harness.frame("b"), to: map.floatingView)
        #expect(map.menuView.frame.minY >= topic.maxY || map.menuView.frame.maxY <= topic.minY)
        // Letters narrow it, shown nowhere but in what it lists.
        harness.key(8, "c")
        harness.key(4, "h")
        #expect(harness.menuTitles.first == "Checkbox")
        #expect(harness.title("b") == "b")
        harness.key(51, "\u{7F}")
        #expect(map.menuItems != nil)
        // The arrows are the menu's, and the selection stays.
        harness.key(125, "")
        #expect(map.menuView.selected == 1 && map.selection == ["b"])
        harness.key(126, "")
        harness.key(36, "\r")
        #expect(map.menuItems == nil)
        #expect(map.document.topics["b"]?.check == .todo)
        #expect(map.typing == nil && harness.children("b").isEmpty)

        // Backspace on an empty query closes it, Escape closes it, a click closes it.
        harness.key(44, "/")
        harness.key(51, "\u{7F}")
        #expect(map.menuItems == nil)
        harness.key(44, "/")
        harness.key(53, "\u{1B}")
        #expect(map.menuItems == nil && map.selection == ["b"])
        harness.key(44, "/")
        map.pointerDown(at: harness.middle("d"), modifiers: [], clicks: 1)
        map.pointerUp(at: harness.middle("d"), modifiers: [])
        #expect(map.menuItems == nil)

        // What cannot be done to the centre is not listed.
        map.select(["c"])
        harness.key(44, "/")
        let titles = harness.menuTitles
        #expect(titles.contains("Checkbox") && titles.contains("Relationship") && titles.contains("Note"))
        #expect(!titles.contains("Summary") && !titles.contains("Boundary") && !titles.contains("Same as the Map"))
        harness.key(53, "\u{1B}")
        // Several topics: no link, no picture, no shape.
        map.select(["a", "b"])
        harness.key(44, "/")
        #expect(harness.menuTitles.contains("Boundary") && harness.menuTitles.contains("Checkbox"))
        #expect(!harness.menuTitles.contains("Link…") && !harness.menuTitles.contains("Picture…") && !harness.menuTitles.contains("Org Chart"))
    }

    // MARK: What a topic carries

    @Test func aCheckboxIsGivenToAllSelectedAndTakenFromAllWhenAllHaveOne() throws {
        let harness = MapHarness(tripMap())
        let map = harness.map
        map.select(["a1", "b"])
        #expect(map.canPerform(.checkbox))
        map.perform(.checkbox)
        #expect(map.document.topics["a1"]?.check == .todo && map.document.topics["b"]?.check == .todo)
        map.undo()
        #expect(map.document.topics["a1"]?.check == nil && map.document.topics["b"]?.check == nil, "one step")
        // One has one already, ticked: the other is given one, and that one stays.
        map.select(["a2", "b"])
        map.perform(.checkbox)
        #expect(map.document.topics["a2"]?.check == .done && map.document.topics["b"]?.check == .todo)
        // Every one has one: taken from all.
        map.perform(.checkbox)
        #expect(map.document.topics["a2"]?.check == nil && map.document.topics["b"]?.check == nil)
        map.undo()
        #expect(map.document.topics["a2"]?.check == .done && map.document.topics["b"]?.check == .todo)
        map.select([])
        #expect(!map.canPerform(.checkbox))
    }

    @Test func aMarkerIsAddedAndAClickOnItReplacesOrRemovesIt() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let panels = harness.keepPanels()
        map.select(["a1", "b"])
        map.perform(.marker)
        let picker = try #require(panels.picker)
        #expect(picker.purpose == .text)
        picker.choose("🚩")
        #expect(map.document.topics["a1"]?.markers == ["🚩"] && map.document.topics["b"]?.markers == ["🚩"])
        map.undo()
        #expect(map.document.topics["a1"]?.markers == [] && map.document.topics["b"]?.markers == [], "one step")
        map.redo()
        map.select(["b"])
        map.perform(.marker)
        try #require(panels.picker).choose("⭐")
        #expect(map.document.topics["b"]?.markers == ["🚩", "⭐"])

        // A click on the second marker shows the picker for it, which can remove.
        let star = try #require(map.box(of: "b")?.markers.last)
        let frame = harness.frame("b")
        let point = CGPoint(x: frame.minX + star.midX, y: frame.minY + star.midY)
        map.select(["d"])
        let shown = panels.all.count
        // On a topic not selected alone, a click on a marker is a click on its topic.
        harness.click(point)
        #expect(map.selection == ["b"])
        #expect(panels.all.count == shown)
        harness.click(point, .shift)
        #expect(map.selection.isEmpty && panels.all.count == shown)
        harness.click(harness.middle("b"))
        harness.click(point, .command)
        harness.click(point, clicks: 2)
        #expect(panels.all.count == shown, "only a plain single click")
        map.endTyping()
        map.select(["b"])
        harness.click(point)
        #expect(map.selection == ["b"])
        #expect(panels.all.count == shown + 1)
        let replacing = try #require(panels.picker)
        #expect(panels.anchors.last == star.offsetBy(dx: frame.minX, dy: frame.minY))
        _ = replacing.view
        #expect(!replacing.removeButton.isHidden, "it can be removed")
        replacing.choose("✅")
        #expect(map.document.topics["b"]?.markers == ["🚩", "✅"])
        map.undo()
        #expect(map.document.topics["b"]?.markers == ["🚩", "⭐"], "one step")
        harness.click(point)
        let removing = try #require(panels.picker)
        _ = removing.view
        removing.removeButton.performClick(nil)
        #expect(map.document.topics["b"]?.markers == ["🚩"])
        map.undo()
        #expect(map.document.topics["b"]?.markers == ["🚩", "⭐"], "one step")
        // A press on a marker is no drag.
        #expect(map.press == .none)
    }

    @Test func labelsAreSplitAtCommasTrimmedAndNotRepeated() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.change { document in
            document.update(["a"]) { $0.labels = ["urgent", "home"] }
            document.update(["b"]) { $0.labels = ["work"] }
        }
        // Read in again, so that the labels are where the map began.
        map.load(json: map.json)
        let panels = harness.keepPanels()
        map.select(["a"])
        map.perform(.label)
        let field = try #require(panels.last as? MapLabelField)
        #expect(field.field.stringValue == "urgent, home")
        #expect(field.offered == ["home", "urgent", "work"], "the map's labels, sorted, once each")
        field.offer("work")
        #expect(field.field.stringValue == "urgent, home, work")
        field.field.stringValue = " trip ,, Trip, trip , later,"
        field.commit()
        #expect(map.document.topics["a"]?.labels == ["trip", "Trip", "later"])
        map.undo()
        #expect(map.document.topics["a"]?.labels == ["urgent", "home"], "one step")
        // Several selected: the field starts empty, and what it hands over
        // is added to each topic's own labels.
        map.select(["b", "d"])
        map.perform(.label)
        let several = try #require(panels.last as? MapLabelField)
        #expect(several.field.stringValue == "")
        several.field.stringValue = "one, work, two"
        several.commit()
        #expect(map.document.topics["b"]?.labels == ["work", "one", "two"])
        #expect(map.document.topics["d"]?.labels == ["one", "work", "two"])
        map.undo()
        #expect(map.document.topics["b"]?.labels == ["work"] && map.document.topics["d"]?.labels == [], "one step")
        map.setLabels("  ")
        #expect(map.document.topics["b"]?.labels == ["work"] && map.document.topics["d"]?.labels == [])
    }

    @Test func aLinkIsAnAddressOrALinkToANote() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let panels = harness.keepPanels()
        map.select(["b"])
        map.perform(.link)
        let field = try #require(panels.last as? MapLinkField)
        #expect(field.field.stringValue == "")
        field.field.stringValue = "https://example.com/trip"
        field.commit()
        #expect(map.document.topics["b"]?.href == "https://example.com/trip")
        map.undo()
        #expect(map.document.topics["b"]?.href == nil, "one step")
        for address in ["http://example.com", "mailto:someone@example.com", "heracles://note/abc123"] {
            map.setLink(address)
            #expect(map.document.topics["b"]?.href == address)
        }
        // The field shows what the topic has.
        map.perform(.link)
        #expect((panels.last as? MapLinkField)?.field.stringValue == "heracles://note/abc123")
        // Only for one topic.
        map.select(["a", "b"])
        #expect(!map.canPerform(.link))
    }

    @Test func aBareDomainGainsItsScheme() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        map.setLink("example.com")
        #expect(map.document.topics["b"]?.href == "https://example.com")
        map.setLink("  docs.example.org/guide  ")
        #expect(map.document.topics["b"]?.href == "https://docs.example.org/guide")
        // A bare word with no dot is no address.
        let linked = map.setLink("trip")
        #expect(!linked)
        #expect(map.document.topics["b"]?.href == "https://docs.example.org/guide")
    }

    @Test func nothingTakesTheLinkAway() throws {
        let harness = MapHarness(mindMapJSON([#""id": "c""#, #""id": "b", "parent": "c", "href": "https://example.com""#]))
        let map = harness.map
        map.select(["b"])
        map.setLink("   ")
        #expect(map.document.topics["b"]?.href == nil)
        map.undo()
        #expect(map.document.topics["b"]?.href == "https://example.com", "one step")
    }

    @Test func aScriptAddressIsRefused() throws {
        let harness = MapHarness(mindMapJSON([#""id": "c""#, #""id": "b", "parent": "c", "href": "https://example.com""#]))
        let map = harness.map
        let panels = harness.keepPanels()
        map.select(["b"])
        for address in ["javascript:alert(1)", "file:///etc/passwd", "data:text/html,hi", "ftp://example.com", "heracles://settings"] {
            let linked = map.setLink(address)
            #expect(!linked, "\(address)")
            #expect(map.document.topics["b"]?.href == "https://example.com")
        }
        #expect(!map.canUndo)
        // The field stays open with the text selected.
        map.perform(.link)
        let field = try #require(panels.last as? MapLinkField)
        field.field.stringValue = "javascript:alert(1)"
        #expect(!field.commit(), "refused, and the field stays")
        #expect(field.field.stringValue == "javascript:alert(1)")
        #expect(map.document.topics["b"]?.href == "https://example.com")
        field.field.stringValue = "example.org"
        #expect(field.commit())
        #expect(map.document.topics["b"]?.href == "https://example.org")
    }

    @Test func aPictureIsStoredAndItsTopicGrows() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let pictures = StoringPictureHost()
        harness.pictureHost = pictures
        map.select(["b"])
        #expect(map.canPerform(.picture))
        let before = harness.frame("b")
        map.setPicture(MapHarness.png(width: 200, height: 100), mime: "image/png")
        let source = try #require(pictures.stored.keys.first)
        #expect(pictures.mimes[source] == "image/png")
        let image = try #require(map.document.topics["b"]?.image)
        #expect(image["type"]?.stringValue == "image" && image["attrs"]?["src"]?.stringValue == source)
        #expect(image["attrs"]?["alt"] == .null && image["attrs"]?["title"] == .null)
        let after = harness.frame("b")
        #expect(after.height >= before.height + 100 && after.width >= 200)
        let picture = try #require(map.box(of: "b")?.picture)
        #expect(picture.size == CGSize(width: 200, height: 100))
        map.undo()
        #expect(map.document.topics["b"]?.image == nil, "one step")
        map.select(["a", "b"])
        #expect(!map.canPerform(.picture))
    }

    // MARK: Between topics

    @Test func twoSelectedAreJoinedFirstToSecond() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["d"])
        map.select(["d", "a1"])
        #expect(map.selectionInOrder == ["d", "a1"])
        map.perform(.relationship)
        let relation = try #require(map.document.relations.first)
        #expect(relation.from == "d" && relation.to == "a1")
        #expect(!map.isDrawingRelationship)
        #expect(map.selection == [relation.id])
        map.undo()
        #expect(map.document.relations.isEmpty, "one step")
        // The other way about.
        map.select(["a1"])
        map.select(["a1", "d"])
        map.perform(.relationship)
        #expect(map.document.relations.first?.from == "a1" && map.document.relations.first?.to == "d")
    }

    @Test func withOneSelectedThePointerDrawsTheLine() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        #expect(map.canPerform(.relationship))
        map.perform(.relationship)
        #expect(map.isDrawingRelationship && map.document.relations.isEmpty)
        harness.drag(from: harness.middle("b"), to: harness.middle("a1"))
        #expect(map.document.relations.first?.from == "b" && map.document.relations.first?.to == "a1")
        map.select([])
        map.perform(.relationship)
        #expect(map.isDrawingRelationship)
        map.isEditable = false
        #expect(!map.canPerform(.relationship))
    }

    @Test func aBoundaryAndASummaryAreMadeOfSiblingsAndNotOfCousins() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["a", "d"])
        #expect(map.canPerform(.boundary) && map.canPerform(.summary))
        map.perform(.boundary)
        let boundary = try #require(map.document.boundaries.first)
        #expect(boundary.topics == ["a", "b", "d"], "the run between them too")
        map.undo()
        #expect(map.document.boundaries.isEmpty, "one step")
        // Cousins cannot be grouped, nor can the centre.
        map.select(["a1", "b"])
        #expect(!map.canPerform(.boundary) && !map.canPerform(.summary))
        map.perform(.boundary)
        #expect(map.document.boundaries.isEmpty)
        map.select(["c"])
        #expect(!map.canPerform(.boundary) && !map.canPerform(.summary))
        map.select(["a1", "a2"])
        map.perform(.summary)
        let summary = try #require(map.document.topics.values.first { $0.summary != nil })
        #expect(summary.summary == ["a1", "a2"] && summary.parent == "a")
        map.endTyping()
        #expect(map.document.topics[summary.id] == nil, "a summary left empty is taken away, as a topic just made is")
    }

    @Test func aSummaryIsReadyToType() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["a", "b"])
        map.perform(.summary)
        let id = try #require(map.typing)
        #expect(map.document.topics[id]?.summary == ["a", "b"])
        #expect(harness.typingIn != nil)
        harness.type("Both")
        harness.press(escapeKey)
        #expect(harness.title(id) == "Both")
        map.undo()
        #expect(map.document.topics[id] == nil && map.document.topics.values.allSatisfy { $0.summary == nil }, "one step")
    }

    // MARK: The right-click menu

    @Test func theRightClickMenuListsWhatTheSlashMenuDoes() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["a1"])
        let menu = try #require(map.context(at: harness.middle("b")))
        #expect(map.selection == ["b"], "a topic not selected is selected first")
        let titles = menu.items.map(\.title)
        let carried = MapMenuItem.all.filter {
            if case .color = $0.command { return false }
            if case .shape = $0.command { return false }
            return true
        }.map(\.title)
        let expected = ["Add Child", "Add Sibling", "Add Parent", "Edit Title", ""] + carried + ["Colour", "Shape", "", "Fold", "Delete Topic Only", "Delete"]
        #expect(titles == expected)
        let colours = try #require(menu.item(withTitle: "Colour")?.submenu).items.map(\.title)
        #expect(colours == BoardColor.allCases.map(\.title) + ["No Colour"])
        let shapes = try #require(menu.item(withTitle: "Shape")?.submenu).items.map(\.title)
        #expect(shapes == MapStructure.menuOrder.map(\.title) + ["Same as the Map"])
        // Greyed by the same answer the menus read.
        #expect(menu.item(withTitle: "Fold")?.isEnabled == false)
        #expect(menu.item(withTitle: "Summary")?.isEnabled == true)
        #expect(menu.item(withTitle: "Note")?.isEnabled == true)
        // Its items act as the commands do, each one step.
        let index = try #require(menu.items.firstIndex { $0.title == "Checkbox" })
        menu.performActionForItem(at: index)
        #expect(map.document.topics["b"]?.check == .todo)
        let colour = try #require(menu.item(withTitle: "Colour")?.submenu)
        colour.performActionForItem(at: try #require(colour.items.firstIndex { $0.title == "Red" }))
        #expect(map.document.topics["b"]?.color == .red)
        map.undo()
        map.undo()
        #expect(map.document.topics["b"]?.check == nil && map.document.topics["b"]?.color == nil)

        // A right-click on a topic that is selected keeps the selection.
        map.select(["a", "b"])
        _ = map.context(at: harness.middle("b"))
        #expect(map.selection == ["a", "b"])

        // Empty canvas: a floating topic there, paste, and the look.
        let empty = CGPoint(x: harness.frame("b").maxX + 300, y: harness.frame("b").maxY + 200)
        let canvasMenu = try #require(map.context(at: empty))
        #expect(canvasMenu.items.map(\.title) == ["Add Floating Topic Here", "Paste", "", "Look"])
        #expect(canvasMenu.item(withTitle: "Paste")?.isEnabled == false)
        #expect(canvasMenu.item(withTitle: "Look")?.submenu?.items.map(\.title) == MapLookName.allCases.map(\.title))
        canvasMenu.performActionForItem(at: 0)
        let floating = try #require(map.typing)
        #expect(map.document.floating.contains(floating))
        let frame = harness.frame(floating)
        #expect(abs(frame.midX - empty.x) < 1 && abs(frame.midY - empty.y) < 1)
        // The canvas asks for it.
        let event = NSEvent.mouseEvent(
            with: .rightMouseDown, location: map.canvas.convert(harness.middle("d"), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: harness.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        #expect(map.canvas.menu(for: event) != nil)
        #expect(map.selection == ["d"])
    }

    @Test func aRightClickHasTheOtherViewsHandOverBeforeItEndsTheTyping() throws {
        let harness = typing(in: "b")
        defer { harness.window.close() }
        let map = harness.map
        harness.type("x")
        // Whether a title still had the caret each time the map asked.
        var typingThen: [Bool] = []
        harness.whenAskedToHandOver = { typingThen.append(map.typing != nil) }
        _ = map.context(at: harness.middle("d"))
        #expect(typingThen.first == true, "asked first, with the typing as it was")
        #expect(map.typing == nil)
    }

    // MARK: What closes the menu

    @Test func aTitleBegunAnotherWayIsNotTheMenus() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(44, "/")
        #expect(map.menuItems != nil)
        // Edit Title from the menu bar, as Command-Return there sends it.
        map.perform(.editTitle)
        #expect(map.typing == "b")
        #expect(map.menuItems == nil)
        harness.press(returnKey)
        #expect(map.typing == nil, "Return ends the title")
        #expect(map.document.topics["b"]?.check == nil, "and chooses nothing")
    }

    @Test func theMenuWithNoCaretClosesWhenTheMapMovesOn() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        func open() {
            map.select(["b"])
            harness.key(44, "/")
            #expect(map.menuItems != nil)
        }
        open()
        map.select(["d"])
        #expect(map.menuItems == nil, "the selection changed")
        open()
        map.perform(.selectAll)
        #expect(map.menuItems == nil, "a command from elsewhere")
        open()
        map.perform(.addChild)
        map.endTyping()
        open()
        map.perform(.undo)
        #expect(map.menuItems == nil)
        open()
        harness.window.makeFirstResponder(map.canvas)
        harness.window.makeFirstResponder(nil)
        #expect(map.menuItems == nil, "the canvas lost the keyboard")
        open()
        map.refresh(json: mindMapJSON([#""id": "c", "structure": "right""#, #""id": "b", "parent": "c""#]))
        #expect(map.menuItems == nil, "another window's map was read in")
        open()
        map.load(json: treeMap)
        #expect(map.menuItems == nil)
        // Nothing matching: Return and Tab only close it.
        for key: (UInt16, String) in [(36, "\r"), (48, "\t")] {
            open()
            harness.key(6, "z")
            harness.key(6, "z")
            #expect(map.menuItems == [])
            let used = harness.key(key.0, key.1)
            #expect(used)
            #expect(map.menuItems == nil && map.typing == nil)
            #expect(harness.children("b").isEmpty && harness.children("c") == ["a", "b", "d"])
        }
    }

    @Test func theMenuFollowsItsTopicAndClosesWhenItScrollsAway() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        map.select(["b"])
        harness.key(44, "/")
        let before = map.menuView.frame
        map.viewport.pan(by: CGSize(width: 40, height: 0))
        #expect(abs(map.menuView.frame.minX - (before.minX - 40 * map.zoom)) < 1)
        #expect(map.menuItems != nil)
        map.viewport.pan(by: CGSize(width: 5_000, height: 0))
        #expect(map.menuItems == nil)
    }

    // MARK: A topic just made, left with nothing

    /// A new child of `b`, its caret in it, with `typed` typed and Return pressed.
    private func newTopicChoosing(_ typed: String, in json: String = treeMap) -> (MapHarness, MapPanels, String) {
        let harness = MapHarness(json)
        let panels = harness.keepPanels()
        harness.map.select(["b"])
        harness.key(48, "\t")
        let id = harness.map.typing ?? ""
        harness.type(typed)
        harness.press(returnKey)
        return (harness, panels, id)
    }

    @Test func relationshipInATopicWithNothingTakesItAwayAndDrawsNothing() throws {
        // Note keeps it while its sheet is open: `MindMapNoteSheetTests`.
        let (line, _, drawn) = newTopicChoosing("/rel")
        #expect(line.map.document.topics[drawn] == nil)
        // The command was aimed at the topic that has gone: the pointer is
        // not left drawing a relationship from another.
        #expect(!line.map.isDrawingRelationship)
        #expect(line.map.selection == ["b"])
        #expect(line.children("b").isEmpty && !line.map.canUndo)
    }

    // MARK: A command aimed at a topic that has gone does nothing

    @Test func deleteTopicOnlyChosenWithTheCaretInATopicJustMadeDeletesNothingElse() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a1"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        // Delete does nothing in an empty title, so the menu is the next try.
        map.perform(.deleteTopicOnly)
        #expect(map.document.topics[made] == nil, "the empty topic goes, as it does when the caret leaves it")
        #expect(map.document.topics["a1"] != nil && map.document.topics["a11"] != nil, "and the topic before it is not deleted in its place")
        #expect(harness.children("a1") == ["a11"] && harness.children("a") == ["a1", "a2"])
        #expect(!map.canUndo, "nothing is left to undo")
        // The same for Cut. Delete, with the caret in a title, is the
        // title's own, and is not the map's to do.
        map.select(["a2"])
        map.perform(.addChild)
        let next = try #require(map.typing)
        #expect(!map.canPerform(.delete))
        map.perform(.delete)
        #expect(map.typing == next && map.document.topics["a2"] != nil)
        map.perform(.cut)
        #expect(map.typing == nil && map.document.topics[next] == nil)
        #expect(map.document.topics["a2"] != nil && harness.children("a2").isEmpty)
    }

    @Test func aCommandForTheSelectionChosenWithATopicJustMadeSelectedDoesNothingMore() throws {
        let commands: [MapCommand] = [.duplicate, .addParent, .showBranchOnly, .copy, .cut, .addChild, .addSibling, .moveUp, .boundary, .summary, .paste]
        for command in commands {
            let harness = MapHarness(nestedMap)
            defer { harness.window.close() }
            let map = harness.map
            // Something to paste, so that Paste could act.
            map.select(["b"])
            map.perform(.copy)
            let copied = map.pasteboard.changeCount
            let before = map.document
            // A sibling made after `a2`, with the caret in it and nothing typed.
            map.select(["a2"])
            map.perform(.addSibling)
            let made = try #require(map.typing)
            #expect(map.canPerform(command), "\(command.name) can be chosen")
            map.perform(command)
            #expect(map.document.topics[made] == nil, "\(command.name): the empty topic goes, as when the caret leaves it")
            #expect(map.document == before, "\(command.name): and the topic before it is left as it was")
            #expect(map.typing == nil && map.branch == nil && !map.canUndo, "\(command.name)")
            #expect(map.selection == ["a2"], "\(command.name): the topic before it is selected, as at Escape")
            #expect(map.pasteboard.changeCount == copied, "\(command.name): nothing is copied")
        }
        // Fold cannot be chosen for a topic with nothing under it: it does
        // nothing at all, and the caret stays where it is.
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["a1"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        let before = map.document
        #expect(!map.canPerform(.fold))
        map.perform(.fold)
        #expect(map.typing == made && map.document == before)
    }

    @Test func foldAllAndTheViewsCommandsStillGoOnWhenATopicJustMadeGoes() throws {
        let harness = MapHarness(nestedMap)
        defer { harness.window.close() }
        let map = harness.map
        map.select(["b"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        map.perform(.foldAll)
        #expect(map.document.topics[made] == nil)
        #expect(map.document.topics["a"]?.folded == true, "Fold All acts on the whole map, and still folds")
        map.perform(.addChild)
        let next = try #require(map.typing)
        map.perform(.unfoldAll)
        #expect(map.document.topics[next] == nil && map.document.topics["a"]?.folded == false)
        // Select All, Find and the outline are the view's, too.
        map.select(["b"])
        map.perform(.addChild)
        map.perform(.selectAll)
        #expect(map.typing == nil && map.selection == Set(map.layout.order))
        // The look is the map's: it is set, and the typing goes on.
        map.select(["b"])
        map.perform(.addChild)
        let typed = try #require(map.typing)
        map.perform(.look(.bold))
        #expect(map.document.look == .bold && map.typing == typed)
    }

    @Test func aCommandFromTheBarWithAHeldTopicBehindItsPanelActsOnNothingElse() throws {
        // Checkbox, a colour and a shape from the bar, which take no
        // keyboard: the panel is settled, the topic it held goes, and the
        // topic before it is not ticked, coloured or shaped in its place.
        let commands: [MapCommand] = [.checkbox, .color(.red), .shape(.org), .editTitle, .note, .marker, .duplicate, .fold, .delete]
        let before = MindMapDocument(json: nestedMap)
        for command in commands {
            // A sibling made above `a1`, the first under `a`, and Label…
            // chosen in it: the topic before it is `a`, which holds others.
            let harness = MapHarness(nestedMap)
            defer { harness.window.close() }
            let panels = harness.keepPanels()
            let map = harness.map
            map.select(["a1"])
            harness.key(36, "\r", .shift)
            let made = try #require(map.typing)
            harness.type("/lab")
            harness.press(returnKey)
            #expect(map.panelTopic == made && map.selection == [made], "\(command.name): held behind its panel")
            let shown = panels.all.count
            map.perform(command)
            #expect(map.document.topics[made] == nil, "\(command.name): the held topic goes")
            #expect(map.document == before, "\(command.name): and the topic before it is left as it was")
            #expect(map.selection == ["a"] && map.typing == nil && map.noteSheet == nil, "\(command.name)")
            #expect(panels.all.count == shown && map.panelTargets == nil, "\(command.name): no panel is opened for another topic")
            #expect(!map.canUndo, "\(command.name)")
        }
        // Undo is not aimed at what is selected: the topic goes, and the
        // step before it is undone.
        let (harness, _, made) = newTopicChoosing("/lab")
        defer { harness.window.close() }
        harness.map.perform(.undo)
        #expect(harness.map.document.topics[made] == nil)
    }

    @Test func aPanelChosenWithTheCaretInAnEmptyTopicThatNoLongerOwnsItsStepOpensNoPanelForAnother() throws {
        for typed in ["/mark", "/lab", "/lin", "/pic", "/note"] {
            let harness = MapHarness(treeMap)
            defer { harness.window.close() }
            let panels = harness.keepPanels()
            let map = harness.map
            var asked = 0
            map.choosePictureFile = { _ in asked += 1 }
            map.select(["b"])
            harness.key(48, "\t")
            let made = try #require(map.typing)
            // Typed in, and read in again from another view with what was
            // typed: the steps are dropped, and the topic's own with them.
            harness.type("x")
            var theirs = map.document
            theirs.update(["d"]) { $0.color = .pink }
            map.refresh(json: theirs.json)
            #expect(map.typing == made && !map.typingOwnsStep, "\(typed)")
            harness.press(deleteKey)
            #expect(harness.title(made).isEmpty)
            harness.type(typed)
            harness.press(returnKey)
            #expect(map.document.topics[made] == nil, "\(typed): the empty topic goes")
            #expect(panels.all.isEmpty && asked == 0 && map.panelTargets == nil, "\(typed): and no panel opens for the topic before it")
            #expect(map.noteSheet == nil && map.selection == ["b"], "\(typed)")
        }
    }

    @Test func aPressOnThePlusBesideAHeldEmptyTopicTakesItAwayAndMakesNoChild() throws {
        let (harness, _, made) = newTopicChoosing("/mark")
        defer { harness.window.close() }
        let map = harness.map
        let plus = try #require(map.plusPoint, "the ＋ shows beside the held topic")
        harness.click(plus)
        #expect(map.document.topics[made] == nil)
        #expect(map.typing == nil && harness.children("b").isEmpty && !map.canUndo, "no child of the topic before it is made")
        #expect(map.selection == ["b"], "which is selected, as when the panel closes")
        // And beside one with the caret in it.
        map.perform(.addChild)
        let typed = try #require(map.typing)
        harness.click(try #require(map.plusPoint))
        #expect(map.document.topics[typed] == nil && map.typing == nil && harness.children("b").isEmpty)
        #expect(map.selection == ["b"])
    }

    @Test func boundaryOrSummaryInATopicWithNothingDoesNothing() throws {
        for typed in ["/bou", "/sum"] {
            let (harness, _, made) = newTopicChoosing(typed)
            let map = harness.map
            #expect(map.document.topics[made] == nil, "\(typed)")
            #expect(map.document.boundaries.isEmpty, "\(typed)")
            #expect(map.document.topics.values.allSatisfy { $0.summary == nil }, "\(typed)")
            #expect(map.typing == nil && !map.canUndo, "\(typed)")
        }
    }

    @Test func aTopicWithNothingLivesWhileItsPanelIsOpen() throws {
        for typed in ["/mark", "/lab", "/lin", "/pic"] {
            let (harness, _, made) = newTopicChoosing(typed)
            let map = harness.map
            harness.map.choosePictureFile = { _ in }
            #expect(map.typing == nil, "\(typed)")
            #expect(map.document.topics[made] != nil, "\(typed): kept while the panel is open")
            #expect(map.selection == [made], "\(typed)")
            // Saved without it meanwhile: it has nothing yet.
            #expect(MindMapDocument(json: map.jsonToSave, newID: { "x" })?.topics[made] == nil, "\(typed)")
            // Closed with nothing given: it goes, with no step left behind.
            map.closePanel()
            #expect(map.document.topics[made] == nil, "\(typed)")
            #expect(map.selection == ["b"] && !map.canUndo, "\(typed)")
        }
        // A checkbox alone is nothing.
        let (ticked, _, box) = newTopicChoosing("/ch")
        #expect(ticked.map.document.topics[box]?.check == .todo)
        ticked.press(escapeKey)
        #expect(ticked.map.document.topics[box] == nil && !ticked.map.canUndo)
    }

    @Test func aTopicGivenAMarkerThroughTheMenuIsKeptInOneStep() throws {
        let (harness, panels, made) = newTopicChoosing("/mark")
        let map = harness.map
        try #require(panels.picker).choose("🚩")
        #expect(map.document.topics[made]?.markers == ["🚩"])
        #expect(map.document.topics[made]?.title == [])
        #expect(MindMapDocument(json: map.jsonToSave, newID: { "x" })?.topics[made]?.markers == ["🚩"], "saved")
        #expect(map.selection == [made])
        map.undo()
        #expect(map.document.topics[made] == nil, "one step: the topic and its marker")
        #expect(!map.canUndo)
        map.redo()
        #expect(map.document.topics[made]?.markers == ["🚩"])
    }

    // MARK: An open panel is settled before anything else

    /// What a transient popover does after the click that closed it has
    /// acted: says it closed, which is `closePanel`.
    private func lateClose(_ harness: MapHarness) {
        harness.map.closePanel()
    }

    @Test func aClickOnThePlusWhileAPanelIsOpenKeepsTheNewChild() throws {
        // A panel for a topic that is there: the ＋ makes a child, ready to type.
        let harness = MapHarness(treeMap)
        let map = harness.map
        _ = harness.keepPanels()
        map.select(["b"])
        map.perform(.label)
        harness.click(try #require(map.plusPoint))
        let child = try #require(map.typing)
        lateClose(harness)
        #expect(map.typing == child && map.document.topics[child] != nil)
        harness.type("x")
        harness.press(escapeKey)
        map.undo()
        #expect(harness.children("b").isEmpty && !map.canUndo)

        // A panel for a topic just made with nothing: it goes, and Add
        // Child, as the bar gives it, was aimed at the topic that has gone.
        // It makes no child of the one before.
        let (held, _, made) = newTopicChoosing("/mark")
        held.map.perform(.addChild)
        lateClose(held)
        #expect(held.map.document.topics[made] == nil)
        #expect(held.map.typing == nil && held.children("b").isEmpty)
        #expect(held.map.selection == ["b"] && !held.map.canUndo, "nothing is left to undo")
    }

    @Test func aCheckboxTickedWhileAPanelIsOpenLeavesNoEmptyTopicBehindOnUndo() throws {
        let (harness, _, made) = newTopicChoosing("/mark", in: tripMap())
        let map = harness.map
        harness.click(try harness.middle(of: \.checkbox, in: "a2"))
        lateClose(harness)
        #expect(map.document.topics["a2"]?.check == .todo)
        #expect(map.document.topics[made] == nil)
        map.undo()
        #expect(map.document.topics["a2"]?.check == .done)
        #expect(map.document.topics[made] == nil, "undo does not bring the empty topic back")
        #expect(!map.canUndo)
    }

    @Test func aClickElsewhereWhileAPanelIsOpenKeepsItsSelection() throws {
        let (harness, _, made) = newTopicChoosing("/lab")
        let map = harness.map
        harness.click(harness.middle("d"))
        lateClose(harness)
        #expect(map.selection == ["d"])
        #expect(map.document.topics[made] == nil)
        // And on empty canvas: nothing selected stays so.
        let (other, _, _) = newTopicChoosing("/lin")
        other.click(CGPoint(x: other.frame("d").maxX + 300, y: other.frame("d").maxY + 200))
        lateClose(other)
        #expect(other.map.selection.isEmpty)
    }

    @Test func undoAndRedoWhileAPanelIsOpenNeverBringBackAnEmptyTopic() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        _ = harness.keepPanels()
        map.select(["d"])
        map.perform(.color(.red))
        map.select(["b"])
        harness.key(48, "\t")
        let made = try #require(map.typing)
        harness.type("/mark")
        harness.press(returnKey)
        #expect(map.document.topics[made] != nil && map.panelTargets == [made])
        map.undo()
        lateClose(harness)
        #expect(map.document.topics[made] == nil)
        #expect(map.document.topics["d"]?.color == nil, "the step before is undone")
        map.redo()
        #expect(map.document.topics["d"]?.color == .red)
        #expect(map.document.topics[made] == nil && !map.canRedo)
        // Redo with a panel open: the empty topic goes and is never redone.
        map.select(["b"])
        harness.key(48, "\t")
        let again = try #require(map.typing)
        harness.type("/pic")
        map.choosePictureFile = { _ in }
        harness.press(returnKey)
        #expect(map.document.topics[again] != nil)
        map.redo()
        lateClose(harness)
        #expect(map.document.topics[again] == nil && !map.canRedo)
        map.undo()
        #expect(map.document.topics["d"]?.color == nil)
        #expect(harness.children("b").isEmpty)
    }

    @Test func theLateCloseOfAPanelDoesNothingTwice() throws {
        let (harness, _, made) = newTopicChoosing("/mark")
        let map = harness.map
        // A key on the canvas settles the panel first.
        harness.key(125, "")
        #expect(map.document.topics[made] == nil)
        let document = map.document
        let selection = map.selection
        let canUndo = map.canUndo, canRedo = map.canRedo
        lateClose(harness)
        lateClose(harness)
        #expect(map.document == document && map.selection == selection)
        #expect(map.canUndo == canUndo && map.canRedo == canRedo)
        // A choice made in the panel lands before it closes, and the late close then does nothing.
        let (chosen, panels, kept) = newTopicChoosing("/mark")
        try #require(panels.picker).choose("⭐")
        let after = chosen.map.document
        lateClose(chosen)
        #expect(chosen.map.document == after && after.topics[kept]?.markers == ["⭐"])
    }

    // MARK: Panels act on what they were opened for

    @Test func aPanelActsOnlyOnItsOwnTopicsWhileItIsOpen() throws {
        let harness = MapHarness(treeMap)
        let map = harness.map
        let panels = harness.keepPanels()
        map.select(["b"])
        map.perform(.label)
        let field = try #require(panels.last as? MapLabelField)
        // Another selection meanwhile: the panel's topic is still the one given them.
        map.select(["a"])
        field.field.stringValue = "trip"
        field.commit()
        #expect(map.document.topics["b"]?.labels == ["trip"] && map.document.topics["a"]?.labels == [])
        #expect(map.panelTargets == nil)
        // Its topic deleted: the panel closes, and does nothing.
        map.select(["d"])
        map.perform(.link)
        let link = try #require(panels.last as? MapLinkField)
        map.perform(.delete)
        #expect(map.panelTargets == nil)
        link.field.stringValue = "example.com"
        link.commit()
        #expect(map.document.topics.values.allSatisfy { $0.href == nil })
        // Another map read in.
        map.select(["b"])
        map.perform(.marker)
        let picker = try #require(panels.picker)
        map.load(json: treeMap)
        picker.choose("🚩")
        #expect(map.document.topics["b"]?.markers == [])
    }

    @Test func aLongLinkAndABigOrStrangeFileAreRefused() throws {
        #expect(MindMapController.topicLink("https://example.com/" + String(repeating: "a", count: 1_990)) == nil)
        #expect(MindMapController.topicLink("https://example.com/" + String(repeating: "a", count: 1_900)) != nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let small = folder.appendingPathComponent("small.png")
        try MapHarness.png(width: 4, height: 4).write(to: small)
        #expect(MindMapController.pictureFile(at: small)?.1 == "image/png")
        let text = folder.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: text)
        #expect(MindMapController.pictureFile(at: text) == nil)
        // Past the limit, told by its size and never read: a sparse file.
        let big = folder.appendingPathComponent("big.png")
        FileManager.default.createFile(atPath: big.path, contents: nil)
        let handle = try FileHandle(forWritingTo: big)
        try handle.truncate(atOffset: UInt64(MindMapController.largestPictureFile + 1))
        try handle.close()
        #expect(MindMapController.pictureFile(at: big) == nil)
    }

    @Test func everyDetailFitsTheMenu() {
        for item in MapMenuItem.all {
            #expect(item.detail.count <= 22, "\(item.title): \(item.detail)")
        }
    }

    /// Not a check: pictures of the menu and of what a topic carries, for a
    /// person to look at, written only when `HERACLES_MAP_PICTURES` names a folder.
    @Test func picturesOfTheMenuAreWrittenWhenAskedFor() throws {
        guard let folder = ProcessInfo.processInfo.environment["HERACLES_MAP_PICTURES"] else { return }
        func shoot(_ harness: MapHarness, _ name: String) throws {
            let view = harness.map.scrollView
            harness.window.displayIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("menu-\(name).png"))
        }
        let typed = typing(in: "b")
        typed.type(" /ch")
        try shoot(typed, "typed")

        let selected = MapHarness(treeMap)
        selected.map.select(["d"])
        selected.key(44, "/")
        try shoot(selected, "no-caret")

        let carried = MapHarness(treeMap, width: 1100, height: 800)
        let map = carried.map
        let pictures = StoringPictureHost()
        carried.pictureHost = pictures
        let panels = carried.keepPanels()
        map.select(["a1"])
        map.perform(.checkbox)
        for marker in ["🚩", "⭐", "✅"] {
            map.select(["a1"])
            map.perform(.marker)
            try #require(panels.picker).choose(marker)
        }
        map.select(["a2"])
        map.setLabels("home, urgent")
        map.select(["b"])
        map.setLink("example.com")
        map.select(["d"])
        map.setPicture(MapHarness.png(width: 160, height: 90), mime: "image/png")
        map.select(["a1"])
        map.select(["a1", "d"])
        map.perform(.relationship)
        map.select(["b", "d"])
        map.perform(.boundary)
        map.select(["a1", "a2"])
        map.perform(.summary)
        carried.type("Both")
        map.endTyping()
        map.select([])
        map.perform(.zoomToFit)
        try shoot(carried, "carried")
    }
}
