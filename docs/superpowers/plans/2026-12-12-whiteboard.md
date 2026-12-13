# The Whiteboard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A whiteboard is a kind of note: an endless canvas of cards that hold real note content, links to notes, shapes, arrows that stay joined and pen strokes, which are selected, moved, sized, snapped, grouped, ordered, copied, undone and exported.

**Architecture:** In the library a whiteboard is a page underneath, told apart by a row in `whiteboards` (schema version 4), whose document is ProseMirror-shaped like any other and whose top-level nodes are the things on the board; the core already keeps, searches and copies nodes it does not know. In the app the board is a value (`BoardDocument`) with pure operations, geometry, snapping and history, shown by an AppKit canvas in a magnifying scroll view where every thing is a view in document order. A card's view holds the page of a real `BlockEditorController`, set up for a card.

**Tech Stack:** Rust 2024 (`core/`), rusqlite, UniFFI. Swift 6, AppKit, SwiftUI, TextKit 2, Swift Testing (`macos/`). No new crate and no new Swift package.

**Spec:** `docs/superpowers/specs/2026-12-12-whiteboard-design.md`

## Global Constraints

- Schema version 4 adds `whiteboards(note_id TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE) WITHOUT ROWID` and alters nothing. `V1` to `V3` are not edited. A whiteboard is stored with `notes.kind = 'page'`; the reported name is `"whiteboard"`.
- Node names: `boardCard`, `boardLink`, `boardShape`, `boardArrow`, `boardInk`. Attributes: `id`, `group`, `x`, `y`, `width`, `height`, `color`, `shape` (`rectangle`, `ellipse`, `diamond`), `noteId`, `from` and `to` (`{"item": id}` or `{"x":…, "y":…}`), `ends` (`end`, `both`, `none`), `points` (a flat array `[x, y, x, y, …]`). Colours: `gray`, `red`, `orange`, `yellow`, `green`, `teal`, `blue`, `purple`, `pink`; a card's colour may be `null`. Order of the nodes is back to front. A top-level node of any other type is kept in place and written back as it was.
- Numbers written are rounded to halves. A number that is not finite, or is missing, is read as 0, and a width under 40 as 40.
- Measures: a new card 320 wide, a sticky 200 square and `yellow`, a shape made by a click 160 by 100, a link 260 by 40, a stroke 3 wide, a card's padding 12, a copy 16 down and right, a nudge 1 and with Shift 10, snapping within 6 points on the screen, zoom 0.1 to 4 in steps of 1.25, 100 steps of undo, a picture of at most 8,000 pixels on a side at twice the size.
- Every thing on the board is a view of its own, in document order. None but the card being typed in takes a click: the canvas answers `hitTest` itself.
- A page's editor behaves exactly as before: every existing test passes unchanged. What a card needs is a setting chosen when the editor is made.
- No web view, no JavaScript. Tests never touch the system's clipboard, and no test or check reads a file of the owner's.
- The canvas handles the mouse in `mouseDown`, `mouseDragged` and `mouseUp`, with no loop of its own waiting for events, so that tests can put events to it.
- Swift commands need `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. After any change in `core/src`, run `macos/build-core.sh --host-only` before `swift test --package-path macos`.
- Commits end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.

## Review Focus

1. **A board written by something else**: a node type this version does not know, an arrow whose end names a thing that is not there, a card with no width, a number that is `NaN` or `1e300`, `points` of odd length, two things with one id. Opened without a crash; what is unknown is written back; an end that names nothing is a point. Test in Task 2.
2. **Deleting a thing that arrows join, and undoing it.** The arrows' ends become points where they were, and after Undo they are on the thing again. Test in Task 3.
3. **Copying part of what is joined and grouped**: an arrow whose other thing is not copied, one member of a group. The copy's arrow ends at a point, and the copy is in no group, or in a new one of its own with the other copies. Test in Task 3.
4. **A card being typed in when something else happens to the board**: it is saved, another window's save is read in, the note is trashed, the pane is closed, the app quits, Undo is chosen. What was typed is never lost, and never written over a change made elsewhere without that change having been shown. Test in Tasks 8 and 9.
5. **Keys that already mean something**: Escape, Command-Z, Command-D, Delete, the arrow keys and a bare letter, each with the caret in a card and with it not. A letter typed in a card never changes the tool, and Delete in a card never deletes the card. Test in Tasks 6 and 8.

---

## File structure

```
core/src/store/schema.rs, notes.rs; core/src/model.rs      V4, the kind, create and duplicate
core/tests/whiteboards.rs                                   (new)

macos/Sources/HeraclesApp/Whiteboard/                       (new folder)
  BoardDocument.swift          The things on a board, as values; reading and writing them
  BoardDocument+Editing.swift  What is done to them: add, remove, move, size, order, group, copy
  BoardGeometry.swift          Frames, where an arrow meets an edge, what is under a point
  BoardSnap.swift              Snapping, as arithmetic
  BoardInk.swift               Thinning a stroke, and its smooth path
  BoardHistory.swift           The steps to undo
  WhiteboardController.swift   The board in a pane: document, selection, tool, zoom, commands
  WhiteboardController+Pointer.swift   What the mouse does
  WhiteboardController+Keys.swift      What the keyboard does
  WhiteboardController+Cards.swift     Typing in a card
  WhiteboardCanvasView.swift   The canvas, its scroll view, and the views of the things
  WhiteboardCardView.swift          A card's view, holding an editor's page
  WhiteboardExport.swift       PDF and PNG
  WhiteboardCoordinator.swift  Loading, saving, another window's save
  WhiteboardNoteView.swift     The bar and the pane
macos/Sources/HeraclesApp/Editor/
  BlockEditorController.swift, BlockEditorView.swift, BlockTextView.swift    The card setting
macos/Sources/HeraclesApp/
  Workspace+Whiteboard.swift   (new) Commands from the menus to the pane with the keyboard
  NoteDetailView.swift, Commands.swift, RootView.swift, Workspace.swift, AppModel.swift
  SidebarView.swift, SidebarRows.swift, SidebarMenu.swift, SidebarOutline.swift
  Snapshot.swift, SelfTest.swift, WindowCheck.swift
macos/Tests/HeraclesAppTests/
  BoardDocumentTests.swift, BoardEditingTests.swift, BoardGeometryTests.swift, BoardSnapTests.swift,
  EditorCardSettingTests.swift, WhiteboardCanvasTests.swift, WhiteboardPointerTests.swift,
  WhiteboardKeyTests.swift, WhiteboardCardTests.swift, WhiteboardCoordinatorTests.swift,
  WhiteboardCommandTests.swift, WhiteboardExportTests.swift, WhiteboardLimitTests.swift   (new)
