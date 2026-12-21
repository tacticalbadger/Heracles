import AppKit
import Foundation
import HeraclesCore
import Testing

@testable import HeraclesApp

/// A mind map in a pane, against a real core in a throwaway folder:
/// loading it, saving it, what happens when another window saves it, and
/// a title with the caret in it through all of that. Built as
/// `WhiteboardCoordinatorTests` is.
@MainActor
struct MindMapCoordinatorTests {
    let directory: URL
    let store: Store
    let model: AppModel
    let coordinator: MindMapCoordinator
    let window: NSWindow
    /// Made with no title, so it has the one a new map has.
    let note: Note

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heracles-map-tests-\(UUID().uuidString)")
        store = try Store(dataDir: directory.appendingPathComponent("library").path)
        model = try AppModel(store: store)
        let notebook = model.library.notebooks[0].note
        let made = model.createNote(.mindMap, in: notebook.id)
        note = try #require(made)
        coordinator = MindMapCoordinator(model: model)
        coordinator.map.pasteboard = BoardHarness.clipboard()
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = coordinator.map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
    }

    private var map: MindMapController { coordinator.map }

    private func revision(_ id: String? = nil) throws -> Int64 {
        try #require(try store.getDocument(noteId: id ?? note.id)).revision
    }

    private func stored(_ id: String? = nil) throws -> MindMapDocument {
        let document = try #require(try store.getDocument(noteId: id ?? note.id))
        return try #require(MindMapDocument(json: document.content))
    }

    /// The map as the library has it, or nil: what an expectation reads,
    /// where a `#require` may not be.
    private func saved(_ id: String? = nil) -> MindMapDocument? {
        guard let document = (try? store.getDocument(noteId: id ?? note.id)) ?? nil else { return nil }
        return MindMapDocument(json: document.content)
    }

    /// The library's revision of the map, or nil, for an expectation.
    private func savedRevision(_ id: String? = nil) -> Int64? {
        ((try? store.getDocument(noteId: id ?? note.id)) ?? nil)?.revision
    }

    private func wait(_ seconds: Double = 60, until done: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !done(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return done()
    }

    private func show(_ shown: Note? = nil, editable: Bool = true) {
        let shown = shown ?? note
        coordinator.show(noteID: shown.id, editable: editable, change: model.documentChange(for: shown.id))
    }

    /// Save a map from somewhere else: another window.
    private func saveElsewhere(_ json: String, to id: String? = nil) throws {
        _ = try store.saveDocument(noteId: id ?? note.id, content: json, origin: "another-window")
    }

    /// The text view with the keyboard, when the caret is in a title.
    private var typingIn: TopicTextView? { window.firstResponder as? TopicTextView }

    /// Put the caret at the end of a topic's title.
    private func beginTyping(in id: String) {
        map.select([id])
        map.perform(.editTitle)
    }

    private func type(_ string: String) {
        for character in string {
            guard let view = typingIn else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    private func press(_ selector: Selector) {
        typingIn?.doCommand(by: selector)
    }

    private func titles(under id: String, in document: MindMapDocument) -> [String] {
        document.children(of: id).map(document.plainTitle)
    }

    // MARK: Saving

    @Test func aChangeIsSavedAThirdOfASecondLaterWithTheCoordinatorsNameOnIt() async throws {
        try saveElsewhere(treeMap)
        show()
        let before = try revision()
        map.change { $0.update(["a"]) { $0.color = .red } }
        #expect(savedRevision() == before, "not at once")
        #expect(await wait { savedRevision() == before + 1 })
        #expect(saved()?.topics["a"]?.color == .red)
        #expect(model.documentChange(for: note.id) == DocumentChange(revision: before + 1, origin: coordinator.coordinatorID))
        // Several changes close together are one save.
        map.change { $0.update(["b"]) { $0.color = .green } }
        map.change { $0.update(["d"]) { $0.color = .pink } }
        #expect(await wait { savedRevision() == before + 2 })
        try? await Task.sleep(for: .milliseconds(500))
        #expect(savedRevision() == before + 2)
        #expect(saved()?.topics["d"]?.color == .pink)
    }

    @Test func anotherWindowsSaveIsReadIn() async throws {
        try saveElsewhere(treeMap)
        show()
        #expect(map.document.topics["a1"] != nil)
        map.change { $0.update(["a"]) { $0.color = .red } }
        coordinator.save()
        #expect(map.canUndo)
        try saveElsewhere(tripMap())
        show()
        #expect(map.document.topics["s"] != nil && map.document.topics["d1"] != nil)
        #expect(!map.canUndo, "a step kept from before would write over the other's work")
    }

    @Test func aSaveOfItsOwnIsNotReadBackIn() async throws {
        try saveElsewhere(treeMap)
        show()
        map.change { $0.update(["a"]) { $0.color = .red } }
        coordinator.save()
        #expect(map.canUndo)
        show()
        #expect(map.canUndo, "its own save is not another's: the steps to undo are kept")
        #expect(map.document.topics["a"]?.color == .red)
    }

    @Test func whatIsNotYetSavedIsNotDroppedForACopySavedElsewhere() async throws {
        try saveElsewhere(treeMap)
        show()
        map.change { $0.update(["a"]) { $0.color = .red } }
        // Before this one has saved, another window does.
        try saveElsewhere(tripMap())
        show()
        #expect(map.document.topics["a"]?.color == .red && map.document.topics["s"] == nil, "what is being changed here is not dropped")
        coordinator.save()
        let kept = try stored()
        #expect(kept.topics["a"]?.color == .red && kept.topics["s"] == nil, "and the other then follows this one")
    }

    private func pane(_ other: MindMapCoordinator) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = other.map.scrollView
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderBack(nil)
        window.layoutIfNeeded()
        return window
    }

    @Test func twoViewsChangedWithinAMomentKeepWhatBothDid() async throws {
        try saveElsewhere(treeMap)
        show()
        // The same map in two panes of one window, as Split Right puts it.
        let other = MindMapCoordinator(model: model)
        let both = NSView(frame: NSRect(x: 0, y: 0, width: 1800, height: 700))
        window.contentView = both
        map.scrollView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        other.map.scrollView.frame = NSRect(x: 900, y: 0, width: 900, height: 700)
        both.addSubview(map.scrollView)
        both.addSubview(other.map.scrollView)
        window.layoutIfNeeded()
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        // Typed in a title here, and not yet saved.
        beginTyping(in: "b")
        type(" at nine")
        #expect(saved()?.plainTitle(of: "b") == "b")
        // At once the other pane is clicked in, which gives it the
        // keyboard. Before anything is done there, this one hands over
        // what it holds and the other reads it.
        let tookKeyboard = window.makeFirstResponder(other.map.canvas)
        #expect(tookKeyboard)
        #expect(saved()?.plainTitle(of: "b") == "b at nine", "saved the moment the other took the keyboard")
        #expect(other.map.document.plainTitle(of: "b") == "b at nine", "and read there before anything is done")
        // Something is changed there, and saved.
        other.map.change { $0.update(["d"]) { $0.color = .pink } }
        other.save()
        show()
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "b at nine", "what was typed is still there")
        #expect(kept.topics["d"]?.color == .pink, "with what was changed")
        #expect(map.document.plainTitle(of: "b") == "b at nine" && map.document.topics["d"]?.color == .pink)
    }

    /// The same map in two panes of one window, as Split Right puts it,
    /// this coordinator's on the left.
    private func splitPanes() -> MindMapCoordinator {
        let other = MindMapCoordinator(model: model)
        let both = NSView(frame: NSRect(x: 0, y: 0, width: 1800, height: 700))
        window.contentView = both
        map.scrollView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        other.map.scrollView.frame = NSRect(x: 900, y: 0, width: 900, height: 700)
        both.addSubview(map.scrollView)
        both.addSubview(other.map.scrollView)
        window.layoutIfNeeded()
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        return other
    }

    // MARK: Two views, and what one has open

    /// A click on a topic's checkbox in a view: the click gives that view's
    /// canvas the keyboard, and then the press acts, as the mouse does it.
    private func clickCheckbox(of id: String, in view: MindMapController) throws {
        let box = try #require(view.box(of: id)?.checkbox)
        let frame = try #require(view.layout.frames[id])
        let point = CGPoint(x: frame.minX + box.midX, y: frame.minY + box.midY)
        window.makeFirstResponder(view.canvas)
        view.pointerDown(at: point, modifiers: [], clicks: 1)
        view.pointerUp(at: point, modifiers: [])
    }

    /// Here, a child of `a1` just made and given nothing, held behind what
    /// `open` opens for it; then a box ticked in the other view, and `late`
    /// done here, as a popover says late that it closed. Neither view's
    /// work is saved over the other's, and the empty topic is nowhere.
    private func heldTopicThenABoxTickedElsewhere(
        _ open: (MindMapController) -> Void, late: (MindMapController) -> Void = { _ in }
    ) async throws {
        try saveElsewhere(tripMap())
        show()
        let other = splitPanes()
        map.select(["a1"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        open(map)
        #expect(map.typing == nil && map.document.topics[made] != nil, "held")
        try clickCheckbox(of: "a2", in: other.map)
        late(map)
        #expect(other.map.document.topics["a2"]?.check == .todo)
        // Everything either view holds is saved, and each reads the other.
        await other.flush()
        await coordinator.flush()
        show()
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        let kept = try stored()
        #expect(kept.topics["a2"]?.check == .todo)
        #expect(kept.topics[made] == nil && kept.children(of: "a1").isEmpty)
        for view in [map, other.map] {
            #expect(view.document.topics["a2"]?.check == .todo)
            #expect(view.document.topics[made] == nil && view.document.children(of: "a1").isEmpty)
        }
        #expect(map.noteSheet == nil && map.panelTargets == nil && map.panelTopic == nil)
        #expect(window.firstResponder === other.map.canvas, "the keyboard is where the click put it")
    }

    @Test func aHeldTopicWithItsEmptyNoteIsSettledBeforeAnotherViewIsUsed() async throws {
        try await heldTopicThenABoxTickedElsewhere { $0.perform(.note) }
    }

    @Test func aHeldTopicWithItsPanelIsSettledBeforeAnotherViewIsUsed() async throws {
        try await heldTopicThenABoxTickedElsewhere({ map in
            map.showPanel = { _, _, _ in }
            map.perform(.label)
        }, late: { map in map.closePanel() })
    }

    @Test func aNoteTypedInHereIsHandedOverWithItsStepWhenAnotherViewIsUsed() async throws {
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        #expect(!map.canUndo)
        map.select(["b"])
        map.perform(.note)
        typeInNote("Ring first")
        // The other view is clicked in: this one closes its note and hands
        // the map over before anything is done there.
        let tookKeyboard = window.makeFirstResponder(other.map.canvas)
        #expect(tookKeyboard)
        #expect(map.noteSheet == nil)
        #expect(window.firstResponder === other.map.canvas)
        #expect(BoardDocument.plainText(of: other.map.document.topics["b"]?.note ?? []) == "Ring first")
        // The note is one step here.
        map.undo()
        #expect(map.document.topics["b"]?.note == [] && !map.canUndo)
        map.redo()
        coordinator.save()
        // Something is changed there.
        other.map.change { $0.update(["d"]) { $0.color = .pink } }
        other.save()
        show()
        let kept = try stored()
        #expect(BoardDocument.plainText(of: kept.topics["b"]?.note ?? []) == "Ring first" && kept.topics["d"]?.color == .pink)
        for view in [map, other.map] {
            #expect(BoardDocument.plainText(of: view.document.topics["b"]?.note ?? []) == "Ring first")
            #expect(view.document.topics["d"]?.color == .pink)
        }
    }

    @Test func aBarCommandInAnotherViewLeavesTheKeyboardOnThisCanvas() async throws {
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        map.select(["b"])
        map.perform(.note)
        typeInNote("Ring first")
        other.map.select(["d"])
        // A button in the other view's bar does not take the keyboard.
        other.map.perform(.color(.pink))
        #expect(map.noteSheet == nil)
        #expect(window.firstResponder === map.canvas, "the keyboard was in this note, and stays in this view")
        other.save()
        show()
        let kept = try stored()
        #expect(BoardDocument.plainText(of: kept.topics["b"]?.note ?? []) == "Ring first" && kept.topics["d"]?.color == .pink)
    }

    @Test func aCommandFromAnotherPanesBarKeepsWhatWasJustTypedHere() async throws {
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        // Typed here, and at once a button in the other pane's bar is
        // clicked, which does not give that pane the keyboard first.
        beginTyping(in: "b")
        type(" at nine")
        other.map.perform(.addChild)
        let made = try #require(other.map.typing)
        #expect(other.map.document.plainTitle(of: "b") == "b at nine", "read there before the topic was added")
        type("Ferry")
        await other.flush()
        show()
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "b at nine", "what was typed here is still there")
        #expect(kept.plainTitle(of: made) == "Ferry", "with the topic added there")
        #expect(map.document.plainTitle(of: "b") == "b at nine" && map.document.plainTitle(of: made) == "Ferry")
        #expect(other.map.document.plainTitle(of: "b") == "b at nine")
    }

    @Test func aColourFromAnotherPanesBarKeepsWhatWasJustTypedHere() async throws {
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        beginTyping(in: "b")
        let text = try #require(typingIn)
        type(" at nine")
        other.map.perform(.color(.pink))
        #expect(other.map.document.plainTitle(of: "b") == "b at nine")
        other.save()
        show()
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "b at nine" && kept.topics["d"]?.color == .pink)
        #expect(map.document.plainTitle(of: "b") == "b at nine" && map.document.topics["d"]?.color == .pink)
        #expect(map.typing == "b" && window.firstResponder === text, "the caret here stays")
    }

    @Test func aMapWhoseWindowComesToTheFrontReadsWhatAnotherWindowHolds() async throws {
        try saveElsewhere(treeMap)
        show()
        let other = MindMapCoordinator(model: model)
        let otherWindow = pane(other)
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        beginTyping(in: "b")
        type(" at nine")
        // The other window is clicked in; its canvas may have had that
        // window's keyboard all along, and hears only that the window is
        // in front.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: otherWindow)
        #expect(saved()?.plainTitle(of: "b") == "b at nine")
        #expect(other.map.document.plainTitle(of: "b") == "b at nine")
        #expect(map.typing == "b", "handing over does not take the caret out here")
    }

    @Test func aSaveThatIsWaitingIsMadeThoughThePaneHasGone() async throws {
        try saveElsewhere(treeMap)
        do {
            let lone = MindMapCoordinator(model: model)
            let itsWindow = pane(lone)
            lone.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
            lone.map.change { $0.update(["a"]) { $0.color = .purple } }
            // Its window is closed at once, and nothing holds the view any longer.
            itsWindow.contentView = NSView()
            itsWindow.close()
        }
        // A long wait: every test of a view shares the one main thread.
        let purple = await wait(120) { self.saved()?.topics["a"]?.color == .purple }
        #expect(purple, "the change made a moment before the window closed is in the library")
    }

    @Test func flushSavesAndWaits() async throws {
        try saveElsewhere(treeMap)
        show()
        let before = try revision()
        map.change { $0.update(["a"]) { $0.color = .teal } }
        await coordinator.flush()
        #expect(savedRevision() == before + 1)
        #expect(saved()?.topics["a"]?.color == .teal)
        // And when another map is shown first, what that left is waited for too.
        let otherMade = model.createNote(.mindMap, in: note.parentId, title: "Other")
        let other = try #require(otherMade)
        map.change { $0.update(["b"]) { $0.color = .teal } }
        show(other)
        await coordinator.flush()
        #expect(saved()?.topics["b"]?.color == .teal)
    }

    @Test func thePlaceIsKeptWhenAnotherMapIsShown() throws {
        let otherMade = model.createNote(.mindMap, in: note.parentId, title: "Other")
        let other = try #require(otherMade)
        var places: [String: MapPlaceKept] = [:]
        coordinator.placeFor = { places[$0] }
        coordinator.keepPlace = { places[$0] = $1 }
        try saveElsewhere(tripMap())
        show()
        map.viewport.zoom(to: 2, around: nil)
        map.center(on: CGPoint(x: 100, y: 100))
        let place = BoardPlace(origin: map.visibleMap.origin, zoom: 2)
        show(other)
        #expect(places[note.id]?.place == place, "kept when the pane goes to another map")
        show()
        #expect(map.zoom == 2)
        #expect(abs(map.visibleMap.minX - place.origin.x) < 1 && abs(map.visibleMap.minY - place.origin.y) < 1)
    }

    // MARK: A title with the caret in it

    @Test func aTitleBeingTypedIsSavedWithoutTheCaretLeaving() async throws {
        try saveElsewhere(treeMap)
        show()
        beginTyping(in: "b")
        let text = try #require(typingIn)
        type(" zzmapword")
        #expect(await wait { saved()?.plainTitle(of: "b") == "b zzmapword" })
        #expect(map.typing == "b", "saving does not take the caret out of the title")
        #expect(window.firstResponder === text)
        // A topic just made and still empty is not stored while the caret
        // rests in it: ending the typing would take it away.
        press(#selector(NSResponder.cancelOperation(_:)))
        map.select(["d"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        #expect(map.document.topics[made] != nil)
        // Saved without it, which is what was stored already.
        try? await Task.sleep(for: .milliseconds(700))
        #expect(saved().map { $0.topics[made] == nil } == true)
        #expect(saved()?.children(of: "d").isEmpty == true)
        type("Ferry")
        #expect(await wait { saved()?.plainTitle(of: made) == "Ferry" })
        #expect(map.typing == made)
    }

    @Test func aTitleBeingTypedSurvivesAnotherWindowsSaveElsewhereOnTheMap() async throws {
        try saveElsewhere(treeMap)
        show()
        beginTyping(in: "b")
        let text = try #require(typingIn)
        type("x")
        coordinator.save()
        // Another window, which has what was typed, changes another topic.
        var theirs = try stored()
        theirs.update(["d"]) { $0.color = .pink }
        try saveElsewhere(theirs.json)
        show()
        #expect(map.document.topics["d"]?.color == .pink, "read in")
        #expect(map.document.plainTitle(of: "b") == "bx")
        #expect(map.typing == "b" && window.firstResponder === text, "the caret stays")
        type("y")
        coordinator.save()
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "bxy" && kept.topics["d"]?.color == .pink, "neither is written over")
    }

    @Test func aLinkClickedInATitleBeingTypedGoesThroughTheGate() throws {
        defer { cleanUp() }
        // A map written by something else: a title with links in it that
        // nothing typed here makes.
        let title = [
            #"{"type":"text","text":"file","marks":[{"type":"link","attrs":{"href":"file:///etc/hosts"}}]}"#,
            #"{"type":"text","text":" and "}"#,
            #"{"type":"text","text":"script","marks":[{"type":"link","attrs":{"href":"javascript:alert(1)"}}]}"#,
        ].joined(separator: ",")
        try saveElsewhere(#"{"type":"doc","content":[{"type":"mindTopic","attrs":{"id":"c"}},{"type":"mindTopic","attrs":{"id":"l","parent":"c"},"content":[{"type":"mindTitle","content":[\#(title)]}]}]}"#)
        show()
        var opened: [String] = []
        coordinator.onOpen = { id, _ in opened.append(id) }
        beginTyping(in: "l")
        let text = try #require(typingIn)
        let storage = try #require(text.textStorage)
        // They are links in the text being typed, which a click finds.
        #expect(storage.string == "file and script")
        #expect(storage.attribute(.link, at: 0, effectiveRange: nil) as? String == "file:///etc/hosts")
        #expect(storage.attribute(.link, at: 9, effectiveRange: nil) as? String == "javascript:alert(1)")
        for (href, at) in [("file:///etc/hosts", 0), ("javascript:alert(1)", 9)] {
            // What the text view asks of its delegate at a click on a link.
            let handled = text.delegate?.textView?(text, clickedOnLink: href, at: at)
            #expect(handled == true, "\(href): the map answers for it, so the text view opens nothing itself")
            #expect(NavigationPolicy.decide(URL(string: href)) == .deny, "\(href): and the gate it goes through turns it away")
        }
        #expect(opened.isEmpty && model.pendingLink == nil, "neither is opened")
        #expect(map.typing == "l", "and the caret stays")
        // A link to a note goes through the same gate, and is opened.
        let pageMade = model.createNote(.page, in: note.parentId, title: "Trip plan")
        let page = try #require(pageMade)
        let link = AppLink(noteID: page.id, blockID: nil).url
        let handled = text.delegate?.textView?(text, clickedOnLink: link, at: 0)
        #expect(handled == true && opened == [page.id])
    }

    // MARK: One title, with the caret in it in two views

    /// The test's window is closed and its library taken away.
    private func cleanUp() {
        window.close()
        try? FileManager.default.removeItem(at: directory)
    }

    /// A second view of the map, in a window of its own.
    private func secondWindow() -> (view: MindMapCoordinator, window: NSWindow) {
        let other = MindMapCoordinator(model: model)
        other.map.pasteboard = BoardHarness.clipboard()
        let otherWindow = pane(other)
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        return (other, otherWindow)
    }

    /// What each view does when the library says the map changed.
    private func showBoth(_ other: MindMapCoordinator) {
        show()
        other.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
    }

    /// Type into the title with the caret in another window.
    private func type(_ string: String, in other: NSWindow) {
        for character in string {
            guard let view = other.firstResponder as? TopicTextView else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    /// Here, `x` typed at the end of the title of `b`, saved, and the caret
    /// left resting there; then the other window brought to the front and
    /// `yz` typed at the end of the same title there.
    private func theSameTitleTyped(in two: MindMapCoordinator, _ second: NSWindow) {
        beginTyping(in: "b")
        type("x")
        coordinator.save()
        showBoth(two)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        two.map.select(["b"])
        two.map.perform(.editTitle)
        type("yz", in: second)
    }

    @Test func aTitleLeftWithTheCaretInItGivesWayToALaterOneTypedInAnotherWindow() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        theSameTitleTyped(in: two, second)
        #expect(saved()?.plainTitle(of: "b") == "bx")
        #expect(map.typing == "b", "the caret rests in this window")
        (second.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(two.map.typing == nil && two.map.document.plainTitle(of: "b") == "bxyz")
        two.save()
        showBoth(two)
        // Whatever this view holds now is saved, as its delayed save would
        // save it, and each view reads the other.
        coordinator.save()
        showBoth(two)
        #expect(saved()?.plainTitle(of: "b") == "bxyz", "what was typed last, in the other window, stands")
        #expect(map.document.plainTitle(of: "b") == "bxyz" && map.textView.string == "bxyz", "and is shown where the caret rests")
        #expect(map.typing == "b" && window.firstResponder === map.textView, "the caret stays")
        #expect(two.map.document.plainTitle(of: "b") == "bxyz")
        #expect(two.map.canUndo, "and the window that typed it can still undo it")
    }

    @Test func twoCaretsRestingInOneTitleSaveNothingMore() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        theSameTitleTyped(in: two, second)
        two.save()
        showBoth(two)
        // Nobody types from here on. Each round is what the two views do by
        // themselves: a delayed save, and a look at what the library says.
        let start = try revision()
        var seen: [String] = []
        for _ in 0..<6 {
            coordinator.save()
            two.save()
            showBoth(two)
            seen.append(saved()?.plainTitle(of: "b") ?? "?")
        }
        #expect(savedRevision() == start, "with nobody typing the map comes to rest: \(seen)")
        #expect(seen.allSatisfy { $0 == "bxyz" })
        #expect(map.textView.string == "bxyz" && two.map.textView.string == "bxyz")
        #expect(map.typing == "b" && two.map.typing == "b", "both carets stay")
    }

    // MARK: A line break typed inside a mark

    // A line break typed in bold is bold in the text view, and is stored
    // as a break with no marks. A title holding one is the same title at
    // rest, and gives way as any other does. With no mark it is the
    // control: there the text view and the stored title never differed.

    /// Here, `x`, a line break and `y` typed at the end of the title of
    /// `b`, in bold when `bold`, saved, and the caret left resting there;
    /// then the other window brought to the front, with the caret at the
    /// end of the same title there.
    private func aLineBreakTyped(bold: Bool, thenTheCaretIn two: MindMapCoordinator, _ second: NSWindow) {
        beginTyping(in: "b")
        if bold { map.toggleInTitle(.bold) }
        type("x")
        press(#selector(NSResponder.insertLineBreak(_:)))
        type("y")
        coordinator.save()
        showBoth(two)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        two.map.select(["b"])
        two.map.perform(.editTitle)
    }

    @Test(arguments: [true, false])
    func aTitleWithALineBreakTypedInItGivesWayToALaterOneTypedInAnotherWindow(bold: Bool) async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        aLineBreakTyped(bold: bold, thenTheCaretIn: two, second)
        #expect(saved()?.plainTitle(of: "b") == "bx y" && map.typing == "b", "the caret rests in this window")
        #expect(!map.isTitleOnItsWay, "and nothing is on its way: every keystroke is in the map and saved")
        type("z", in: second)
        (second.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        #expect(two.map.typing == nil && two.map.document.plainTitle(of: "b") == "bx yz")
        two.save()
        showBoth(two)
        // Whatever this view holds now is saved, as its delayed save would
        // save it, and each view reads the other.
        coordinator.save()
        showBoth(two)
        #expect(saved()?.plainTitle(of: "b") == "bx yz", "what was typed last, in the other window, stands")
        #expect(map.document.plainTitle(of: "b") == "bx yz" && map.textView.string == "bx\nyz", "and is shown where the caret rests")
        #expect(map.typing == "b" && window.firstResponder === map.textView, "the caret stays")
        #expect(two.map.document.plainTitle(of: "b") == "bx yz")
        #expect(two.map.canUndo, "and the window that typed it can still undo it")
    }

    @Test(arguments: [true, false])
    func twoCaretsRestingInATitleWithLineBreaksTypedInItSaveNothingMore(bold: Bool) async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        aLineBreakTyped(bold: bold, thenTheCaretIn: two, second)
        // The same in the other window, at the end of what was typed here
        // and so in its type: a letter, a line break, a letter.
        type("z", in: second)
        (second.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.insertLineBreak(_:)))
        type("w", in: second)
        two.save()
        showBoth(two)
        #expect(!map.isTitleOnItsWay && !two.map.isTitleOnItsWay, "at rest, neither holds anything its map has not")
        // Nobody types from here on. Each round is what the two views do by
        // themselves: a delayed save, and a look at what the library says.
        let start = try revision()
        var seen: [String] = []
        for _ in 0..<8 {
            coordinator.save()
            two.save()
            showBoth(two)
            seen.append(saved()?.plainTitle(of: "b") ?? "?")
        }
        #expect(savedRevision() == start, "with nobody typing the map comes to rest: \(seen)")
        #expect(seen.allSatisfy { $0 == "bx yz w" })
        #expect(map.textView.string == "bx\nyz\nw" && two.map.textView.string == "bx\nyz\nw")
        #expect(map.typing == "b" && two.map.typing == "b", "both carets stay")
    }

    @Test func threeViewsWithACaretInOneTitleComeToRest() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        let (three, third) = secondWindow()
        defer { third.close() }
        func showAll() {
            showBoth(two)
            three.show(noteID: note.id, editable: true, change: model.documentChange(for: note.id))
        }
        theSameTitleTyped(in: two, second)
        two.save()
        showAll()
        // The third window comes forward, and the title is typed in there too.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: third)
        three.map.select(["b"])
        three.map.perform(.editTitle)
        type("!", in: third)
        three.save()
        showAll()
        let start = try revision()
        for _ in 0..<6 {
            coordinator.save()
            two.save()
            three.save()
            showAll()
        }
        #expect(savedRevision() == start, "nothing more is saved")
        #expect(saved()?.plainTitle(of: "b") == "bxyz!")
        for view in [map, two.map, three.map] {
            #expect(view.textView.string == "bxyz!" && view.typing == "b")
        }
    }

    @Test func aLetterTypedAfterAnUndoInAnotherWindowGoesIntoWhatTheUndoLeft() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        theSameTitleTyped(in: two, second)
        (second.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        two.save()
        showBoth(two)
        #expect(map.textView.string == "bxyz" && map.typing == "b", "the caret rests here, in their title")
        // The other window undoes what it typed, and at once this window
        // comes forward and a letter is typed where the caret rests.
        two.map.perform(.undo)
        #expect(two.map.document.plainTitle(of: "b") == "bx")
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        #expect(map.textView.string == "bx", "the undo was handed over and is shown")
        type("!")
        two.save()
        showBoth(two)
        coordinator.save()
        showBoth(two)
        #expect(saved()?.plainTitle(of: "b") == "bx!")
        #expect(map.document.plainTitle(of: "b") == "bx!" && two.map.document.plainTitle(of: "b") == "bx!")
        // What the other window held to redo was for a map that has moved
        // on: it is dropped with its steps, and nothing more is saved.
        #expect(!two.map.canUndo && !two.map.canRedo)
        let start = try revision()
        coordinator.save()
        two.save()
        showBoth(two)
        #expect(savedRevision() == start)
        // Here the letter is one step, on the map as the undo left it.
        press(#selector(NSResponder.cancelOperation(_:)))
        map.undo()
        #expect(map.document.plainTitle(of: "b") == "bx" && !map.canUndo)
    }

    // MARK: A letter typed, and an undo, after another pane's bar was used

    @Test func aLetterTypedAfterAnotherPanesBarWasUsedKeepsWhatTheBarDid() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        beginTyping(in: "b")
        let text = try #require(typingIn)
        type(" at nine")
        // A button of the other pane's bar, which takes no keyboard, and at
        // once one more letter here.
        other.map.perform(.color(.pink))
        #expect(other.map.document.topics["d"]?.color == .pink)
        #expect(window.firstResponder === text, "the keyboard stays in this pane's title")
        type("!")
        #expect(map.document.topics["d"]?.color == .pink, "the other pane handed over before the letter went into the map")
        // The two delayed saves, in the order they were asked for, each
        // followed by what the views then do.
        other.save()
        showBoth(other)
        coordinator.save()
        showBoth(other)
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "b at nine!")
        #expect(kept.topics["d"]?.color == .pink, "the colour given from the other pane's bar is not lost")
        for view in [map, other.map] {
            #expect(view.document.plainTitle(of: "b") == "b at nine!" && view.document.topics["d"]?.color == .pink)
        }
        #expect(map.typing == "b" && window.firstResponder === text, "and the caret here stays")
    }

    @Test func aLetterTypedInATopicJustMadeAfterAnotherPanesBarWasUsedKeepsBoth() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        // A topic just made here, with the caret in it and nothing typed yet:
        // it is in no save, so the other pane's map has not got it.
        map.select(["b"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        let text = try #require(typingIn)
        other.map.perform(.color(.pink))
        #expect(other.map.document.topics[made] == nil)
        type("Ferry")
        #expect(map.typing == made && window.firstResponder === text, "the topic and its caret are still here")
        #expect(map.document.topics["d"]?.color == .pink)
        other.save()
        showBoth(other)
        coordinator.save()
        showBoth(other)
        let kept = try stored()
        #expect(kept.children(of: "b") == [made] && kept.plainTitle(of: made) == "Ferry")
        #expect(kept.topics["d"]?.color == .pink)
        #expect(other.map.document.plainTitle(of: made) == "Ferry")
        // The topic and its first title are still one step here.
        press(#selector(NSResponder.cancelOperation(_:)))
        map.undo()
        #expect(map.document.topics[made] == nil && map.document.topics["d"]?.color == .pink)
        #expect(!map.canUndo)
    }

    @Test func aViewNotYetToldOfAnothersSaveReadsItBeforeItChangesTheMap() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        beginTyping(in: "b")
        let text = try #require(typingIn)
        // The other pane's bar is used, and its delayed save is made. This
        // view has not been told of it yet when the next letter is typed
        // here: the window tells its views a moment after a save.
        other.map.select(["d"])
        other.map.perform(.color(.pink))
        other.save()
        type("x")
        #expect(map.document.topics["d"]?.color == .pink, "read before the letter went into the map")
        coordinator.save()
        showBoth(other)
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "bx" && kept.topics["d"]?.color == .pink)
        #expect(other.map.document.plainTitle(of: "b") == "bx" && other.map.document.topics["d"]?.color == .pink)
        #expect(map.typing == "b" && window.firstResponder === text)
        // And so for a command, with nothing typed: the same call.
        other.map.perform(.color(.teal))
        other.save()
        press(#selector(NSResponder.cancelOperation(_:)))
        map.select(["a"])
        map.perform(.checkbox)
        coordinator.save()
        showBoth(other)
        let last = try stored()
        #expect(last.topics["d"]?.color == .teal && last.topics["a"]?.check == .todo)
    }

    @Test func aTopicJustMadeHereGoesWhenAnotherPaneTakesTheKeyboardAndNothingElseIsLost() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        // A topic just made here, with the caret in it and nothing typed.
        map.select(["b"])
        map.perform(.addChild)
        let made = try #require(map.typing)
        // Add Child in the other pane's bar: its new topic takes the
        // keyboard, which ends the typing here in the middle of that, and
        // the empty topic here goes as the caret leaves it.
        other.map.perform(.addChild)
        let theirs = try #require(other.map.typing)
        #expect(map.typing == nil && map.document.topics[made] == nil)
        #expect(window.firstResponder === other.map.textView)
        type("Ferry")
        #expect(other.map.document.plainTitle(of: theirs) == "Ferry")
        // The delayed saves, in the order they were asked for.
        coordinator.save()
        showBoth(other)
        other.save()
        showBoth(other)
        let kept = try stored()
        #expect(kept.children(of: "d") == [theirs] && kept.plainTitle(of: theirs) == "Ferry")
        #expect(kept.children(of: "b").isEmpty && kept.topics[made] == nil, "the empty topic is nowhere")
        for view in [map, other.map] {
            #expect(view.document.plainTitle(of: theirs) == "Ferry" && view.document.children(of: "b").isEmpty)
        }
        #expect(other.map.typing == theirs && window.firstResponder === other.map.textView, "and the caret there stays")
        // There the topic and its title are still one step.
        (window.firstResponder as? TopicTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        other.map.undo()
        #expect(other.map.document.topics[theirs] == nil && !other.map.canUndo)
    }

    @Test func anUndoInATitleAfterAnotherPanesBarWasUsedKeepsWhatTheBarDid() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        beginTyping(in: "b")
        let text = try #require(typingIn)
        type("x")
        other.map.perform(.color(.pink))
        // Command-Z, as the keyboard sends it to the title being typed in.
        let commandZ = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            characters: "z", charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6)!
        let used = text.performKeyEquivalent(with: commandZ)
        #expect(used)
        #expect(map.document.plainTitle(of: "b") == "b", "the typing is undone")
        #expect(map.document.topics["d"]?.color == .pink, "on a map that has what the other pane did")
        other.save()
        showBoth(other)
        coordinator.save()
        showBoth(other)
        let kept = try stored()
        #expect(kept.plainTitle(of: "b") == "b" && kept.topics["d"]?.color == .pink)
        #expect(other.map.document.plainTitle(of: "b") == "b" && other.map.document.topics["d"]?.color == .pink)
    }

    @Test func typingInANoteAfterAnotherPanesBarWasUsedKeepsWhatTheBarDid() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let other = splitPanes()
        other.map.select(["d"])
        map.select(["b"])
        map.perform(.note)
        typeInNote("Ring")
        // The other pane's bar is used: this view hands over, which closes
        // its note. It is opened again at once and typed in.
        other.map.perform(.color(.pink))
        #expect(map.noteSheet == nil)
        map.perform(.note)
        typeInNote("!")
        #expect(map.document.topics["d"]?.color == .pink)
        other.save()
        showBoth(other)
        coordinator.save()
        showBoth(other)
        let kept = try stored()
        #expect(BoardDocument.plainText(of: kept.topics["b"]?.note ?? []) == "Ring!" && kept.topics["d"]?.color == .pink)
        for view in [map, other.map] {
            #expect(BoardDocument.plainText(of: view.document.topics["b"]?.note ?? []) == "Ring!")
            #expect(view.document.topics["d"]?.color == .pink)
        }
    }

    // MARK: One note, in two windows

    /// Type into the note with the keyboard in another window.
    private func typeInNote(_ string: String, in other: NSWindow) {
        for character in string {
            guard let view = other.firstResponder as? BlockTextView else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    @Test func aNoteLeftOpenGivesWayToALaterOneTypedInAnotherWindow() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        map.select(["b"])
        map.perform(.note)
        typeInNote("x")
        coordinator.save()
        showBoth(two)
        // The other window comes forward, and the same note is typed in
        // there and closed.
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        two.map.select(["b"])
        two.map.perform(.note)
        typeInNote("yz", in: second)
        two.map.closeNote()
        two.save()
        showBoth(two)
        coordinator.save()
        showBoth(two)
        #expect(saved().map { BoardDocument.plainText(of: $0.topics["b"]?.note ?? []) } == "xyz", "what was typed last stands")
        #expect(BoardDocument.plainText(of: map.document.topics["b"]?.note ?? []) == "xyz")
        #expect(two.map.canUndo, "and the window that typed it can still undo it")
    }

    @Test func aNoteTypedInTwoWindowsComesToRest() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        let (two, second) = secondWindow()
        defer { second.close() }
        map.select(["b"])
        map.perform(.note)
        typeInNote("x")
        coordinator.save()
        showBoth(two)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: second)
        two.map.select(["b"])
        two.map.perform(.note)
        typeInNote("yz", in: second)
        two.save()
        showBoth(two)
        let start = try revision()
        for _ in 0..<6 {
            coordinator.save()
            two.save()
            showBoth(two)
        }
        #expect(savedRevision() == start, "with nobody typing the map comes to rest")
        #expect(saved().map { BoardDocument.plainText(of: $0.topics["b"]?.note ?? []) } == "xyz")
        #expect(two.map.noteSheet != nil, "the note being typed in stays open")
    }

    @Test func aNoteLeftOpenGivesWayToALaterOneSavedElsewhere() async throws {
        defer { cleanUp() }
        try saveElsewhere(treeMap)
        show()
        map.select(["b"])
        map.perform(.note)
        let sheet = try #require(map.noteSheet)
        typeInNote("x")
        coordinator.save()
        // The same note, changed later by something that has what was typed here.
        var theirs = try stored()
        theirs.update(["b"]) { $0.note = noteBlocks("x and more") }
        try saveElsewhere(theirs.json)
        show()
        let after = try revision()
        coordinator.save()
        show()
        #expect(savedRevision() == after, "nothing is written back over it")
        #expect(saved().map { BoardDocument.plainText(of: $0.topics["b"]?.note ?? []) } == "x and more")
        #expect(map.noteSheet === sheet, "the sheet stays open")
        #expect(sheet.editor.document.blocks.map(\.text.string) == ["x and more"], "and shows the later note")
    }

    @Test func trashingTheNoteEndsTheTypingAndKeepsWhatWasTyped() async throws {
        try saveElsewhere(treeMap)
        show()
        map.select(["d"])
        map.perform(.addChild)
        type("Ferry")
        // Return makes the next topic, empty, with the caret in it.
        press(#selector(NSResponder.insertNewline(_:)))
        #expect(map.document.children(of: "d").count == 2)
        model.trash(note.id)
        show(editable: false)
        #expect(map.typing == nil)
        #expect(!map.isEditable)
        #expect(map.document.children(of: "d").count == 1, "the empty one is taken away")
        #expect(await wait { saved().map { titles(under: "d", in: $0) } == ["Ferry"] })
    }

    @Test func closingThePaneClosesTheMenuAndThePanel() async throws {
        try saveElsewhere(treeMap)
        show()
        var shown: [NSViewController] = []
        map.showPanel = { controller, _, _ in shown.append(controller) }
        map.select(["b"])
        map.perform(.label)
        let field = try #require(shown.last as? MapLabelField)
        map.openMenu()
        coordinator.leave()
        #expect(map.panelTargets == nil && map.menuItems == nil)
        // What the closed panel hands over afterwards is nobody's.
        field.field.stringValue = "late"
        field.commit()
        #expect(map.document.topics["b"]?.labels == [])
    }

    @Test func closingThePaneSavesWhatWasBeingTyped() async throws {
        try saveElsewhere(treeMap)
        show()
        beginTyping(in: "b")
        type("x")
        coordinator.leave()
        #expect(map.typing == nil)
        #expect(await wait { saved()?.plainTitle(of: "b") == "bx" })
        // Again, with the caret in an empty topic just made after another.
        show()
        map.select(["d"])
        map.perform(.addChild)
        type("Ferry")
        press(#selector(NSResponder.insertNewline(_:)))
        #expect(map.document.children(of: "d").count == 2)
        coordinator.leave()
        #expect(map.typing == nil)
        #expect(await wait { saved().map { titles(under: "d", in: $0) } == ["Ferry"] })
    }

    @Test func quittingSavesWhatWasBeingTyped() async throws {
        try saveElsewhere(treeMap)
        show()
        map.select(["d"])
        map.perform(.addChild)
        type("Ferry")
        press(#selector(NSResponder.insertNewline(_:)))
        await model.prepareToQuit()
        #expect(saved().map { titles(under: "d", in: $0) } == ["Ferry"], "saved, and not the empty topic after it")
        #expect(map.typing == nil)
    }

    // MARK: A topic's note

    private var inNote: BlockTextView? { window.firstResponder as? BlockTextView }

    private func typeInNote(_ string: String) {
        for character in string {
            guard let view = inNote else { return }
            view.insertText(String(character), replacementRange: view.selectedRange())
        }
    }

    @Test func aNoteBeingTypedIsSavedWithoutTheSheetClosing() async throws {
        try saveElsewhere(treeMap)
        show()
        map.select(["b"])
        map.perform(.note)
        let sheet = try #require(map.noteSheet)
        let text = try #require(inNote)
        typeInNote("Ring first")
        #expect(await wait { saved()?.topics["b"].map { BoardDocument.plainText(of: $0.note) } == "Ring first" })
        #expect(map.noteSheet === sheet && window.firstResponder === text, "saving does not close the note")
        // Another window's save elsewhere on the map leaves it open.
        var theirs = try stored()
        theirs.update(["d"]) { $0.color = .pink }
        try saveElsewhere(theirs.json)
        show()
        #expect(map.document.topics["d"]?.color == .pink && map.noteSheet === sheet)
    }

    @Test func closingThePaneAndQuittingCloseTheNoteAndSaveIt() async throws {
        try saveElsewhere(treeMap)
        show()
        map.select(["b"])
        map.perform(.note)
        typeInNote("x")
        coordinator.leave()
        #expect(map.noteSheet == nil)
        #expect(await wait { saved()?.topics["b"].map { BoardDocument.plainText(of: $0.note) } == "x" })
        // A topic just made, its note open and empty, is not saved.
        show()
        map.select(["d"])
        map.perform(.addChild)
        map.perform(.note)
        #expect(map.noteSheet != nil && map.document.children(of: "d").count == 1)
        await model.prepareToQuit()
        #expect(map.noteSheet == nil && map.document.children(of: "d").isEmpty)
        #expect(saved()?.children(of: "d").isEmpty == true)
    }

    @Test func trashingTheNoteClosesTheSheetAndANoteIsThenRead() async throws {
        try saveElsewhere(treeMap)
        show()
        map.select(["b"])
        map.perform(.note)
        typeInNote("Ring")
        model.trash(note.id)
        show(editable: false)
        #expect(map.noteSheet == nil)
        #expect(await wait { saved()?.topics["b"].map { BoardDocument.plainText(of: $0.note) } == "Ring" })
        map.select(["b"])
        map.perform(.note)
        #expect(map.noteSheet?.editor.isEditable == false)
    }

    // MARK: The note's name

    @Test func aNewMapTakesItsCentresFirstTitleAsItsName() async throws {
        #expect(note.title == MindMapCoordinator.defaultTitle)
        show()
        beginTyping(in: map.document.rootID)
        type("Lisbon trip")
        #expect(model.library.note(note.id)?.title == MindMapCoordinator.defaultTitle, "not while it is being typed")
        press(#selector(NSResponder.cancelOperation(_:)))
        #expect(await wait { model.library.note(note.id)?.title == "Lisbon trip" })
        // After that the two are separate.
        beginTyping(in: map.document.rootID)
        type(" in May")
        press(#selector(NSResponder.cancelOperation(_:)))
        await coordinator.flush()
        #expect(model.library.note(note.id)?.title == "Lisbon trip")
    }

    @Test func aCentreFirstTitledJustBeforeThePaneClosedStillNamesTheMap() async throws {
        show()
        beginTyping(in: map.document.rootID)
        type("Porto")
        // The pane goes with the caret still in the centre: the typing ends
        // inside the view update, and the rename waits until it is over.
        coordinator.leave()
        #expect(model.library.note(note.id)?.title == MindMapCoordinator.defaultTitle, "not inside the update")
        #expect(await wait { model.library.note(note.id)?.title == "Porto" })
        #expect(await wait { saved()?.plainTitle(of: map.document.rootID) == "Porto" })
    }

    @Test func aMapAlreadyNamedKeepsItsName() async throws {
        let namedMade = model.createNote(.mindMap, in: note.parentId, title: "Trip map")
        let named = try #require(namedMade)
        show(named)
        beginTyping(in: map.document.rootID)
        type("Lisbon")
        press(#selector(NSResponder.cancelOperation(_:)))
        await coordinator.flush()
        #expect(model.library.note(named.id)?.title == "Trip map")
        // A new map renamed by hand before its centre is typed keeps that name too.
        model.rename(note.id, to: "Holiday")
        show()
        beginTyping(in: map.document.rootID)
        type("Lisbon")
        press(#selector(NSResponder.cancelOperation(_:)))
        await coordinator.flush()
        #expect(model.library.note(note.id)?.title == "Holiday")
    }

    @Test func aLinkToANoteOpensItAndWithCommandBesideIt() throws {
        let pageMade = model.createNote(.page, in: note.parentId, title: "Trip plan")
        let page = try #require(pageMade)
        show()
        var opened: [(String, Bool)] = []
        coordinator.onOpen = { opened.append(($0, $1)) }
        coordinator.mindMap(map, open: AppLink(noteID: page.id, blockID: nil).url.absoluteString, beside: false)
        coordinator.mindMap(map, open: AppLink(noteID: page.id, blockID: "b1").url.absoluteString, beside: true)
        #expect(opened.map(\.0) == [page.id, page.id])
        #expect(opened.map(\.1) == [false, true])
        // Anything else is not the window's to open, and a script is never followed.
        coordinator.mindMap(map, open: "javascript:alert(1)", beside: false)
        #expect(opened.count == 2)
        #expect(model.pendingLink == nil)
    }
}
