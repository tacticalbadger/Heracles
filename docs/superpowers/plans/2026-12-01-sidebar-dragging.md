# Sidebar Dragging Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every note in the sidebar's tree can be dragged to a new place, between rows or onto one.

**Architecture:** The library's tree moves out of the SwiftUI list into an `NSOutlineView`, whose own drag and drop asks the app three things: what a row puts on the pasteboard, whether a proposed drop may happen, and to carry it out. What the sidebar lists and where a drag lands are plain values and functions with no view. The object that answers the outline view is a class a test can hold, as the editor's controller is. Search results stay a SwiftUI list.

**Tech Stack:** Swift 6, AppKit (`NSOutlineView`), SwiftUI (`NSViewRepresentable`), Swift Testing. No change in `core/`. No new dependency.

**Spec:** `docs/superpowers/specs/2026-12-01-sidebar-dragging-design.md`

## Global Constraints

- A notebook is only ever moved among notebooks. Nothing else is ever put at the top.
- Nothing is put inside a to-do list or the GitHub board, inside itself, or inside anything under itself.
- A drag from the sidebar is carried as pasteboard type `com.heracles.notes.sidebar-note`, holding the note's id, and as nothing else.
- Moves go through `AppModel.move(_:to:before:)`. Nothing in `core/` changes.
- The sections and their order: Favorites, each notebook, Archive, Trash. Favorites, Archive and Trash appear only when they hold something.
- The menus hold what `SidebarView` held on `main` at b4139a43, entry for entry.
- Swift commands need `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
- Commits are made as the identity on the newest commit of `origin/main`, and end with `Co-Authored-By: Claude <noreply@anthropic.com>`.

## Review Focus

1. A note let go on itself or on something under itself is refused. Test in Task 2.
2. A note moved down among its own neighbours lands where the line showed, although the rows it is counted against still hold it. Test in Task 2, and through the outline view in Task 5.
3. The library changing under an open sidebar (a rename, a move from another window): the rows follow, and what was open and what was selected stay so. Test in Task 4.
4. A note that is in Favorites and in the tree: one row is selected, and dragging its Favorites row moves the note. Tests in Tasks 4 and 5.
5. A drag carrying an id the library no longer holds, or text that is not an id, is refused and nothing crashes. Test in Task 5.

---

### Task 1: What the sidebar lists

**Files:**
- Create: `macos/Sources/HeraclesApp/SidebarRows.swift`
- Test: `macos/Tests/HeraclesAppTests/SidebarRowsTests.swift`

**Interfaces:**
- Produces:

```swift
struct SidebarRow: Equatable, Sendable, Identifiable {
    enum Place: String, Sendable { case favorites, tree, archive, trash }
    /// "tree:<id>", "favorites:<id>", …, and "heading:favorites" for a heading.
    let id: String
    let place: Place
    /// `nil` for the headings Favorites, Archive and Trash.
    let note: Note?
    let title: String
    var children: [SidebarRow]
    var isHeading: Bool   // a heading of a section, or a notebook
    static func rows(for library: Library) -> [SidebarRow]
}
```

- [ ] **Step 1: Failing tests** in `SidebarRowsTests`, with a library of two notebooks, a section holding two pages, one of them a favorite, one archived page and one trashed:
  - `theSectionsComeInOrderAndOnlyWhenTheyHoldSomething`: top-level titles are `["Favorites", "nb-1", "nb-2", "Archive", "Trash"]`; with nothing favorited, archived or trashed, `["nb-1", "nb-2"]`.
  - `aNotebooksRowsAreItsTree`: an outline of ids under `nb-1` equals the library's.
  - `aFavoriteIsListedTwiceUnderTwoIds`: the rows with that note have ids `favorites:<id>` and `tree:<id>`.
  - `headingsAndNotebooksAreHeadings`: `isHeading` for the three headings and for notebooks, not for anything else.
- [ ] **Step 2:** Run `swift test --package-path macos --filter SidebarRowsTests`; see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run again; PASS.
- [ ] **Step 5: Commit** — `feat(macos): what the sidebar lists, as plain values`

### Task 2: Where a dragged note lands

**Files:**
- Modify: `macos/Sources/HeraclesApp/SidebarRows.swift`
- Test: `macos/Tests/HeraclesAppTests/SidebarRowsTests.swift`

**Interfaces:**
- Consumes: `SidebarRow` from Task 1.
- Produces:

```swift
/// Where a drop would put a note, in the core's terms, and where the
/// outline view should show it going.
struct SidebarLanding: Equatable, Sendable {
    var parentID: String?      // nil for a notebook, among the notebooks
    var beforeID: String?      // nil for the end
    /// The row the outline view shows the drop on or in: nil for the top.
    var shownIn: String?       // a SidebarRow id
    /// The place among that row's rows, or nil for "on it".
    var shownAt: Int?
}

