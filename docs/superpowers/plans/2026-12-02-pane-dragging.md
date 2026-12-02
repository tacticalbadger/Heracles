# Pane Dragging Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A pane or a tab can be dragged to any side of any pane or group of panes, or into a pane, with the landing place shown.

**Architecture:** The layout tree (`PaneTree`, a value) learns what a drag is, where it can land and what a drop does. A plain function turns a point in a pane into a landing place. The window's `Workspace` holds the drag in flight. Over each pane's note, only while a drag is in flight, lies an AppKit view that takes the drop through `NSDraggingDestination`, which a test can call. The tint is SwiftUI's and takes no events.

**Tech Stack:** Swift 6, SwiftUI, AppKit (`NSDraggingDestination`, `NSViewRepresentable`), Swift Testing. No change in `core/`. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-02-pane-dragging-design.md`

## Global Constraints

- `PaneTree`, `PaneNode`, `PaneSplit` and `PaneLeaf` keep their stored properties: a layout saved by 0.5.2 decodes, and one saved now decodes in 0.5.2.
- `PaneTree.split`, `moveTab`, `closeLeaf`, `closeTab`, `setRatios` keep their behaviour. Every test in `PaneTreeTests.swift` and `WorkspaceTests.swift` passes unchanged.
- `TabDrag` and its text (`heracles-tab:<leaf>|<note>`) stay. A pane's text is `heracles-pane:<leaf>`.
- Nothing lies over a pane unless `Workspace.paneDrag` is not nil.
- The edge of a pane that leads to a side is `0.3` of its width or height. A group's band is `24` points, and all bands together at most half of that edge.
- Swift commands need `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- Commits end with `Co-Authored-By: Claude <noreply@anthropic.com>`.

## Review Focus

1. A drag that ends with no drop (let go over the sidebar, Escape): nothing is left over the panes. Test in Task 3; in the running app in Task 5.
2. A pane moved beside a group that holds it, so that the group's split is gone once the pane has left it. Test in Task 1.
3. A drop that names a pane, a split or a note that is not there (closed during the drag, or a drag from another window). Test in Task 1.
4. Nine panes in a row: dragging a divider never gives a pane a negative share. Test in Task 1.
5. A layout as 0.5.2 saved it still decodes. Test in Task 1.

---

### Task 1: The tree takes a drop

**Files:**
- Modify: `macos/Sources/HeraclesApp/PaneTree.swift`
- Test: `macos/Tests/HeraclesAppTests/PaneDropTests.swift` (new)

**Interfaces:**
- Produces:
  - `public enum PaneDrag: Equatable, Sendable { case tab(leafID: String, noteID: String); case pane(leafID: String) }` with `var leafID: String`, `init?(text: String)`, `var text: String`
  - `public enum PaneDropPlace: Equatable, Sendable { case tabs(leafID: String, index: Int?); case beside(nodeID: String, side: SplitTarget) }`
  - `PaneTree.accepts(_ drag: PaneDrag, at place: PaneDropPlace) -> Bool`
  - `@discardableResult mutating PaneTree.drop(_ drag: PaneDrag, at place: PaneDropPlace) -> Bool`
  - `PaneTree.groups(around leafID: String, on side: SplitTarget) -> [String]`: the pane's own id first, then the id of each split laid out the other way whose edge on that side is the pane's edge, outward
  - `PaneSplit.resized(_ ratios: [Double], divider index: Int, by moved: Double) -> [Double]` (static), and `PaneSplit.smallestShare = 0.12`, `PaneSplit.dividerThickness: CGFloat = 5`

