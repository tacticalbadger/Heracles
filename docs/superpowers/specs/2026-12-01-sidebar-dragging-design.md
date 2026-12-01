# Dragging in the sidebar

Asked for by the owner on 2026-12-01: "the left navigation pane needs to
be organizable by dragging and dropping. All objects should be movable."
Asked for again the same day in place of more questions, so this was not
put to the owner before it was built. A short design. The calls in it are
the designer's, for the owner to correct.

It is the second of six pieces for the build after 0.5.0.

## Why

A note can be put in another notebook from a menu, and that is all. It
cannot be put inside a section or a page, nor moved up or down among its
neighbours, and a notebook cannot be moved at all. The core has been able
to do every one of those since the native rewrite (`move_note` takes a
parent and the neighbour to go before). Only the sidebar cannot ask.

## Goals

- Every note in the tree of notebooks can be dragged: a notebook, a
  section, a page, a to-do list, the GitHub board.
- Let go between two rows, it goes there. Let go on a row, it goes inside
  that row, at the end.
- A drop that cannot be is not offered, and nothing is ever moved to
  somewhere the sidebar does not show.
- The sidebar looks and behaves as it did in everything else: the same
  sections, the same menus, the same selection.

## Not goals

- An order for Favorites, Archive or Trash. Favorites are kept in the
  order of their titles and have no stored order of their own, and giving
  them one would be a new schema.
- Dragging onto Trash, Archive or Favorites to put a note there. The menus
  do that.
- Dragging a note out of the sidebar, into a pane, a tab or a note. A drag
  from the sidebar is carried under a name of its own and nothing else
  takes it.
- Dragging more than one note at a time. The sidebar selects one.
- Undo for a move.

## What would make this a failure even if it works

- A note that drops out of sight: under a to-do list or the GitHub board,
  which show a board and not what is under them, or inside itself.
- A drag that cannot be checked by anything but a hand on the mouse.
  Nobody has used this app by hand yet, and nothing here can move a mouse.
- A sidebar that looks like a different app's.

## Constraints

- Notebooks are at the top and nothing else is: the schema holds that with
  a `CHECK`.
- The core takes any note as the parent of any other. That a to-do list
  holds no notes is the app's rule, and the app has to keep it.
- A note in Favorites is also in the tree, so a note can be in the list
  twice.
- The sidebar is in a `NavigationSplitView`, with the search field above
  it.

## Approaches

1. **Keep the SwiftUI list and add its drag and drop modifiers.** The list
   keeps its look for nothing. But a drop between two rows of a tree is
   not something that list offers: it would be made from drop zones worked
   out by hand on every row, and none of the wiring can be run by a test,
   since a test cannot make the value a drop hands over.
2. **Put the tree in the system's outline view** (`NSOutlineView`), in
   place of the SwiftUI list. **Chosen.** A drop between rows or on a row,
   the line that shows where, rows that open when a drag waits over them,
   and scrolling during a drag are all the outline view's own. What the
   app decides is asked of it through three calls, which a test can make
   with a pasteboard of its own. The cost is that the sidebar's rows, its
   menus and its selection are written again for it, and its look has to
   be checked against the old one.
3. Move Up and Move Down in the menu, and no dragging. Not what was asked.

## How it behaves

### What can be dragged

A row in the tree, and a row in Favorites, which moves the note itself.
Not a heading (Favorites, Archive, Trash), and not a row in Archive or
Trash.

### Where it can go

- **A notebook** goes among the notebooks, before another or at the end.
  Held over anything inside a notebook, it goes after that notebook.
- **Anything else** goes inside a notebook, a section or a page: between
  two of the rows in it, or on it, which is at its end.
- On a to-do list or the GitHub board, it goes after that row instead,
  beside it.
- Held between two notebooks, it goes to the end of the one above.
- Never inside itself or anything under itself, and never into Favorites,
  Archive or Trash.
- Dropped inside a row that is closed, that row opens to show it.

### The rest of the sidebar

- The sections are the ones there were, in the same order: Favorites, each
  notebook, Archive, Trash. A heading cannot be selected. A notebook's
  heading has the notebook's menu.
- A click on a note opens it in the focused pane, and with ⌘ held, in a
  pane beside it. The row of the note in the focused pane is the selected
  one, in the tree when it is showing there, in Favorites otherwise.
- The menus hold what they held. They are described once, and drawn from
  that description by the outline view and by the search results, which
  stay a SwiftUI list.
- Which rows are open is kept while the window is, as before, and not from
  one launch to the next.

## The parts

- `SidebarRows.swift`: what the sidebar lists, as plain values made from
  the library, and where a dragged note would land. No view.
- `SidebarMenu.swift`: what a row's menu holds, as plain values, and what
  each entry does.
- `SidebarOutline.swift`: the outline view, the object that answers it,
  and the SwiftUI wrapper.
- `SidebarView.swift`: the outline for the library, the list for search
  results, the sheet that renames.
- Tests: the rows and the landing rules on their own; the menus on their
  own; the outline view itself, with a real model and a real core behind
  it, dragged through the three calls AppKit makes.

## Left to the builder

- How a row is drawn, so long as a picture of the window is laid beside
  one from before.
- Whether a notebook's heading is the outline view's own kind of heading
  row.

## Not known until a hand tries it

- Whether a heading row can be picked up at all. AppKit's own headings in
  other apps are not dragged. If it cannot, a notebook cannot be moved,
  and its row has to become an ordinary one.
- How the drop line looks between a notebook's last row and the next
  notebook's heading.
