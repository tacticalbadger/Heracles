# The whiteboard

The third of three pieces the owner asked for on 2026-12-12: "a feature
rich whiteboard capability that rivals xtile". The first two, tables with
Word, Excel and CSV, and PDFs, are built
(`2026-12-12-tables-and-files-design.md`, `2026-12-12-pdfs-design.md`).

The owner was shown this piece in four lines and answered "proceed": a
new kind of note that is an endless canvas to pan and zoom; cards placed
and sized freely, each holding real note content edited in place, and a
page able to sit on a board as a card that opens it; sticky notes in
colours, plain shapes, arrows that stay joined to what they connect, and
a freehand pen; snapping, grouping, front and back, undo, and export as
a PDF or a picture; and search finding a board's text. With it they were
told how xTiles was read: cards of real content arranged freely, more
than a drawing board like Miro. They did not correct it. So the outline
is theirs, and every call below it is the designer's, for the owner to
correct. They have said more than once that they want things built and
not walked through questions first, so this was not put to them again.
The look of it is the part most likely to want changing once it is seen.

## Why

A page is one column, read from the top. Some thinking is not: a plan
with parts that sit beside each other, a set of notes to sort into
piles, a diagram of what leads to what. A whiteboard is where a person
lays those out by hand. What makes this one worth having inside Heracles
is that what is laid out is the notes themselves: a card on a board
holds the same headings, checklists, tables and pictures a page does,
typed in the same way and found by the same search.

## Goals

- A whiteboard is a note in the tree like any other: made, named, moved,
  duplicated, trashed, linked to, opened in a pane or two.
- Its canvas has no edges, and is panned and zoomed.
- A card holds real note content, edited in place with the editor every
  page has. A sticky note is a card with a colour.
- A page, or any other note, sits on a board as a card that opens it.
- Shapes, arrows that stay joined to what they connect, and a pen.
- Things are selected, moved, sized, snapped into line, grouped, put in
  front and behind, copied, pasted and deleted, and every step is undone.
- A board is exported as a PDF or a picture.
- Search finds a board by the words on it.
- The library, and the core, change as little as can be.

## Not goals

- Working on a board with other people, or from another device.
- Text inside a shape, and shapes beyond a rectangle, an ellipse and a
  diamond. A card laid over a shape is how a shape gets words.
- Arrows that bend or curve, and words on an arrow.
- A picture as a thing of its own on the board. A picture goes in a
  card, as it goes in a page.
- Turning things round, sizing several at once, and commands to line
  things up or space them out. Snapping does that by hand.
- An eraser. A stroke of the pen is selected and deleted.
- Templates, frames that hold part of a board, a small map of the whole,
  locking a thing in place, and showing a board as slides.
- Opening a board from a search at the card the words are on.
- The handle beside a block, inside a card. A card is small, and its
  blocks are made and changed from the keyboard, the slash menu and the
  Format menu.

## What would make this a failure even if it works

- A card that is not the real editor: text that cannot take a checklist,
  a table or a picture, or that types differently from a page.
- A web view.
- Work lost: a card typed in and not saved, a board that another window
  writes over without showing it, a step that cannot be undone.
- A board that gets slow with a few dozen cards on it.
- An arrow left pointing at nothing, or at the wrong thing, after what it
  joined was moved, copied or deleted.
- A library that an older version opens and harms.

## Approaches

**What a board is in the library.**

1. A table of the board's things, a row each. A move writes one row, and
   two windows on a board could each change a different card without one
   losing the other's. But it is a second way of storing content beside
   documents, with its own search text, its own record of pictures, its
   own way to copy a note, and its own change feed.
2. **A document, like a page's, whose blocks are the things on the
   board.** **Chosen.** A document is stored as nodes with a type and
   attributes, and the core keeps nodes it does not know. So a card is a
   node whose children are ordinary blocks, and everything a document
   already has comes with it: saving, the revision that keeps two windows
   in step, search over its text, the record of the pictures it uses,
   duplicating, the Markdown export. The core needs to know one thing
   more: which notes are whiteboards. The cost is that a board is saved
   whole, as a page is, so there is a size past which it is slow. That
   is measured, as it was for tables.