```

---

### Task 1: The kind, in the core and the sidebar

**Files:**
- Modify: `core/src/store/schema.rs`, `core/src/store/notes.rs`, `core/src/model.rs`, `SidebarView.swift`, `SidebarRows.swift`, `SidebarMenu.swift`, `Commands.swift`, `RootView.swift`, `Workspace.swift`
- Test: `core/src/store/schema.rs`, `core/tests/whiteboards.rs` (new), `SidebarRowsTests.swift`, `SidebarMenuTests.swift`, `WorkspaceTests.swift`

**Interfaces:**
- Produces: `NoteKind::Whiteboard` (`as_str` → `"page"`, `from_stored("whiteboard")`, `default_title` → `"New whiteboard"`). `create_note` with that kind makes the note, its row in `whiteboards` and the document `{"type":"doc"}`. `duplicate_note` copies the row. Swift: `NoteKind.whiteboard`, `symbol` → `"rectangle.3.group"`, `holdsNotes` → `false`; `SidebarMenuEntry` "New Whiteboard" (notebook) and "New Whiteboard Inside" after the to-do list's entries; File ▸ New Whiteboard and the toolbar's New ▸ Whiteboard call `workspace.createNote(.whiteboard)`.

- [ ] **Step 1: Write the failing tests.**

```rust
// schema.rs: THIRD = ["files", "note_files"]; a library made by V1..V3 at user_version 3 with a PDF note's rows
#[test] fn a_library_from_the_third_schema_comes_forward_with_everything_as_it_was()   // everything equal; user_version 4; whiteboards empty
// the two tests before it now expect whiteboards to be there and empty, and user_version 4
// core/tests/whiteboards.rs
#[test] fn a_whiteboard_is_made_like_a_note_and_stored_as_a_page()   // kind Whiteboard in create, get, list; raw notes.kind == "page"; get_document content == {"type":"doc"}, revision 1
#[test] fn its_cards_are_found_by_search_and_the_hit_says_whiteboard()
    // save_document of a doc with a boardCard holding a heading "Friday" and a taskItem "Book the ferry", and a boardShape → search "ferry" hits it, kind Whiteboard