enum SidebarDrop {
    /// `target` is the row AppKit proposes (nil for the top) and `index`
    /// the place among its rows (nil for "on it").
    static func landing(of dragged: Note, in target: SidebarRow?, at index: Int?, rows: [SidebarRow], library: Library) -> SidebarLanding?
}
```

- [ ] **Step 1: Failing tests** (`SidebarDropTests`), one per line of the spec's "Where it can go":
  - a page between two rows of a section → that section, before the row at that index; past the last → `beforeID == nil`.
  - a page on a section, a page or a notebook → inside it at the end, shown on it.
  - a page on a to-do list or the GitHub board → the row's parent, before the row after it, shown in the parent at the index after it.
  - a page at the top, between two notebooks → the notebook above, at its end, shown on that notebook; above the first notebook → the first notebook.
  - a page on itself, on a row under itself, or between rows under itself → `nil`.
  - a page moved down among its own neighbours `[a, b, c]`, `a` to index 2 → before `c`.
  - anything on a heading or a row of Favorites, Archive or Trash → `nil`.
  - a notebook at the top at an index → before the notebook at or after that index, `nil` at the end; with Favorites above, index 0 → before the first notebook, shown at the first notebook's index.
  - a notebook on or inside another notebook's rows → after that notebook, shown at the top.
  - a notebook on or inside its own rows → `nil`.
  - a trashed or archived note → `nil`.
- [ ] **Step 2:** Run `--filter SidebarDropTests`; see them fail.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** PASS.
- [ ] **Step 5: Commit** — `feat(macos): where a note dragged in the sidebar lands`

### Task 3: The menus, described once

**Files:**
- Create: `macos/Sources/HeraclesApp/SidebarMenu.swift`
- Modify: `macos/Sources/HeraclesApp/SidebarView.swift` (the two menus drawn from the description)
- Test: `macos/Tests/HeraclesAppTests/SidebarMenuTests.swift`

**Interfaces:**
- Produces:

```swift
enum SidebarAction: Equatable, Sendable {
    case create(NoteKind, in: String), rename(String), duplicate(String), setFavorited(String, Bool), copyLink(String)
    case move(String, toNotebook: String), setArchived(String, Bool), trash(String), restore(String), delete(String), emptyTrash
}

struct SidebarMenuEntry: Equatable, Sendable, Identifiable {
    var title: String              // "" for a separator
    var action: SidebarAction?
    var isDestructive: Bool
    var children: [SidebarMenuEntry]
    static let separator: SidebarMenuEntry
    static func entries(for note: Note, notebooks: [Note]) -> [SidebarMenuEntry]
}
```

- [ ] **Step 1: Failing tests**: the titles, in order, for a notebook; a page; a to-do list (no "New … Inside"); the GitHub board (no Duplicate); a favorited page ("Remove from Favorites"); an archived page ("Unarchive"); a trashed page (Put Back, Delete Permanently, separator, Empty Trash). "Move to Notebook" holds one child for each notebook, with `.move(id, toNotebook:)`.
- [ ] **Step 2:** Run `--filter SidebarMenuTests`; fail.
- [ ] **Step 3:** Implement the description. In `SidebarView`, replace `notebookMenu` and `noteMenu` with one view that draws entries, and one `perform(_ action: SidebarAction)` that does what the buttons did (selection follows a created or duplicated note; a deleted note that was selected is unselected).
- [ ] **Step 4:** Run the whole Swift suite; PASS.
- [ ] **Step 5: Commit** — `refactor(macos): the sidebar's menus described once`

### Task 4: The outline view shows the library

**Files:**
- Create: `macos/Sources/HeraclesApp/SidebarOutline.swift`
- Test: `macos/Tests/HeraclesAppTests/SidebarOutlineTests.swift`

**Interfaces:**
- Consumes: `SidebarRow.rows(for:)`.
- Produces:

```swift
@MainActor
final class SidebarOutlineController: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    let scrollView: NSScrollView
    let outlineView: NSOutlineView
    /// Called when the person chooses a note's row.
    var choose: (String) -> Void
    /// Asked for the entries of a row's menu, and told which was taken.
    var menuEntries: (Note) -> [SidebarMenuEntry]
    var perform: (SidebarAction) -> Void
    /// Asked to move a note.
    var move: (_ id: String, _ parentID: String?, _ beforeID: String?) -> Void
    init()
    /// Show this library with this note's row selected.
    func show(_ library: Library, selected: String?)
    /// The rows showing, top to bottom, as their row ids. For tests and for nothing else that matters.
    var shownRowIDs: [String] { get }
}
```