**How a note is known to be a whiteboard.** As a PDF is: it is a `page`
underneath, with a row in a table of its own, `whiteboards`. The schema
gains a table and alters none.

**What a card's text is.**

1. A text view of the board's own: quick to make, and not the editor.
   What the owner chose against, in "real note content".
2. **The editor every page has, one to a card.** **Chosen.** The page of
   blocks that a note's editor lays out is put straight into the card,
   without the scroll view it has in a pane. It already sizes itself to
   its text.
3. One editor moved from card to card as the table moves its one text
   view from cell to cell. Lighter, and it would mean drawing every other
   card's blocks by a second route that has to match the editor's. Kept
   in reserve if the measure says cards are too heavy.

**What the canvas is.** An AppKit view inside a scroll view that
magnifies. SwiftUI's canvas cannot hold the editor's views, and drawing
everything by hand would leave cards outside the system's text handling.

**What a thing on it is.**

1. Cards as views, and shapes, arrows and strokes drawn by the canvas
   under them. Simple, and wrong: a view's own drawing is always behind
   the views inside it, so a stroke across a sticky note would vanish
   behind it and Bring to Front would never lift a shape over a card.
2. **Every thing a view of its own, in the order of the document.**
   **Chosen.** A stroke can lie over a card and the order means what it
   says. A shape, an arrow or a stroke is a small view that draws
   itself. None of them takes a click: the canvas is asked what is under
   the pointer and answers from the document, front to back. They draw
   by the ordinary route and not into layers of their own, so a PDF of
   the board holds them.

## In the library

The schema's fourth version adds one table and alters none.

```sql
-- The notes that are whiteboards. Each is a page underneath, whose
-- document holds the things on the board.
CREATE TABLE whiteboards (
    note_id TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE
) WITHOUT ROWID;
```

- **A note with a row in `whiteboards` is reported as a kind of its
  own**, `Whiteboard`. `create_note` makes one, with a document that has
  nothing in it. Duplicating one copies the row.
- **Its document is saved, read, searched and copied by the calls a
  page's is.** Nothing else in the core changes.
- **An older version refuses the library**, as with the two schemas
  before.

The document:

```json
{"type": "doc", "content": [
  {"type": "boardShape", "attrs": {"id": "…", "x": 40, "y": 40, "width": 520, "height": 300,
                                   "shape": "rectangle", "color": "blue"}},
  {"type": "boardCard",  "attrs": {"id": "…", "x": 80, "y": 90, "width": 320, "height": 0, "color": null},
   "content": [ …the blocks a page holds… ]},
  {"type": "boardCard",  "attrs": {"id": "…", "x": 430, "y": 90, "width": 200, "height": 200, "color": "yellow"},
   "content": [ … ]},
  {"type": "boardLink",  "attrs": {"id": "…", "x": 80, "y": 420, "width": 260, "noteId": "…"}},
  {"type": "boardArrow", "attrs": {"id": "…", "from": {"item": "…"}, "to": {"x": 700, "y": 300},
                                   "ends": "end", "color": "gray"}},
  {"type": "boardInk",   "attrs": {"id": "…", "points": [10, 10, 14, 12, 19, 16], "width": 3, "color": "red"}}
]}
```

- **The order of the things is back to front.** There is no other record
  of what is in front of what.
- **A card's `height` is the least it may be**, and 0 for a card that is
  as tall as its text. A card is never shorter than its text.
- **A thing in a group carries the group's id** in `group`.
- **An end of an arrow is a thing's id, or a point.**
- **Colours are named**, from a fixed list of nine: gray, red, orange,
  yellow, green, teal, blue, purple, pink. Each is drawn in the Mac's own
  colour of that name, so it follows light and dark.