#[test] fn what_the_core_does_not_know_is_kept_as_it_was()            // save then get: serde_json values equal, boardInk points and all
#[test] fn a_picture_in_a_card_is_recorded_as_used()                  // an image block with a data: URL inside a boardCard → moved to the image store; collect_unused_images(0) is empty
#[test] fn a_duplicate_is_a_whiteboard_with_the_same_things()
#[test] fn deleting_it_leaves_no_row_behind()                         // whiteboards count 0
#[test] fn markdown_export_writes_its_cards_text()
```
```swift
@Test func aWhiteboardHoldsNoNotes()          // SidebarRowsTests: !NoteKind.whiteboard.holdsNotes; symbol
@Test func whereAPageCanBeMadeAWhiteboardCanBe()   // SidebarMenuTests: a notebook's menu has "New Whiteboard"; a page's has "New Whiteboard Inside"; a whiteboard's has neither "Inside" entry
@Test func aNewWhiteboardOpensAndANoteMadeNextGoesBesideIt()   // WorkspaceTests
```

- [ ] **Step 2: Run** `cargo test`. Expected: fail to compile (`NoteKind::Whiteboard`).
- [ ] **Step 3: Implement.** `V4`; `NOTE_KIND` gains `WHEN EXISTS (SELECT 1 FROM whiteboards …) THEN 'whiteboard'`.
- [ ] **Step 4: Run** `cargo test`, `macos/build-core.sh --host-only`, `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat: a whiteboard is a kind of note`.

---

### Task 2: The things on a board, as values

**Files:**
- Create: `Whiteboard/BoardDocument.swift`, `BoardDocumentTests.swift`

**Interfaces:**
- Produces:

```swift
enum BoardColor: String, CaseIterable { case gray, red, orange, yellow, green, teal, blue, purple, pink }
enum BoardShape: String, CaseIterable { case rectangle, ellipse, diamond }
enum BoardHeads: String { case end, both, none }
enum BoardEnd: Equatable { case item(String), point(CGPoint) }
struct BoardItem: Equatable, Identifiable {
    var id: String
    var group: String?
    var kind: Kind
    enum Kind: Equatable {
        case card(frame: CGRect, color: BoardColor?, blocks: [JSONValue])   // frame.height is the least it may be; 0 fits the text
        case link(origin: CGPoint, width: CGFloat, noteID: String)
        case shape(frame: CGRect, shape: BoardShape, color: BoardColor)
        case arrow(from: BoardEnd, to: BoardEnd, heads: BoardHeads, color: BoardColor)
        case ink(points: [CGPoint], width: CGFloat, color: BoardColor)
        case unknown(JSONValue)
    }
}
struct BoardDocument: Equatable {
    var items: [BoardItem]                    // back to front
    init(items: [BoardItem] = [])
    init?(json: String)                       // nil when it is not a document at all
    var json: String
    func item(_ id: String) -> BoardItem?
    static func cardDocument(_ blocks: [JSONValue]) -> String   // {"type":"doc","content":blocks}, for a card's editor
    static func blocks(ofCardDocument json: String) -> [JSONValue]
}
```

- [ ] **Step 1: Write the failing tests:**

```swift
struct BoardDocumentTests {
    @Test func theSpecsExampleIsReadAndWrittenBackTheSame()    // the JSON in the spec → six items of the six kinds, in order; .json parses equal to it (JSONValue equality)
    @Test func anEmptyDocumentAndAPagesDocumentReadAsABoardWithNothingOnIt()   // {"type":"doc"} → []; a doc of one paragraph → one .unknown, written back
    @Test func whatIsNotADocumentIsNotABoard()                 // "nonsense", "[]", {"type":"page"} → nil
    @Test func numbersAreWrittenInHalves()                     // x 10.26 → 10.5; 3.0 written as 3
    @Test func aBoardWrittenBySomethingElseIsOpenedWithoutHarm()
        // unknown type kept in place; arrow to "nobody" → kept as .item("nobody") in the document (it is geometry that treats it as a point: Task 3);
        // a card with no width → 40; NaN and 1e300 → 0 and clamped to ±1e7; points of odd length lose the last; a second thing with an id already used gets a new id; an unknown colour is gray, and null for a card
    @Test func aCardsBlocksGoToAnEditorAndComeBack()           // cardDocument / blocks(ofCardDocument:) round trip; a document with no content → []
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter BoardDocumentTests`. Expected: fail to compile.
- [ ] **Step 3: Implement** over `JSONValue`. New ids are lowercase UUIDs.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): the things on a whiteboard, read and written`.

---

### Task 3: Geometry, and what is done to a board

**Files:**
- Create: `Whiteboard/BoardGeometry.swift`, `BoardDocument+Editing.swift`, `BoardSnap.swift`, `BoardInk.swift`, `BoardHistory.swift`; tests `BoardGeometryTests.swift`, `BoardEditingTests.swift`, `BoardSnapTests.swift`

**Interfaces:**
- Consumes: Task 2's types.
- Produces:

```swift
/// What only the views know: how tall each card's text is.
struct BoardLayout: Equatable { var cardHeights: [String: CGFloat] = [:] }
extension BoardDocument {
    func frame(of id: String, _ layout: BoardLayout) -> CGRect?          // a card: max(least height, text height + 24); an arrow and a stroke: what bounds them
    func ends(ofArrow id: String, _ layout: BoardLayout) -> (from: CGPoint, to: CGPoint)?
    func bounds(_ layout: BoardLayout) -> CGRect?                         // of everything; nil for an empty board
    func item(at point: CGPoint, _ layout: BoardLayout, reach: CGFloat) -> String?   // the frontmost
    func items(touching rect: CGRect, _ layout: BoardLayout) -> [String]
    func withGroups(_ ids: Set<String>) -> Set<String>                    // every member of every group touched

    mutating func add(_ item: BoardItem)                                  // in front
    mutating func remove(_ ids: Set<String>, _ layout: BoardLayout)       // arrows joined to them keep their ends, as points
    mutating func move(_ ids: Set<String>, by offset: CGSize)             // an arrow moves only its ends that are points
    mutating func resize(_ id: String, to frame: CGRect)                  // a card: width, and height as its least
    mutating func setColor(_ color: BoardColor?, of ids: Set<String>)     // nil only reaches cards; other things keep theirs
    mutating func bringToFront(_ ids: Set<String>); mutating func sendToBack(_ ids: Set<String>)   // keeping their order among themselves
    mutating func group(_ ids: Set<String>); mutating func ungroup(_ ids: Set<String>)
    mutating func setEnd(_ end: BoardEnd, ofArrow id: String, from: Bool)
    func copied(_ ids: Set<String>, _ layout: BoardLayout) -> BoardDocument   // what a copy carries: ends on things not copied become points
    mutating func paste(_ copy: BoardDocument, by offset: CGSize) -> Set<String>   // new ids, arrows and groups remapped among the copies
}
enum BoardGeometry {
    static func edge(of frame: CGRect, shape: BoardShape, toward point: CGPoint) -> CGPoint   // where the line from the middle to `point` leaves the outline
    static func distance(from point: CGPoint, toPolyline points: [CGPoint]) -> CGFloat
}
struct BoardGuide: Equatable { var isVertical: Bool; var position: CGFloat; var from: CGFloat; var to: CGFloat }
enum BoardSnap {
    static func move(_ moving: CGRect, among others: [CGRect], reach: CGFloat) -> (offset: CGSize, guides: [BoardGuide])
    static func edge(_ value: CGFloat, vertical: Bool, among others: [CGRect], reach: CGFloat) -> (value: CGFloat, guide: BoardGuide?)
}
enum BoardInk {
    static func thinned(_ points: [CGPoint], tolerance: CGFloat = 0.75) -> [CGPoint]     // Ramer, Douglas and Peucker; the two ends always kept
    static func path(_ points: [CGPoint]) -> CGPath                                       // through the middles of its segments, smooth
}
struct BoardHistory {
    static let limit = 100
    var canUndo: Bool { get }; var canRedo: Bool { get }
    mutating func record(_ before: BoardDocument)                       // clears what could be redone
    mutating func undo(from current: BoardDocument) -> BoardDocument?
    mutating func redo(from current: BoardDocument) -> BoardDocument?
    mutating func clear()
}
```

- [ ] **Step 1: Write the failing tests** (a few of each; names say the rule):

```swift
// BoardGeometryTests
@Test func aCardIsAsTallAsItsTextOrAsItWasPulled()
@Test func anArrowMeetsTheEdgeOfWhatItJoinsOnTheWayToItsMiddle()      // rectangle, ellipse and diamond, from each side and a corner
@Test func anEndThatNamesNothingIsWhereTheArrowWouldHaveBegun()       // .item("nobody") → treated as the point (0, 0), no crash; an arrow from a thing to itself has no length
@Test func theFrontmostThingUnderAPointIsFound()                      // overlapping card and shape; a stroke and an arrow within reach and beyond it; inside a hollow part of an ellipse's frame but outside the ellipse → not it
@Test func aBoxSelectsWhatItTouches()
// BoardEditingTests
@Test func deletingAThingLeavesItsArrowsWhereTheyWereAndUndoPutsThemBack()   // with BoardHistory
@Test func movingThingsMovesTheArrowsBetweenThemByFollowing()         // ends on things stay .item; a free end moves only if the arrow itself is moved
@Test func aCardIsSizedByItsWidthAndItsLeastHeight()
@Test func bringingToFrontAndSendingToBackKeepTheOrderAmongThoseMoved()
@Test func groupingGroupsMakesOneGroupAndASelectionTakesTheWholeGroup()
@Test func ungroupingLeavesNoGroupOfOne()
@Test func aCopyKeepsItsArrowsAndGroupsAmongItselfAndLetsGoOfTheRest() // Review Focus 3
@Test func pastingTwiceMakesThingsWithIdsOfTheirOwn()
@Test func colourReachesWhatHasOneAndNoColourOnlyCards()
@Test func aHundredStepsAreKeptAndANewStepEndsWhatCouldBeRedone()
// BoardSnapTests
@Test func anEdgeCatchesOnAnEdgeWithinReachAndNotBeyond()
@Test func middlesCatchOnMiddles()
@Test func theNearestOfTwoCatchesWins()
@Test func nothingToCatchOnMovesNothing()
@Test func aStrokeIsThinnedAndKeepsItsEnds()                          // 200 points on a line → 2; a corner is kept; fewer than 3 points come back as they are
```

- [ ] **Step 2: Run** the three suites. Expected: fail to compile.
- [ ] **Step 3: Implement.** All of it is arithmetic on values: no view, no clipboard.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a whiteboard's geometry, edits, snapping and history`.

---

### Task 4: The editor, set up for a card

**Files:**
- Modify: `Editor/BlockEditorController.swift`, `Editor/BlockEditorView.swift`, `Editor/BlockTextView.swift`
- Test: `EditorCardSettingTests.swift` (new)

**Interfaces:**
- Produces:
  - `enum EditorSetting { case page, card }`; `BlockEditorController.init(ids: BlockIDs = .random, setting: EditorSetting = .page)`; in `.card` the page is not put in the controller's scroll view.
  - On the controller: `var cardView: BlockEditorView { page }` is not needed: `page` is already readable in the module. New: `var onHeight: ((CGFloat) -> Void)?` (the page's height changed), `var onEscape: (() -> Bool)?` (asked after the slash menu and before the editor's own Escape; true means taken), `var outerUndo: BoardUndo?` where `struct BoardUndo { var canUndo: () -> Bool; var undo: () -> Void; var canRedo: () -> Bool; var redo: () -> Void }` (used when the editor has nothing of its own to undo or redo), `var floatingHost: (() -> NSView?)?` (where the slash menu is put, in place of the page).
  - `BlockEditorView` in `.card`: margins of 12, no space under the text, never made as tall as a scroll view it is not the document of, no handle.

- [ ] **Step 1: Write the failing tests** (the card's page inside a plain view, inside a flipped canvas that is the document of a scroll view of 900 by 700 with `allowsMagnification`, in a window off the screen):

```swift
@MainActor struct EditorCardSettingTests {
    @Test func aCardsPageIsAsTallAsItsTextAndNoTaller()          // one paragraph in a card 320 wide → height < 60, though the scroll view is 700 tall; three paragraphs → taller; onHeight was told
    @Test func aCardsTextRunsFromTwelvePointsInToTwelveFromTheOtherSide()   // the paragraph's text view: minX == 12, width == 296
    @Test func aPagesPageIsAsItWas()                              // .page: gutter 60, and at least as tall as its scroll view
    @Test func itIsTypedInAtHalfSizeTrueSizeAndTwice()            // magnification 0.5, 1, 2: caret in, type "x", the document has it, the page's height in its own points does not change with the zoom
    @Test func theHandleDoesNotShowInACard()                      // showHandle(at:) over a block leaves it hidden
    @Test func theSlashMenuIsPutWhereItIsToldAndNotInThePage()    // floatingHost gives a view: typing "/" shows the menu as a subview of that view, inside its bounds, under the caret in that view's coordinates; with no host it is in the page as before
    @Test func escapeIsOfferedAfterTheSlashMenuAndBeforeTheBlock() // "/" then Escape: menu closed, onEscape not asked; Escape again: onEscape asked and, answering true, the block is not selected
    @Test func undoGoesOutwardWhenTheCardHasNoneOfItsOwn()        // nothing typed: Command-Z calls outerUndo.undo, and the menu's Undo is offered when outerUndo.canUndo; after typing, Command-Z undoes the typing first
    @Test func puttingTheCaretInAVisibleCardDoesNotMoveTheCanvas() // the scroll view's origin is the same before and after select(.caret)
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter EditorCardSettingTests`. Expected: fail to compile.
- [ ] **Step 3: Implement.** The slash menu, with a host, is placed by converting the caret's rectangle to the host and kept inside the host's bounds.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass, the editor's existing tests unchanged.
- [ ] **Step 5: Commit** `feat(macos): the editor can be set up for a card`.

---

### Task 5: The canvas

**Files:**
- Create: `Whiteboard/WhiteboardController.swift`, `WhiteboardCanvasView.swift`, `WhiteboardCardView.swift`, `WhiteboardCanvasTests.swift`

**Interfaces:**
- Consumes: Tasks 2 to 4.
- Produces:

```swift
enum BoardTool: Equatable { case select, card, sticky, shape(BoardShape), arrow, pen }
@MainActor protocol WhiteboardHost: AnyObject {
    func whiteboardDidChange(_ board: WhiteboardController)
    func whiteboardDidFocus(_ board: WhiteboardController)
    func whiteboard(_ board: WhiteboardController, titleAndIconOf noteID: String) -> (title: String, icon: String?, symbol: String)?
    func whiteboard(_ board: WhiteboardController, open noteID: String, beside: Bool)
    var editorHost: BlockEditorHost? { get }          // what each card's editor is given: pictures, links, pasted HTML
}
@MainActor @Observable final class WhiteboardController: NSObject {
    let scrollView: NSScrollView                      // the view to put in a pane
    let canvas: WhiteboardCanvasView
    weak var host: WhiteboardHost?
    private(set) var document: BoardDocument
    private(set) var selection: Set<String>
    private(set) var editingCard: String?
    var tool: BoardTool
    var isEditable: Bool
    var color: BoardColor                             // of the next shape, arrow or stroke: gray to begin with
    var stickyColor: BoardColor                       // yellow to begin with
    var layout: BoardLayout { get }
    private(set) var zoom: CGFloat
    init(ids: @escaping () -> String = { UUID().uuidString.lowercased() })
    @discardableResult func load(json: String) -> Bool    // false when it is not a board; clears the history
    var json: String                                      // with the text of the card being typed in
    func change(_ work: (inout BoardDocument) -> Void)    // one step: recorded, shown, and the host told
    func select(_ ids: Set<String>)                       // whole groups
    func zoomIn(); func zoomOut(); func actualSize(); func zoomToFit()
    func zoom(to scale: CGFloat, around point: CGPoint?)
    func view(of id: String) -> NSView?
    var canUndo: Bool { get }; var canRedo: Bool { get }
    func undo(); func redo()
}
```
  - `WhiteboardCanvasView`: flipped; `hitTest` gives itself for every point but those in the card being typed in; draws the dots. Its subviews are the things' views in document order, then one view on top for the selection's outline and handles, the box, the guides and the outline of what an arrow would join.
  - `WhiteboardCardView`: owns a `BlockEditorController(setting: .card)`, loaded from the card's blocks; tells the controller its page's height.

- [ ] **Step 1: Write the failing tests** (the controller's scroll view in a window off the screen, 900 by 700; ids `"n1"`, `"n2"`, … from the test):

```swift
@MainActor struct WhiteboardCanvasTests {
    @Test func everyThingHasAViewInTheOrderOfTheDocument()      // load the spec's example: canvas.subviews (but the last) are its six things' views, back to front; a card's view holds a BlockEditorView showing its blocks
    @Test func aCardsViewIsWhereTheDocumentSaysAndAsTallAsItsText()   // frame origin and width from the document; height from layout; layout.cardHeights has it
    @Test func aStrokeLiesOverACardWhenItIsInFrontOfIt()        // the stroke's view is after the card's in subviews, and the two frames overlap
    @Test func anArrowsViewCoversBothItsEndsAndFollowsAMove()   // change { $0.move(...) } → the arrow's view frame now holds the new edge points
    @Test func viewsAreKeptWhenTheDocumentChangesAroundThem()   // after a change that adds one thing, a card's view is the same object and its editor too
    @Test func whatCanBeScrolledToIsEverythingAndAScreenRound()  // one card at (5000, 5000): the canvas's bounds hold it with 900 by 700 of room on every side; a card at (-3000, -2000) too: nothing is cut off
    @Test func theCanvasAnswersForEveryThingOnIt()              // canvas.hitTest(point in a card) === canvas; in empty canvas === canvas
    @Test func zoomStepsStopAtTheEndsAndFitShowsEverything()    // zoomIn ×40 → 4; zoomOut ×40 → 0.1; zoomToFit: every thing's frame is inside what is visible, and zoom ≤ 1
    @Test func aNewBoardOpensWithItsOriginInTheMiddle()         // empty board: the point (0, 0) is at the middle of what is visible
    @Test func anOldBoardOpensFittedAndNoCloserThanItsTrueSize() // a board 3,000 wide: all of it visible, zoom < 1; a board of one small card: zoom == 1
    @Test func aPinchIsFollowed()                               // the scroll view magnified by the system (set, then its end-of-magnify notification): zoom says the same, held to 0.1…4
    @Test func aBoardThatIsNotABoardIsNotLoadedAndTheOldOneStays()
    @Test func aChangeIsOneStepAndTheHostIsToldOnce()           // change → canUndo; undo → document as before, host told again; redo
    @Test func theJSONHasWhatIsBeingTypedInACard()              // a card's editor is typed in directly: json holds the new text before any save
    @Test func aBoardThatCannotBeChangedTakesNoChange()         // isEditable false: change does nothing, cards' editors are not editable
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardCanvasTests`. Expected: fail to compile.
- [ ] **Step 3: Implement.** The canvas's coordinates are the document's, shifted so that everything and a screen of room round it has a place: the controller keeps the shift, and `canvasPoint(_:)` / `boardPoint(_:)` convert. A shape, an arrow and a stroke draw in `draw(_:)`, in `NSColor`'s system colour of their name, the shape's inside at a tenth of it. A card: a rounded rectangle of the text's background colour, or a quarter of its colour over that, with a hairline edge and a shadow drawn, not a layer's. A link: icon and name in one line.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a whiteboard's canvas, with every thing a view`.

---

### Task 6: Selecting, moving, sizing, and the keyboard

**Files:**
- Create: `Whiteboard/WhiteboardController+Pointer.swift`, `WhiteboardController+Keys.swift`, `WhiteboardPointerTests.swift`, `WhiteboardKeyTests.swift`
- Modify: `WhiteboardCanvasView.swift`

**Interfaces:**
- Consumes: Task 5.
- Produces: on the controller: `func pointerDown(at point: CGPoint, modifiers: NSEvent.ModifierFlags, clicks: Int)`, `func pointerDragged(to point: CGPoint, modifiers: NSEvent.ModifierFlags)`, `func pointerUp(at point: CGPoint, modifiers: NSEvent.ModifierFlags)` (points in the board's coordinates; the canvas's `mouseDown`, `mouseDragged` and `mouseUp` call them); `private(set) var guides: [BoardGuide]`, `private(set) var box: CGRect?`; `func handle(at point: CGPoint) -> BoardHandle?` with `enum BoardHandle { case corner(top: Bool, left: Bool), side(BoardSide), arrowEnd(from: Bool) }`; `func keyDown(_ event: NSEvent) -> Bool`; `enum BoardCommand { case delete, selectAll, duplicate, copy, cut, paste, group, ungroup, bringToFront, sendToBack, color(BoardColor?), tool(BoardTool), undo, redo, zoomIn, zoomOut, actualSize, zoomToFit, exportPDF, exportPNG }`, `func perform(_ command: BoardCommand)`, `func canPerform(_ command: BoardCommand) -> Bool`; `var pasteboard: NSPasteboard` (the system's unless a test says otherwise); `static let pasteboardType = NSPasteboard.PasteboardType("com.heracles.notes.board")`. The canvas implements `copy:`, `cut:`, `paste:`, `selectAll:`, `delete:`, `undo:`, `redo:` and `validateUserInterfaceItem`.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct WhiteboardPointerTests {
    @Test func aClickSelectsShiftAddsAndTakesAwayAndEmptyCanvasSelectsNothing()
    @Test func aClickOnOneOfAGroupSelectsTheGroup()
    @Test func aClickOnTwoThingsThatOverlapSelectsTheOneInFront()
    @Test func aDragOnEmptyCanvasDrawsABoxAndSelectsWhatItTouches()   // box set while dragging, nil after; Shift adds to what was selected
    @Test func aDragOnASelectedThingMovesEverythingSelectedAndIsOneStep()   // one undo puts all back
    @Test func aDragOnAThingThatIsNotSelectedSelectsItAndMovesIt()
    @Test func aDragSnapsToAnotherThingsEdgeAndShowsTheLineAndCommandTurnsItOff()   // guides non-empty mid-drag, empty after; reach is 6 / zoom
    @Test func optionDragMovesACopyAndLeavesTheOriginal()
    @Test func aClickThatDoesNotMoveIsNotAStep()                  // canUndo false
    @Test func aCardsSideHandleSetsItsWidthAndItsBottomHandleItsLeastHeight()
    @Test func aShapeIsSizedByACornerAndKeepsItsProportionsWithShift()
    @Test func aThingIsNeverSizedSmallerThanFortyPoints()
    @Test func twoThingsSelectedHaveNoHandles()
    @Test func anArrowsEndIsDraggedOntoAThingAndOffIt()           // the thing it would join is outlined mid-drag
    @Test func aBoardThatCannotBeChangedIsSelectedInAndNotMoved()
    @Test func aDoubleClickOnALinkOpensItsNoteAndWithCommandBesideIt()   // the host is asked to open it; nothing on the board changes
    @Test func spaceHeldWithADragPansAndSelectsNothing()          // the visible origin moves by the drag; no box, no selection
    @Test func commandWithTheScrollWheelZoomsAboutThePointer()    // scrollWheel(with:) with Command: zoom changes and the board point under the pointer stays under it
}
@MainActor struct WhiteboardKeyTests {
    @Test func deleteRemovesWhatIsSelectedAndBackspaceToo()
    @Test func theArrowKeysNudgeByOneAndByTenWithShift()          // several presses in a row are one step
    @Test func aLetterChoosesItsTool()                            // v c s r o d a p; Escape → select, and with the select tool deselects
    @Test func theBracketsBringToFrontAndSendToBack()
    @Test func copyAndPastePutACopySixteenDownAndRight()          // through a pasteboard of the test's own; pasted things are selected; the pasteboard also has the cards' text as a string
    @Test func cutRemovesAndPasteElsewherePutsItInTheMiddleOfWhatIsVisible()   // a second controller with the same pasteboard
    @Test func duplicateIsACopyWithoutTheClipboard()              // the pasteboard is left as it was
    @Test func groupAndUngroupAndSelectAll()
    @Test func aCommandThatHasNothingToActOnCannotBePerformed()   // canPerform(.delete), .duplicate, .group (needs two), .ungroup (needs a group), .paste (needs something on the pasteboard), .undo
    @Test func colourSetsTheSelectionAndWhatIsMadeNext()          // a sticky selected: .color(.pink) sets it and stickyColor; a shape: color
}
```

- [ ] **Step 2: Run** the two suites. Expected: fail to compile.
- [ ] **Step 3: Implement.** A press decides what the drag is: on a handle, a resize or an arrow's end; on a thing, a move (after 3 points of travel on the screen); on nothing, a box. The document is changed as the drag goes and the step is recorded once, at the press, and thrown away if nothing changed.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): select, move, size, snap, copy and group on a whiteboard`.

---

### Task 7: The tools that make things

**Files:**
- Modify: `WhiteboardController+Pointer.swift`, `WhiteboardCanvasView.swift`
- Test: `WhiteboardPointerTests.swift`

**Interfaces:**
- Consumes: Task 6's pointer calls, Task 3's `BoardInk`.
- Produces: with a tool other than `.select`, a press and drag make a thing. `private(set) var joinTarget: String?` (what an arrow being drawn would join).

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func theCardToolMakesACardAtAClickAndAsWideAsADrag()      // click → 320 wide at the point, selected, tool back to .select; drag 500 wide → 500
@Test func theStickyToolMakesAYellowSquare()                     // 200 by 200, stickyColor
@Test func aShapeIsMadeByADragOrAtItsUsualSizeByAClick()         // in the current colour; a drag up and left gives a frame the right way round
@Test func anArrowIsDrawnFromOneThingToAnotherAndJoinsThem()     // .item both ends; joinTarget set mid-drag over a thing, nil over nothing
@Test func anArrowLetGoOnNothingEndsAtAPoint()
@Test func anArrowTooShortToSeeIsNotMade()                       // a click with the arrow tool makes nothing, and is not a step
@Test func thePenDrawsAStrokeThinnedWhenItIsLiftedAndStaysThePen()
@Test func aDoubleClickOnEmptyCanvasMakesACard()                 // with the select tool
@Test func eachThingMadeIsOneStep()
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardPointerTests`. Expected: the new tests fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): cards, stickies, shapes, arrows and the pen are made on the canvas`.

---

### Task 8: Typing in a card

**Files:**
- Create: `Whiteboard/WhiteboardController+Cards.swift`, `WhiteboardCardTests.swift`
- Modify: `WhiteboardCardView.swift`, `WhiteboardCanvasView.swift`, `WhiteboardController+Pointer.swift`, `WhiteboardController+Keys.swift`

**Interfaces:**
- Consumes: Task 4's card setting, Task 5's card view.
- Produces: `func beginEditing(_ cardID: String, at point: CGPoint? = nil)`, `func endEditing()`; `var floatingView: NSView` (a floating subview of the scroll view, not magnified, where the slash menu goes). A card made by a tool is typed in at once.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct WhiteboardCardTests {
    @Test func aDoubleClickOnACardPutsTheKeyboardInItsText()        // editingCard set; the window's first responder is a BlockTextView of that card; canvas.hitTest inside the card is no longer the canvas
    @Test func returnWithOneCardSelectedPutsTheCaretAtItsEnd()
    @Test func whatIsTypedIsInTheBoardsJSONAndTheHostIsTold()
    @Test func escapeEndsTheTypingAndLeavesTheCardSelected()        // first responder is the canvas again
    @Test func aClickElsewhereEndsTheTypingToo()
    @Test func allThatWasTypedIsOneStepOfTheBoardsOnceTheCaretHasLeft()   // type, escape, undo → the card's text as before; redo → back
    @Test func commandZInACardUndoesTheTypingAndThenTheBoard()      // move the card, begin editing, type: Command-Z twice undoes the typing then the move
    @Test func aLetterTypedInACardDoesNotChangeTheTool()            // Review Focus 5: "p" typed is text
    @Test func deleteInACardDeletesTextAndNotTheCard()
    @Test func theCardGrowsAsItIsTypedInAndItsArrowFollows()        // Return ×5: layout height up; the arrow joined to its bottom edge ends lower
    @Test func aCardWithNoTextKeepsItsLeastHeight()
    @Test func theSlashMenuIsAboveTheCanvasAndNotMagnified()        // zoom 2, type "/": the menu is in floatingView, its width is its fitting width
    @Test func aCardMadeByTheToolIsTypedInAtOnce()
    @Test func undoWhileTypingThatRemovesTheCardEndsTheTyping()     // make a card (typing), Command-Z past its text: the card is gone, editingCard nil, nothing crashes
    @Test func aBoardThatCannotBeChangedIsNotTypedIn()
    @Test func aCheckboxInACardCanBeTickedOnlyWhileItIsTypedIn()    // a click on a card not being typed in selects it and changes nothing in it
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardCardTests`. Expected: fail to compile.
- [ ] **Step 3: Implement.** Beginning to type notes the card's blocks as they are; ending compares, and if they differ records one step holding the board as it was before the typing. A card's editor is editable only while it is the one being typed in. The double-click that begins the typing puts the caret at the end of the block under the click.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a card on a whiteboard is typed in with the real editor`.

---

### Task 9: The board in a pane, saved

**Files:**
- Create: `Whiteboard/WhiteboardCoordinator.swift`, `WhiteboardNoteView.swift`, `WhiteboardCoordinatorTests.swift`
- Modify: `NoteDetailView.swift`, `AppModel.swift`, `Workspace.swift`, `EditorCoordinator.swift`

**Interfaces:**
- Consumes: Task 5's controller and host protocol; `model.document(for:)`, `model.saveDocument`, `model.documentChange(for:)`.
- Produces: `@MainActor final class WhiteboardCoordinator: NSObject, WhiteboardHost` with `let board: WhiteboardController`, `let coordinatorID: String`, `init(model: AppModel)`, `func show(noteID: String, editable: Bool, change: DocumentChange?)`, `func save()`, `func saveAfterUpdate()`, `func flush() async`; `protocol Flushable: AnyObject { func flush() async }` which it and `EditorCoordinator` are, and which `AppModel.register` takes; `struct WhiteboardNoteView: View { init(note: Note, workspace: Workspace, leafID: String) }`; `Workspace.boardPlaces: [String: BoardPlace]` with `struct BoardPlace: Equatable { var origin: CGPoint; var zoom: CGFloat }`. Each card's editor gets pictures, links and pasted HTML from an `EditorCoordinator`-like host the coordinator owns (the picture cache and loader are shared with pages: move them where both can use them).

- [ ] **Step 1: Write the failing tests** (a real core in a throwaway folder):

```swift
@MainActor struct WhiteboardCoordinatorTests {
    @Test func aBoardIsShownFromTheLibraryAndOpeningItSavesNothing()
    @Test func aChangeIsSavedAThirdOfASecondLaterWithTheCoordinatorsNameOnIt()   // revision up by one; documentChange.origin == coordinatorID
    @Test func whatIsTypedInACardIsSavedAndFoundBySearch()
    @Test func anotherWindowsSaveIsReadInAndTheHistoryIsDropped()        // saveDocument from "elsewhere"; show(change:) → the board has it; canUndo false
    @Test func aSaveFromElsewhereDoesNotReplaceWhatIsBeingChangedHere()  // dirty here: show(change:) keeps this one, and save() then writes this one
    @Test func theCardBeingTypedInKeepsItsCaretWhenSomethingElseChanged() // elsewhere a shape is added while not dirty here: after show, editingCard is the same and the first responder is still in it
    @Test func leavingTheBoardSavesWhatWasNotSaved()                     // show(another note) → the first is saved; flush() too
    @Test func aBoardInTheTrashIsShownAndCannotBeChanged()
    @Test func itsOwnSaveIsNotReadBackIn()
    @Test func aLinkShowsItsNotesNameAndFollowsARename()                 // host answers from the library; a note that is gone is "Missing note"
    @Test func aPicturePastedInACardIsKeptInTheImageStore()
    @Test func theAppWaitsForABoardWhenItQuits()                         // model.flushEditors() saves a board that is dirty
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardCoordinatorTests`. Expected: fail to compile.
- [ ] **Step 3: Implement** by the rules `EditorCoordinator` has, which is the model for all of it. `NoteDetailView` shows `WhiteboardNoteView` for `.whiteboard`, as wide as the pane. The view's bar comes in Task 10: here it is the canvas alone. The place (scroll and zoom) is written to `workspace.boardPlaces[note.id]` and put back.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a whiteboard opens in a pane and is saved like a page`.

---

### Task 10: The bar and the menus

**Files:**
- Create: `Workspace+Whiteboard.swift`, `WhiteboardCommandTests.swift`
- Modify: `WhiteboardNoteView.swift`, `Commands.swift`, `Workspace.swift`

**Interfaces:**
- Consumes: Task 6's `BoardCommand`, `perform`, `canPerform`; Task 9's view.
- Produces: `struct WhiteboardState: Equatable { var tool: BoardTool; var can: Set<String>; var zoom: CGFloat }` (`can` holds the names of the commands that can be performed), `Workspace.whiteboardState: WhiteboardState?` (of the pane with the keyboard, `nil` when it shows no whiteboard), `Workspace.send(_ command: BoardCommand)`, `Workspace.whiteboardRequest: (count: Int, command: BoardCommand?)`; `BoardCommand.name: String`. Menus: a Whiteboard menu (Select, Card, Sticky Note, Rectangle, Ellipse, Diamond, Arrow, Pen; Duplicate, Command-D; Group, Command-G; Ungroup, Shift-Command-G; Bring to Front; Send to Back; Colour ▸ the nine and None), View ▸ Zoom In (Command-=), Zoom Out (Command--), Actual Size (Command-0), Zoom to Fit (Command-9), File ▸ Export Whiteboard as PDF… and as PNG…. Note ▸ Duplicate has Command-D only while `whiteboardState` is `nil`.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct WhiteboardCommandTests {     // a Workspace, a real core, a WhiteboardCoordinator shown for the open board
    @Test func theWindowKnowsTheStateOfTheBoardWithTheKeyboard()    // nil with a page open; with a board: tool .select, can holds "selectAll" and not "delete"; after selecting: "delete", "duplicate"
    @Test func aCommandSentReachesTheBoardInTheFocusedPane()        // send(.tool(.pen)) → the board's tool; send(.duplicate) with a selection → one more thing
    @Test func aCommandSentWithNoBoardOpenDoesNothing()
    @Test func commandDBelongsToTheBoardWhileOneHasTheKeyboard()    // HeraclesCommands.duplicatesTheNote(whiteboardState) is false with a board, true without
    @Test func everyCommandHasANameOfItsOwn()
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardCommandTests`. Expected: fail to compile.
- [ ] **Step 3: Implement.** The bar: the six tools (Shape is a menu of three), a swatch that is a menu of the colours, zoom out, the zoom as a percentage, zoom in, and fit; all disabled for a board in the trash except the zoom. The view tells the workspace its state when it changes and it has the keyboard, and answers `whiteboardRequest` when its pane is the focused one. The export items call Task 12's panels: until then they are in the menu and do nothing.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a whiteboard's bar, its menu, and zoom in View`.

---

### Task 11: What is dropped on a board and pasted from elsewhere

**Files:**
- Modify: `WhiteboardCanvasView.swift`, `WhiteboardController+Keys.swift`, `SidebarOutline.swift`
- Test: `WhiteboardKeyTests.swift`, `WhiteboardCanvasTests.swift`, `SidebarOutlineTests.swift`

**Interfaces:**
- Produces: the canvas takes drags of `.sidebarNote` and of picture files (`.fileURL`); `func drop(noteID: String, at point: CGPoint)`, `func drop(pictures files: [URL], at point: CGPoint)`; paste with nothing of the board's own on the pasteboard makes a card from HTML, text or a picture. The sidebar's drag allows `.copy` as well as `.move` inside the app.

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func aNoteDroppedOnABoardBecomesALinkWhereItWasLetGo()      // one step; the link's noteID; a note that is the board itself is not taken
@Test func aPictureFileDroppedBecomesACardHoldingThePicture()     // through the editor host's storeImage; a file that is no picture is not taken
@Test func textPastedFromElsewhereBecomesACard()                  // .string "one\ntwo" → a card with two paragraphs, in the middle of what is visible, selected
@Test func richTextPastedIsConvertedByTheCore()                   // .html through the host's documentFromHTML
@Test func aPicturePastedBecomesACardHoldingIt()                  // .png
@Test func pasteIsOfferedForWhatABoardTakes()                     // validateUserInterfaceItem: a picture alone, text alone, the board's own type; not something unknown
@Test func aNoteDraggedInTheSidebarStillMovesThere()              // SidebarOutlineTests: the existing move, and the source now allows a copy to another view of the app
```

- [ ] **Step 2: Run** the suites. Expected: the new tests fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): notes and pictures are dropped on a whiteboard, and text is pasted as a card`.

---

### Task 12: Export

**Files:**
- Create: `Whiteboard/WhiteboardExport.swift`, `WhiteboardExportTests.swift`
- Modify: `Workspace+Whiteboard.swift`, `WhiteboardNoteView.swift`

**Interfaces:**
- Produces: on the controller: `func pdfData(margin: CGFloat = 40) -> Data?`, `func pngData(margin: CGFloat = 40, scale: CGFloat = 2, limit: CGFloat = 8_000) -> Data?` (`nil` for an empty board); `Workspace.exportActiveWhiteboard(as: BoardExport, to: URL) -> Bool` with `enum BoardExport { case pdf, png }`, and the two save panels.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct WhiteboardExportTests {
    @Test func thePDFIsOnePageTheSizeOfTheBoardAndAMargin()        // PDFDocument(data:): one page; its size is bounds + 80 each way
    @Test func thePDFsTextIsText()                                 // the page's string holds a card's words
    @Test func thePictureIsTwiceTheSizeAndNoMoreThanTheLimit()     // NSBitmapImageRep: pixelsWide == 2 × (bounds.width + 80); a board 10,000 wide → 8,000 pixels wide, the height in proportion
    @Test func whatIsSelectedIsNotDrawnAsSelected()                // with a thing selected, the PDF's string and the picture are the same as with nothing selected (compare the PNG's bytes)
    @Test func anEmptyBoardExportsNothing()
    @Test func theZoomAndTheScrollDoNotChangeWhatIsExported()
    @Test func theWindowExportsTheBoardThatIsOpen()                // exportActiveWhiteboard writes the file; false with a page open
}
```

- [ ] **Step 2: Run** `swift test --package-path macos --filter WhiteboardExportTests`. Expected: fail to compile.
- [ ] **Step 3: Implement** with the canvas's own drawing: `dataWithPDF(inside:)` over the board's bounds with the selection's view hidden, and for the picture a bitmap the canvas is drawn into.
- [ ] **Step 4: Run** `swift test --package-path macos`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a whiteboard is exported as a PDF or a picture`.

---

### Task 13: The size measured, the app checked, the record brought up to date

**Files:**
- Create: `WhiteboardLimitTests.swift`
- Modify: `Snapshot.swift`, `SelfTest.swift`, `WindowCheck.swift`, `macos/window-check.sh` (its comment), `README.md`, `docs/status.md`, `CHANGELOG.md`, `BUILDING.md`

- [ ] **Step 1: Write the measuring test:**

```swift
@MainActor struct WhiteboardLimitTests {
    /// 200 cards of a heading, a paragraph and three checklist items, 50 arrows between them, and 500 strokes of 30 points.
    @Test func aBoardOfTwoHundredCardsOpensSavesAndMovesInTime() throws {
        // Measure: load(json:) with layout; .json; saveDocument through a real core; a drag of one card by 20 steps (per step); a letter typed in a card; zoomToFit.
        // Print the numbers. Expect json + save < 0.05 s built for release (< 0.4 s otherwise), a step of a drag and a typed letter < 0.016 s (< 0.15 s), opening < 3 s.
    }
}
```

- [ ] **Step 2: Run** it built for testing and for release (`swift test -c release -Xswiftc -enable-testing --package-path macos --filter WhiteboardLimitTests`). Expected: pass, printing the numbers. If the release numbers miss, find the largest board that meets them, and say that size in the record: the app does not stop a board growing.
- [ ] **Step 3: The app.** `Snapshot.fill` makes a whiteboard "Trip board" with two cards (one with a checklist, one sticky), a link to "Trip plan", a shape behind them, an arrow between the cards and a stroke; `drawWhiteboard` writes `whiteboard` (a card selected, at true size), `whiteboard-dark` (at half size, with a card being typed in) and `whiteboard-zoomed` (twice the size). `SelfTest` makes a board through the core, shows it with a coordinator in a window, makes a card with the tool, types in it, sees it saved and found by search, moves it and undoes the move, and exports a PDF whose text holds what was typed. `WindowCheck` checks that File has New Whiteboard and the two exports, that there is a Whiteboard menu with its items and View has the four zooms, that a new whiteboard opens in a pane holding a canvas, that a card made and typed in through the pane's controller is saved, and that a note put to the canvas as a drop becomes a link.
- [ ] **Step 4: Run everything.** `cargo test`; `macos/build-app.sh --host-only`; `swift test --package-path macos`; `--self-test`; `--snapshot <scratch folder>` and look at the three pictures; `macos/window-check.sh`. Expected: all pass, and the pictures show a board that sits with the rest of the app.
- [ ] **Step 5: The record.** `README.md`: Features gains the whiteboard, the structure names the folder. `docs/status.md`: what is built; the calls made (from the spec, with the second reader's five); the fourth schema; what is not built (the spec's list); under Not verified exactly what was and was not tried, with the measured numbers. `CHANGELOG.md`: `[Unreleased]`. `BUILDING.md`: the self-test, snapshot and window check paragraphs, and the limit test's command.
- [ ] **Step 6: Commit** `test(macos): a whiteboard measured, and one in the self-test, the snapshot and the window check`, then `docs: record the whiteboard`.