- [ ] **Step 1: Failing tests** (`SidebarOutlineTests`, a real `AppModel` on a throwaway core, the controller in a window nobody sees):
  - `itListsTheSectionsWithHeadingsOpenAndNotesClosed`: after `show`, the shown rows are the headings, the notebooks and the rows directly under each; a section's own rows are not showing until it is opened.
  - `openRowsStayOpenWhenTheLibraryChanges`: open a section, rename a page in it through the model, `show` again → the section is still open and the row shows the new title.
  - `theSelectedNotesRowIsSelectedInTheTreeBeforeFavorites`: a favorite that is showing in the tree → the selected row is `tree:<id>`; with its section closed → `favorites:<id>`.
  - `choosingARowTellsTheApp`: select a row as a click does → `choose` is called with the note's id, once; `show` selecting a row does not call it.
  - `headingsCannotBeSelected`.
- [ ] **Step 2:** Run `--filter SidebarOutlineTests`; fail.
- [ ] **Step 3:** Implement: one column, source list style, no header, headings as the outline view's group rows, rows drawn with the note's icon (its emoji, or the symbol for its kind) and title.
- [ ] **Step 4:** PASS.
- [ ] **Step 5: Commit** — `feat(macos): the sidebar's tree in an outline view`

### Task 5: Dragging

**Files:**
- Modify: `macos/Sources/HeraclesApp/SidebarOutline.swift`
- Test: `macos/Tests/HeraclesAppTests/SidebarOutlineTests.swift`

**Interfaces:**
- Consumes: `SidebarDrop.landing`.
- Produces: `NSPasteboard.PasteboardType.sidebarNote` (`com.heracles.notes.sidebar-note`).

- [ ] **Step 1: Failing tests**, each through the three calls AppKit makes (`pasteboardWriterForItem`, `validateDrop`, `acceptDrop`), with a pasteboard of the test's own behind a stand-in for `NSDraggingInfo`, and `move` wired to the model:
  - `aPageDraggedBetweenTwoOthersLandsThere`: the model's tree afterwards.
  - `aPageDroppedOnAClosedSectionGoesInsideAndTheSectionOpens`.
  - `aNotebookIsMovedAmongNotebooks`.
  - `aFavoritesRowMovesTheNoteItself`.
  - `aDropOnAToDoListIsShownAndLandsAfterIt`: `validateDrop` answers `.move` and the outline view's drop is retargeted to the parent.
  - `whatCannotBeIsRefused`: onto itself, into Trash, a heading as the thing dragged (no writer), an Archive row (no writer), an id the library does not hold, a pasteboard with only plain text → `validateDrop` answers no operation and `acceptDrop` false, and the model is unchanged.
  - `headingsCanBePickedUp`: `outlineView.canDragRows(with:at:)` is true for a notebook's row.
- [ ] **Step 2:** Run; fail.
- [ ] **Step 3:** Implement: register the type, moves only and only within the app, the three calls.
- [ ] **Step 4:** PASS.
- [ ] **Step 5: Commit** — `feat(macos): notes and notebooks are dragged to a new place in the sidebar`

### Task 6: Into the window

**Files:**
- Modify: `macos/Sources/HeraclesApp/SidebarOutline.swift` (the menu, the SwiftUI wrapper), `macos/Sources/HeraclesApp/SidebarView.swift`
- Test: `macos/Tests/HeraclesAppTests/SidebarOutlineTests.swift`

**Interfaces:**
- Produces: `struct SidebarOutline: NSViewRepresentable` taking the library, the selection binding, and the closures the controller wants.

- [ ] **Step 1: Failing test** `aRowsMenuIsBuiltFromItsEntries`: the titles of the menu the controller builds for a row equal the entries' titles, a separator for a separator, a submenu for children, and choosing an item calls `perform` with its action.
- [ ] **Step 2:** Run; fail.
- [ ] **Step 3:** Implement the menu and the wrapper. `SidebarView` shows the outline when the search field is empty and the list of results otherwise.
- [ ] **Step 4:** Whole Swift suite; PASS.
- [ ] **Step 5:** `macos/build-app.sh --host-only`, `--self-test`, `--snapshot`, and lay `page.png` beside the one from before this branch. Put right what differs in the sidebar's look until it reads as the same sidebar. `macos/window-check.sh`.
- [ ] **Step 6: Commit** — `feat(macos): the sidebar is the outline view`

### Task 7: Say what changed

**Files:**
- Modify: `CHANGELOG.md` (Unreleased), `docs/status.md` (Built, The choices, Not built yet, Not verified)

- [ ] **Step 1:** Write them, with the test counts as run and what no hand has tried.
- [ ] **Step 2:** `cargo test`, `swift test`; PASS.
- [ ] **Step 3: Commit** — `docs: record dragging in the sidebar`