- **What the app does not know it keeps.** A node at the top of the
  document that is none of these is left where it is in the order, and
  written back as it was.
- **Numbers are points**, rounded to halves, from an origin that is
  nowhere in particular. Any of them may be negative.

## The canvas

```
┌──────────────────────────────────────────────────────────────────────┐
│ 🧭  Trip plan                                                        │
├──────────────────────────────────────────────────────────────────────┤
│ ↖  ▭ Card  ▨ Sticky  ◇ Shape ▾  ↗ Arrow  ✎ Pen    ● ▾    − 100% ＋ ⤢ │
├──────────────────────────────────────────────────────────────────────┤
│ ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   │
│ ·  ┌───────────────────┐  ·   ·   ┌─────────┐ ·   ·   ·   ·   ·   · │
│ ·  │ Friday            │──────────▶ Ferry   │ ·   ·   ·   ·   ·   · │
│ ·  │ ☑ Book the ferry  │  ·   ·   │ 07:40   │ ·   ·   ·   ·   ·   · │
│ ·  │ ☐ Water plants    │  ·   ·   └─────────┘ ·   ·   ·   ·   ·   · │
│ ·  └───────────────────┘  ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   · │
└──────────────────────────────────────────────────────────────────────┘
```

- **It has no edges.** What can be scrolled to is everything on the
  board and a screen of room round it, and it grows as things are put
  near the edge of that. A new board opens with its origin in the middle
  of the pane. An old one opens fitted to the pane, and no closer than
  its true size.
- **Scrolling pans.** A pinch zooms, and so do Command with the scroll
  wheel, the bar's buttons and View ▸ Zoom In, Zoom Out, Actual Size and
  Zoom to Fit (Command-=, Command--, Command-0, Command-9), between a
  tenth and four times. Space held with a drag pans too.
- **A faint grid of dots** shows which way the canvas is moving. It is
  not snapped to.
- **As wide as its pane**, like a board of tasks.
- **A board in the trash is shown and cannot be changed.**

## The things on it

- **A card.** A white sheet with a hairline edge and a soft shadow,
  holding blocks: everything a page holds, typed the same way, with the
  slash menu and the Format menu. It is as wide as it is made and as
  tall as its text, or taller if it has been pulled taller.
- **A sticky note** is a card with a colour, made 200 points square. Any
  card can be given a colour or have it taken away.
- **A link to a note.** One line: the note's icon and its name. A
  double-click opens the note in the pane, and with Command held in a
  pane beside it. A note that is gone shows as "Missing note". It is made
  by dragging a note from the sidebar onto the board.
- **A shape.** A rectangle, an ellipse or a diamond, in a colour: its
  outline in the colour and its inside in a wash of it.
- **An arrow.** A straight line with a head at its end, at both ends, or
  at neither. An end that is on a thing stays on it: the line is drawn
  from where it meets that thing's edge, on the way to its middle, and
  follows when either thing is moved or sized. An end let go on nothing
  is a point. When the thing at an end is deleted, the end stays where it
  was, as a point.
- **A stroke of the pen**, in a colour, three points wide. It is
  smoothed and thinned when the pen is lifted.

## Working on it

**Tools.** The bar has six, each with a key that works while no text is
being typed: Select (V), Card (C), Sticky (S), Shape (R for a rectangle,
O for an ellipse, D for a diamond), Arrow (A) and Pen (P). After one
thing is made the tool is Select again, except the pen, which stays
until Escape or another tool.

- **Card and Sticky:** a click makes one there and puts the caret in it.
  A drag with Card makes it as wide as the drag.
- **Shape:** a drag makes it that size, and a click one of 160 by 100.
- **Arrow:** a drag from a thing or from empty canvas, to a thing or to
  empty canvas. The thing it would join is outlined while it is over it.
- **Pen:** a drag draws.
- **A double-click on empty canvas** with Select makes a card there.

**Selecting.** A click selects a thing, with Shift adds it or takes it
away, and on empty canvas selects nothing. A drag on empty canvas draws a
box and selects what it touches. Command-A selects everything. A thing in
a group selects its group.

