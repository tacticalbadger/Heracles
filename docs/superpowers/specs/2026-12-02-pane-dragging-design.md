# Arranging panes by dragging

Asked for by the owner on 2026-12-02: "the panes needs to be draggable in
addition to splitable. I want to drag and orient the note/page panes
myself, so 2 panes can be split horizontally and stacked with a single or
more vertical pane. There should be no limits built in the app for
splitting or orientation, and this should be done without breaking any
existing features."

The owner wants features built and not walked through questions first, so
this was not put to them before it was built. A short design. The calls in
it are the designer's, for the owner to correct.

## Why

A window's panes are made by splitting: Split Right and Split Down put a
new pane beside the one in use. A tab can be dragged to another pane's row
of tabs. That is all. A pane cannot be moved once it is there, and where a
new pane lands depends on the order things were split in: two panes side
by side over one that runs the width of the window can be made only by
splitting down first and then splitting the top, and never from two panes
that are already side by side.

The tree a window's layout is kept in has no such limit. It is splits
within splits, either way, to any depth. Only the hand has no way to say
where a pane should go.

## Goals

- A pane is picked up whole, with its tabs, and a tab by itself. Either is
  let go on any side of any pane, on any side of a group of panes, or in
  the middle of a pane to join its tabs.
- Any arrangement can be made from any other by dragging. Nothing counts
  panes, limits how deep splits go, or fixes which way they run.
- Where it would land is shown before it is let go.
- Everything else is as it was: Split Right and Split Down, dividers,
  tabs dropped on a row of tabs, ⌘-click, and layouts already saved, which
  are read as they are.

## Not goals

- Dragging a pane or a tab to another window.
- Moving a pane from the keyboard.
- Dragging a note from the sidebar into a pane.
- Undo for a move. Dragging it back is the way back.
- A new carrier for the drag. A tab is carried as text, as a card is, and
  a pane is now too. `docs/status.md` records what that costs.

## What would make this a failure even if it works

- Anything that worked before and does not now. Above all a pane that no
  longer takes clicks or typing because something laid over it for a drag
  was left there.
- A drag that nothing but a hand on the mouse can check. Nothing here can
  move a mouse.
- A layout saved by 0.5.2 that the next version cannot read, or the other
  way round.

## Approaches

1. **Drop zones made of SwiftUI's own drop modifiers on every pane.** The
   least code. But a note's text is an AppKit text view, which takes a
   drag of text for itself before SwiftUI is asked, so a tab let go over a
   note would be typed into it (it is today). And nothing a test can make
   stands in for the value SwiftUI hands a drop.
2. **A view of the app's own over each pane, there only while a pane or a
   tab is being dragged, that takes the drop.** **Chosen.** It is an
   AppKit view, so it is asked about a drag through the same three calls
   the sidebar is, which a test can make. Lying over the note for as long
   as the drag lasts, it also keeps the note's text from taking the drag.
   Where a point in a pane leads is a plain function, and what the tree
   does with a drop is a change to a value. The cost is knowing when a
   drag is over: SwiftUI says when one begins and never when it ends.
3. Menu commands to move a pane to a side. Not what was asked, though
   they would be the keyboard's way. Not built.

## How it behaves

**What is picked up.** A tab, as before. And a pane: when a window has
more than one, each pane's row of tabs begins with a grip, and dragging
the grip carries the pane and every tab in it. A pane with no tabs shows
the row for the grip's sake when it has neighbours.

**Where it lands.** Over a pane, the outer three tenths on each side lead
to that side: the pane is split, and what is dragged takes the half
nearest that edge. The middle leads into the pane: a tab joins its tabs, a
pane's tabs all join and the pane they came from closes. A row of tabs
takes a drop as it did: on a tab, before it; elsewhere, at the end.

**A side of a group.** Where a pane's edge is also the edge of a group of
panes laid out the other way, a band 24 points deep along that edge leads
to the side of the whole group. With two panes side by side, the bottom of
either leads below that pane, and the last 24 points lead below both: a
pane as wide as the two together. Groups within groups each get a band,
the outermost nearest the edge, so the edge of the window is always the
whole window's. The bands never take more than half of the three tenths.

**What is shown.** The half that would be taken is tinted, over the pane
or the group. In the middle, the whole pane is.

**What is refused.** A drop that would leave the arrangement as it is:
a pane on itself or beside itself, a pane's only tab beside its own pane.
Nothing is tinted and nothing happens.

**Afterwards.** What was dragged has the focus. A pane keeps its tabs and
which of them shows. A pane that gave up its last tab closes. Panes that
make room share it as the tint showed: half of the pane or group it went
beside, or of the one pane it went beside in a row. A pane moved along
the row it was already in only changes places: every pane keeps the room
it had.

## How it is built

- `PaneTree` gains the drag (`PaneDrag`: a tab or a pane), the place
  (`PaneDropPlace`: among a pane's tabs, or beside a pane or a split on a
  side), whether a drop would change anything, the drop itself, and the
  groups whose edge a pane's edge is. All of it is values. The stored
  layout does not change shape.
- A pane put beside one that is already in a row that runs the same way
  joins the row. Otherwise the two make a new split. `split`, which the
  menus use, is left as it is.
- `PaneDropZones`: a point in a pane to a place, and a place to the
  rectangle to tint. Plain functions.
- `Workspace` holds the drag in flight and the place under it, and ends
  the drag. SwiftUI's `onDrag` says a drag has begun. Nothing says it has
  ended, so while one is in flight the workspace looks every 0.15 s
  whether the mouse button is still down, and ends it at the second look
  that finds it up. A drop ends it at once.
- `PaneDropView`, an `NSView` over each pane's note, exists only while a
  drag is in flight. It is registered for text, asks the zones where its
  point leads, and tells the workspace.
- The tint is SwiftUI's, over each pane and each split, and takes no
  clicks or drags.
- Rows of tabs keep SwiftUI's drop, now read from the drag in flight.

## Also changed, because "no limits"

- A divider could not be dragged to leave a pane less than 12% of its
  split. With nine panes in a row each has less than that, and the rule
  pinned the divider to one place. In a longer row it gave a pane a
  negative share. The floor is now 12% or a quarter of the two panes'
  room, whichever is less.
- Split Left and Split Up join Split Right and Split Down in a tab's menu.

## Calls made here

- The grip, and not the whole row of tabs, picks up a pane.
- The middle of a pane merges a dragged pane into it.
- A group's band is at the edge of the pane's note, so at the top it is
  under the row of tabs and not over it: the row keeps taking tabs.
- A pane beside a pane takes half of that pane, not an even share of the
  row.
- The drag is still text.

## How it is checked

- Unit tests: the tree's drops, the zones, the workspace's drag, and
  `PaneDropView` asked about a drag with a stand-in, in a window.
- `macos/window-check.sh`, in the running app: three panes, the third put
  across the bottom of the other two through the view over a pane; a tab
  put into another pane; a refusal; that the view over a pane is what a
  drag would find under the tint; and that nothing is left over a pane
  when the drag is over.
- `--snapshot`: the arrangement, and the tint during a drag.
- Not checkable here: a real drag. Whether `onDrag` fires, what is under
  the pointer, how the tint looks in motion.