- [ ] **Step 1: Write the failing tests** in `PaneDropTests.swift`, with the `shape` helper from `PaneTreeTests.swift` copied in (it is private there). Trees are built with `open` and `split`. Each test names the tree before and after:

  - `aPaneGoesAcrossTheBottomOfTwoSideBySide`: `h[(a*) h[(b*) (c*)]]`, drop `.pane(c)` at `.beside(root, .down)` → `v[h[(a*) (b*)] (c*)]`; ratios of the root `[0.5, 0.5]`; focus is c's pane, which kept its id.
  - `aPaneBesideAPaneInARowJoinsTheRow`: `h[(a*) (b*)]` and `v`-split pane c under b (`h[(a*) v[(b*) (c*)]]`), drop `.pane(c)` at `.beside(a, .left)` → `h[(c*) (a*) (b*)]`, ratios `[0.25, 0.25, 0.5]`.
  - `aPaneBesideAPaneAcrossTheRowMakesASplit`: `h[(a*) (b*) ...]` built flat by drops; drop `.pane(b)` at `.beside(a, .down)` → `v[(a*) (b*)]` inside the row, or alone when the row is gone.
  - `aPaneDroppedInAPaneJoinsItsTabs`: `h[(a* x) (b y*)]`, drop `.pane(second)` at `.tabs(first, nil)` → `(a x b y*)`; with an index `1` → `(a b y* x)`; a note both hold is not doubled.
  - `aTabBesideAPaneGetsAPaneOfItsOwn`: `(a b*)`, drop `.tab(leaf, b)` at `.beside(leaf, .right)` → `h[(a*) (b*)]`, focus on the new pane.
  - `aTabThatWasItsPanesLastClosesThePane`: `h[(a*) (b*)]`, drop `.tab(second, b)` at `.beside(first, .up)` → `v[(b*) (a*)]`.
  - `aTabInThePaneIsMovedAsBefore`: `.tab` at `.tabs(leaf, 0)` equals `moveTab(..., at: 0)`.
  - `aPaneBesideAGroupThatHoldsIt` (Review Focus 2): `v[h[(a*) (b*)] (c*)]`, drop `.pane(b)` at `.beside(<the h split>, .left)` → `v[h[(b*) (a*)] (c*)]`; and `h[(a*) (b*)]`, drop `.pane(a)` at `.beside(root, .down)` → `v[(b*) (a*)]`.
  - `whatWouldChangeNothingIsRefused`: `.pane(a)` at `.beside(a, side)` for every side, `.pane(a)` at `.tabs(a, nil)`, the only pane at `.beside(root, .left)`, a pane's only tab at `.beside(itsPane, .right)`, `h[(a*) (b*)]` with `.pane(a)` at `.beside(b, .left)`: `accepts` is false, `drop` returns false, the tree is equal to what it was.
  - `aDropThatNamesWhatIsNotThereIsRefused` (Review Focus 3): unknown leaf, unknown node, a note the pane does not hold: false, tree unchanged.
  - `theGroupsAPaneIsAtTheEdgeOf`: for `v[h[(a) (b)] (c)]`: `groups(around: a, on: .down)` → `[a, <h>]`? No: a's bottom edge is the h split's bottom edge, and h is laid out the other way → `[a, h]`; the root runs the same way as `.down` and h is not its last child → stops. `groups(around: a, on: .left)` → `[a, root]` (h runs the same way and a is its first: h is passed over; root is laid out the other way). `groups(around: b, on: .left)` → `[b]`. `groups(around: c, on: .down)` → `[c]`. `groups(around: c, on: .right)` → `[c, root]`. A pane alone: `[itself]` on every side.
  - `aDividerNeverLeavesAPaneLessThanNothing` (Review Focus 4): `resized([0.5, 0.5], divider: 0, by: 0.6)` → `[0.88, 0.12]`; by `-0.6` → `[0.12, 0.88]`; nine equal shares, divider 3, by `0.5` → every share > 0, shares 3 and 4 still add up to `2/9`, the rest untouched; an index out of range returns the ratios as given.
  - `aLayoutSavedBy052IsRead` (Review Focus 5): the literal JSON below decodes to `h[(a*) (b*)]` with the second pane focused, and encoding a tree gives exactly the top-level keys `root` and `focusedLeafID`.

    ```json
    {"root":{"split":{"_0":{"id":"s","axis":"horizontal","children":[{"leaf":{"_0":{"id":"l1","tabs":["a"],"activeTab":"a"}}},{"leaf":{"_0":{"id":"l2","tabs":["b"],"activeTab":"b"}}}],"ratios":[0.5,0.5]}}},"focusedLeafID":"l2"}
    ```

  - `aDragIsCarriedAsText`: `PaneDrag(text: PaneDrag.pane(leafID: "l").text) == .pane(leafID: "l")`; a tab's text equals `TabDrag(leafID:noteID:).text` and reads back; `"some text"` and a card's text read as nil.