**Moving and sizing.** A drag on a selected thing moves everything
selected. With Option it moves a copy. The arrow keys move by a point,
and by ten with Shift. One card or shape that is selected alone has
eight handles: a card's sides set its width, its top and bottom the least
height it may have, and a shape is sized freely, keeping its proportions
with Shift. A selected arrow has a handle at each end, which is dragged
onto a thing or off one.

**Snapping.** While things are moved or sized, their edges and middles
catch on the edges and middles of the other things in view, within six
points on the screen, and a line shows what caught. Command held turns
it off.

**Typing in a card.** A double-click on a card puts the caret where the
click was. Return, with one card selected, puts it at the end. Escape, or
a click anywhere else, ends the typing and leaves the card selected. In
a page Escape selects the block the caret is in. In a card it closes the
slash menu if that is open, and otherwise ends the typing. While a card
is not being typed in, a click on it selects it and never lands in its
text. As the caret moves out of sight the canvas follows it.

**Copy and paste.** Command-C, X and V work on what is selected, and so
does Whiteboard ▸ Duplicate, Command-D. Command-D is Note ▸ Duplicate
everywhere else, which copies the whole note: while the pane with the
keyboard shows a whiteboard the key belongs to the whiteboard's item,
which is greyed with nothing selected, and the note's item keeps its
place in the menu without the key. Copies keep their arrows to each
other, and their groups. What is pasted
lands a little down and right of what it was copied from, or in the
middle of the pane on another board. Text, or a picture, copied from
anywhere else is pasted as a new card holding it.

**Order and groups.** Bring to Front and Send to Back (the `]` and `[`
keys), Group (Command-G) and Ungroup (Shift-Command-G). A group moves,
copies and is deleted as one. There are no groups inside groups: grouping
groups makes one group of all their things.

**Deleting.** Delete or Backspace removes what is selected.

**Colour.** The bar's swatch sets the colour of what is selected, and
of what the tools make next: one colour for stickies and another for
everything else.

**Undo.** Every change to the board is a step: making, moving, sizing,
colouring, ordering, grouping, deleting, pasting. Typing in a card is
undone inside the card, a run of typing at a time as in a page, while
the caret is in it. When there is nothing left to undo in the card,
Command-Z goes on to the board's steps. Once the caret has left, all
that was typed there is one step of the board's. A hundred steps are
kept. They are dropped when a change made in another window or pane is
read in, which is the rule a page has: a step kept from before would
write over the other's work.

**Dropping.** A note dragged from the sidebar becomes a link where it is
let go. A picture file dragged from the Finder becomes a card holding
the picture.

## Saving, and two windows

- **A board is saved a third of a second after the last change**, whole,
  through the call that saves a page, and when its pane closes, and when
  the app quits.
- **A board changed in another window is read again here**, unless this
  one has changes of its own not yet saved: then this one saves, and the
  other follows it. That is the rule a page has. The card being typed in
  keeps its caret when what changed was elsewhere on the board.
- **Where the reader was**, the scroll and the zoom, is kept for each
  board in each window while the app runs.

## Menus

- **File ▸ New Whiteboard**, and the same in the toolbar's New menu and
  the sidebar's menus, where a page can be made.
- **File ▸ Export Whiteboard as PDF…** and **as PNG…**: everything on
  the board with a margin round it, as it looks in the window's
  appearance. The PDF keeps text as text. The picture is at twice the
  board's size, and no more than 8,000 pixels on a side.
- **View ▸ Zoom In, Zoom Out, Actual Size, Zoom to Fit.**
- **A Whiteboard menu**: the six tools, Group, Ungroup, Bring to Front,
  Send to Back, and the colours.
- **Export as Markdown…** on a whiteboard writes the text of its cards,
  from the back one forward.
- A whiteboard holds no notes, as a to-do list holds none, and the
  sidebar shows it with a symbol of its own.

## How big

A board is saved whole, so it has a size past which typing in it drags.
The aim is the one a page has: a save under 50 ms. The app does not stop
a board growing: it is measured with 200 cards and 500 strokes on it,
and the record says what that took, to open, to save, and to move a
card. Every card has its editor from the moment the board opens: only
its editor knows how tall a card is, and arrows, snapping, the fit of
the zoom and the export all need that. If 200 cards measure too heavy,
the record says by how much, and making cards lighter is work of its
own.

## What the editor needs, to be put in a card

The page of blocks was written to fill a pane. In a card:

- **It is as tall as its text and no taller.** In a pane it is never
  shorter than the scroll view it is in, and it would take the canvas's
  for its own and make every card as tall as the pane.
- **Its margins are 12 points**, not the 60 a page keeps for the handle
  beside a block, with no empty space under the text and no handle.
- **The slash menu is shown above the canvas**, not inside the page,
  where it would hang out of a small card, be covered by the cards in
  front, and grow and shrink with the zoom.
- **Escape and Command-Z are offered to the board** as said above.
- **The board is saved when the app quits**, with the pages.

These are one way of setting up an editor, chosen when it is made. A
page's editor is as it was.

## Asked by a second reader, and settled

A reader who had not seen this written read it and the code it leans on,
as its builder would, and asked five things. Each was settled here and
not put to the owner.

1. **Must a stroke, a shape or an arrow be able to lie in front of a
   card?** Yes. The first draft had the canvas draw them, which puts
   them behind every card whatever the order says. Every thing is now a
   view of its own (Approaches, above).
2. **Has the editor been tried inside a canvas that magnifies, and what
   gives if it does not type cleanly there?** It has not been tried: the
   first task of the build is that trial, in tests, at half size, true
   size and twice. What a test cannot say, a click landing in the right
   place in magnified text and an input method's window, is AppKit's,
   which scales a view's drawing and its events together. If it is found
   wrong, what gives is the zoom: starting to type in a card brings the
   canvas to its true size round that card. The real editor does not
   give.
3. **Command-D is taken**, by Note ▸ Duplicate. Settled under Copy and
   paste.
4. **Is this pane's undo history dropped when another window's save is
   read in?** Yes, as a page's is.
5. **Where would a card's height live if cards out of view had no
   editor?** Nowhere: that reserve is given up (How big, above).

The same reading found five things the first draft took for granted
that the code does not do, all now in "What the editor needs": the page
is never shorter than its scroll view, the slash menu lives inside the
page, Escape and Command-Z already mean something in the editor, and
only pages are saved at quit. And a note dragged from the sidebar can be
dropped nowhere but the sidebar today: the board is the first other
place to take one, and the sidebar's drag has to allow it.

## The Windows app, and older versions

- A library opened by this version cannot be opened by an older one: the
  schema has a fourth version.
- The core's half is one table and one kind. The Windows app, when it
  takes it, needs a canvas of its own. Until then a board is a note it
  cannot open, in a library it cannot open.

## What cannot be checked here

- A mouse and a trackpad. The canvas is driven in tests by the events a
  drag, a click and a key make, put to the real view in a window nobody
  sees, and in the running app by the window check the same way. A
  pinch, the feel of a drag, and whether the pen's line is pleasant are
  not things a test can say.
- `--snapshot` draws a board, in light and dark, and it is looked at.
- Whether it rivals xTiles is the owner's to judge. What xTiles has that
  this does not: templates, sharing and working together, a phone and a
  web app, and views of a page as a table or a timeline.

## Left to the builder

- Names of functions and files, and the order of the work.
- The look: the card's corner and shadow, the handles, the dots, the
  bar. It should sit with the PDF's bar and the board of tasks.
- How a card's editor is told it is in a card: narrower margins, no
  empty space under its text, and no handle beside its blocks.
- Whether the pointer over a card that is not being typed in is an
  arrow. It should be.
- How a stroke is thinned, and how near a click must be to an arrow or a
  stroke to select it.