- [ ] **Step 2: Run** `swift test --package-path macos --filter PaneDropTests`. Expected: does not compile (`PaneDrag` is not defined).

- [ ] **Step 3: Implement** in `PaneTree.swift`.
  - `drop`: work on a copy; keep it only if its arrangement differs. The arrangement is the tree with ids and ratios left out (axes, and each pane's tabs and showing tab).
  - A pane moved beside a node: a copy of it under a new id is put in first, the original is pruned, the copy takes the original's id back.
  - Putting a pane beside a node: if the node is a split that runs along `side.axis`, it gains a child at that end with share `1/(n+1)` and the others scaled. Else if its parent runs along `side.axis`, the new pane goes next to it in the parent and takes half its share. Else the node is replaced by a split of the two, `[0.5, 0.5]`.
  - `resized`: the two panes beside the divider trade room; neither goes under `min(smallestShare, pair / 4)`.

- [ ] **Step 4: Run** the filter again, then `--filter PaneTreeTests`. Expected: PASS, both.

- [ ] **Step 5: Commit** `feat(macos): the pane tree takes a pane or a tab let go on a side`.

### Task 2: Where a point in a pane leads

**Files:**
- Create: `macos/Sources/HeraclesApp/PaneDropZones.swift`
- Test: `macos/Tests/HeraclesAppTests/PaneDropZonesTests.swift`

**Interfaces:**
- Consumes: `PaneDropPlace`, `SplitTarget` (Task 1).
- Produces:
  - `enum PaneDropZones { static let edgeShare: CGFloat = 0.3; static let groupBand: CGFloat = 24 }`
  - `static func place(at point: CGPoint, in size: CGSize, leafID: String, groups: (SplitTarget) -> [String]) -> PaneDropPlace`: `point` from the pane's top left.
  - `static func tint(for place: PaneDropPlace?, on nodeID: String, in size: CGSize) -> CGRect?`

- [ ] **Step 1: Write the failing tests.** In a pane 1000 × 600 with `groups` answering `[leaf]`:
  - `(500, 300)` → `.tabs(leaf, nil)`; `(100, 300)` → `.beside(leaf, .left)`; `(950, 300)`→ `.right`; `(500, 50)` → `.up`; `(500, 590)` → `.down`; `(299, 300)` → `.left`, `(301, 300)` → `.tabs`.
  - A corner goes to the side it is nearest, as a share of that side's edge: `(100, 100)` (a third of the way in from the left, more than half from the top) → `.left`; `(200, 30)` → `.up`.
  - With `groups(.down) = [leaf, "g1", "root"]`: `(500, 599)` → `.beside("root", .down)`; `(500, 570)` → `.beside("g1", .down)`; `(500, 540)` → `.beside(leaf, .down)`.
  - In a pane 1000 × 100 with the same groups, the two bands share half the 30-point edge: `(500, 97)` → root, `(500, 90)` → g1, `(500, 80)` → leaf.
  - A pane of no size → `.tabs`.
  - `tint`: `.beside("n", .left)` on `"n"` in 400 × 300 → `(0, 0, 200, 300)`; `.right` → `(200, 0, 200, 300)`; `.up` → `(0, 0, 400, 150)`; `.down` → `(0, 150, 400, 150)`; `.tabs("n", 2)` on `"n"` → the whole; any place on another node, and nil → nil.

- [ ] **Step 2: Run** `--filter PaneDropZonesTests`. Expected: does not compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(macos): where a point in a pane leads a drag`.

### Task 3: The drag in flight

**Files:**
- Modify: `macos/Sources/HeraclesApp/Workspace.swift`
- Test: `macos/Tests/HeraclesAppTests/PaneDragTests.swift` (new; a real core in a throwaway folder, as `WorkspaceTests`)

**Interfaces:**
- Consumes: Task 1.
- Produces, on `Workspace`:
  - `public private(set) var paneDrag: PaneDrag?`, `public private(set) var paneDropPlace: PaneDropPlace?`
  - `public var isDragHeld: @MainActor () -> Bool` (default: the left mouse button is down)
  - `public func beginPaneDrag(_ drag: PaneDrag)`
  - `@discardableResult public func hoverPaneDrag(at place: PaneDropPlace) -> Bool`: whether it may land there; sets or clears `paneDropPlace`
  - `public func leavePaneDrop(_ place: PaneDropPlace)`: clears `paneDropPlace` if it is this place
  - `@discardableResult public func dropPaneDrag(at place: PaneDropPlace) -> Bool`: drops and ends the drag either way
  - `public func endPaneDrag()`
  - `func watchPaneDrag()`: one look. The second in a row that finds the button up ends the drag.

- [ ] **Step 1: Write the failing tests.**
  - `aDragBeginsHoversAndLands`: two notes in two panes; begin `.pane(second)`; `hoverPaneDrag(at: .beside(root, .down))` is true and `paneDropPlace` is that; `dropPaneDrag` true; the tree is `v[...]`; `paneDrag` and `paneDropPlace` are nil.
  - `aPlaceItCannotLandIsNotShown`: hover at `.beside(itself, .left)` → false, `paneDropPlace` nil, and a place shown before is cleared.
  - `leavingClearsOnlyItsOwnPlace`.
  - `aDropWithNoDragInFlightDoesNothing`: false, tree unchanged.
  - `aRefusedDropStillEndsTheDrag`.
  - `aDragLetGoElsewhereIsEnded` (Review Focus 1): `isDragHeld = { false }`; begin; one `watchPaneDrag()` leaves it, the second ends it. With `isDragHeld = { true }` any number leave it. A look that finds it down between two that find it up starts the count again.
  - `beginningAgainReplacesTheDrag`.

- [ ] **Step 2: Run** `--filter PaneDragTests`. Expected: does not compile.
- [ ] **Step 3: Implement.** A `Timer` every 0.15 s in the common run-loop modes calls `watchPaneDrag()`; it is made in `beginPaneDrag` and stopped in `endPaneDrag`.
- [ ] **Step 4: Run**, then `--filter WorkspaceTests`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(macos): a window knows what is being dragged over its panes`.

### Task 4: The views

**Files:**
- Create: `macos/Sources/HeraclesApp/PaneDropViews.swift`
- Modify: `macos/Sources/HeraclesApp/PaneViews.swift`, `macos/Sources/HeraclesApp/RootView.swift`
- Test: `macos/Tests/HeraclesAppTests/PaneDropViewTests.swift` (new)

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces:
  - `final class PaneDropView: NSView` with `init(workspace: Workspace, leafID: String)`, `var leafID: String`, `weak var workspace: Workspace?`; flipped; registered for `.string`; `draggingEntered`, `draggingUpdated`, `draggingExited`, `performDragOperation`.
  - `struct PaneDropCatcher: NSViewRepresentable`, `struct PaneDropLayer: View` (the catcher, only while a drag is in flight), `struct PaneDropTint: View`.
  - `final class WorkspaceAnchorView: NSView` (hidden, no size, `weak var workspace`) and `struct WorkspaceAnchor: NSViewRepresentable`: how the window check finds a window's workspace.
  - `enum PaneGrip { static let symbol: String }`

- [ ] **Step 1: Write the failing tests** (`@MainActor`, a `PaneDropView` 1000 × 600 as the content view of a window off screen, a stand-in for a drag whose `draggingLocation` can be set, in window coordinates):
  - `aDragOverTheRightEdgeMayLandAndIsShown`: begin `.tab` with two tabs; a drag at the view's `(950, 300)` → `draggingUpdated` is `.move`, `workspace.paneDropPlace == .beside(leaf, .right)`.
  - `lettingGoThereSplitsThePane`: `performDragOperation` true; two panes; no drag in flight.
  - `aDragThatCannotLandIsRefused`: `.pane(itself)` at the left edge → `[]`, nothing shown.
  - `leavingTheViewClearsWhatItShowed`: `draggingExited` → `paneDropPlace` nil.
  - `withNoDragInFlightItTakesNothing`: `[]`, and `performDragOperation` false.
  - `theBottomBandLeadsBelowTheGroup`: two panes side by side, the view standing for the first; a drag of `.pane(second)`... of a third pane at the view's `(500, 598)` → `.beside(root, .down)`.
  - `theGripsSymbolExists`: `NSImage(systemSymbolName: PaneGrip.symbol, accessibilityDescription: nil) != nil`.

- [ ] **Step 2: Run** `--filter PaneDropViewTests`. Expected: does not compile.
- [ ] **Step 3: Implement the views.**
  - `PaneLeafView`: the row of tabs shows when there are tabs or neighbours; with neighbours it begins with the grip (`.onDrag` beginning `.pane(leafID:)`, help "Drag to move this pane"). A tab's `.draggable` becomes `.onDrag` beginning `.tab`. The row's and each tab's `.dropDestination` become `.onDrop(of: [.text])` calling `workspace.dropPaneDrag(at: .tabs(leafID:index:))`, with the place shown while targeted. The note under the row gets `.overlay { PaneDropLayer(...) }`. A tab's menu gains Split Left and Split Up.
  - `PaneNodeView`: `.overlay { PaneDropTint(nodeID: node.id, workspace: workspace) }`, which draws only while a drag is in flight and never takes a hit.
  - `PaneSplitView`: the divider uses `PaneSplit.resized` and `PaneSplit.dividerThickness`.
  - `RootView`: `.background(WorkspaceAnchor(workspace: workspace))` on the panes.
- [ ] **Step 4: Run** the filter, then the whole suite: `swift test --package-path macos`. Expected: PASS, with every earlier test.
- [ ] **Step 5: Build** `macos/build-app.sh --host-only` and run `build/Heracles.app/Contents/MacOS/Heracles --self-test`. Expected: `SELF-TEST PASSED`.
- [ ] **Step 6: Commit** `feat(macos): panes and tabs are dragged to a side of a pane or a group`.

### Task 5: The running app, the pictures, the record

**Files:**
- Modify: `macos/Sources/HeraclesApp/WindowCheck.swift`, `macos/Sources/HeraclesApp/Snapshot.swift`, `CHANGELOG.md`, `docs/status.md`, `README.md`

- [ ] **Step 1: Window check.** After the sidebar's checks, in the window showing "Ferry times": find its workspace by the anchor; hold the drag (`isDragHeld = { true }`); open two more notes in panes to the right; begin `.pane(third)`; wait for a `PaneDropView` over each pane; put a drag to the first pane's view at its bottom edge and check it is `.move` and leads below the group; check `contentView.hitTest` at that point is that view, the tint showing; let go, and check the tree is two over one, that the third pane's note is as wide as the window's panes, and that no `PaneDropView` is left. Then a tab into the middle of another pane; a pane on itself refused; and a drag ended by the watch (`isDragHeld = { false }`) leaving no view behind.
- [ ] **Step 2: Run** `macos/build-app.sh --host-only && macos/window-check.sh`. Expected: `WINDOW CHECK PASSED`, with the new checks listed.
- [ ] **Step 3: Snapshot.** `panes-arranged`: two side by side over one. `pane-drop`: the same with a pane held over the left of the first, tinted. Run `--snapshot`, and read both pictures and `split`, `page`, `board` against the ones from before the change.
- [ ] **Step 4: Docs.** `CHANGELOG.md` `[Unreleased]`; `docs/status.md` (Built, Not built yet, Not verified, the counts); `README.md`'s line on panes.
- [ ] **Step 5: Run** `cargo test`, `swift test --package-path macos`, the self-test and the window check once more. Expected: all pass.
- [ ] **Step 6: Commit** `test(macos): the window check drags a pane, and the snapshot draws it` and `docs: record dragging panes`.
