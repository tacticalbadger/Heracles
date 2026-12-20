# Mind maps

Asked for on 2026-12-18: "my next goal is to add rich mindmapping
capability, then I want the ability to save my notbooks as one file in a
clouod storage account ... the ming mapping capability must be rich and
fully featured similar to xmind, but far more intuitive". This is the
first of those two pieces. Saving notebooks to cloud storage is the
second, and has a design of its own after this one is built.

The owner was shown this piece as a sketch and ten lines and answered
"proceed". The ten lines: a new kind of note that opens with its centre
topic ready to type, Tab for a child and Return for a sibling; a map
that arranges itself, where a drag moves a branch; a `/` menu in a topic
for a checkbox, an emoji marker, labels, a colour, a link, a picture and
a note that is real Heracles content; relationships, boundaries and
summaries; six shapes for the whole map or one branch; the same map as
an outline; a page made into a map and a map into a page, a note from
the sidebar as a topic, a pasted list as a branch; import of XMind,
FreeMind, OPML and Markdown, export of PDF, PNG, Markdown and OPML; a
few themes with each main branch in a colour of its own; and, left out
of the first build, presentation mode, XMind's matrix and table shapes,
equations, audio notes, attachments and writing `.xmind` files.

They were asked what in XMind gets in their way, and did not say. So
"far more intuitive" is read by the designer, under
[What makes it easier](#what-makes-it-easier), and that reading is the
first thing here for the owner to correct. The outline above is theirs.
Every call below it is the designer's.

## Why

A page is read from the top, and a whiteboard is laid out by hand. A
mind map is for the thinking that comes before either: a subject broken
into parts, and those into parts, as fast as it can be typed, with the
arranging done for you. It is worth having inside Heracles because the
map sits beside the notes it belongs with, a topic can carry a real
note or open one, and a page and a map can be made of each other.

## What makes it easier

XMind is easy for the first minute, Tab and Return, and then everything
else lives somewhere to be found: a format panel, a structure picker,
an insert menu with a dozen entries, and a drag that sometimes floats a
topic where it was not meant to go. These five rules are what "more
intuitive" is taken to mean.

1. **Three keys make a map.** Type, Tab, Return. A whole branch is
   typed without leaving the keyboard, and the key that ends a run is
   the one that ends a list in a page: Return in a topic left empty.
2. **Nothing is placed by hand, and a drag never surprises.** While a
   branch is dragged the map shows where it will land before it is let
   go: under which topic, between which two, or floating.
3. **No panels and no modes.** Everything a topic can carry is in one
   menu at the topic, opened with `/`. The same list is the right-click
   menu and the bar.
4. **What Heracles already taught.** The slash menu, marks as you type,
   the emoji panel, the editor for a note, a note dragged from the
   sidebar, the whiteboard's pan and zoom and undo.
5. **Things stay where they were put.** A branch keeps its side and its
   colour when others are added or moved. The topic being typed in does
   not move on the screen while the map rearranges round it.

## Goals

- A mind map is a note in the tree like any other: made, named, moved,
  duplicated, trashed, linked to, opened in a pane or two.
- A map is typed from the keyboard, and arranges itself.
- A topic carries a title with marks, a checkbox, emoji markers, labels,
  a colour, a link, a picture, and a note of real note content.
- Relationships between any two topics, boundaries round branches, and
  summaries of several.
- Seven shapes, for the whole map or one branch: a map on both sides, a
  tree to the right, a tree to the left, an org chart, a list, a
  timeline and a fishbone.
- The same map as an outline.
- A page becomes a map and a map a page. A note sits on a map as a
  topic that opens it.
- XMind, FreeMind and OPML files come in as maps. A map goes out as a
  PDF, a picture, Markdown or OPML.
- Five looks, in light and dark.
- Search finds a map by the words on it.

## Not goals

Each of these is something XMind has and this build does not.

- Showing a map as slides, and a mode that hides everything but the map.
- The matrix, the table of a tree, the brace map, a timeline that runs
  down, and an org chart that grows upward.
- Equations, audio notes, and files attached to a topic.
- Writing `.xmind` or FreeMind files.
- A place of one's own for an attached topic, a width of one's own for a
  topic, a size of one's own for a picture, and a relationship bent by
  hand.
- A font, a shape or a line style chosen for one topic, and a theme of
  one's own making.
- Numbering, dates and people on a task, progress worked out from the
  topics under one, and comments.
- More than one map in a note. An XMind file of several sheets becomes
  a section holding a map for each.
- Showing only the topics with a marker or a label.
- A link that opens a map at one topic, and opening a map from a search
  at the topic the words are on.
- Printing, and working on a map with someone else.

## What would make this a failure even if it works

- A stray drag or key that moves or loses a branch without the map
  having shown it would.
- A web view.
- Work lost: a title typed and not saved, a note on a topic that another
  window writes over, a step that cannot be undone.
- A map that gets slow at a few hundred topics.
- A deep map that cannot be saved.
- A relationship, a boundary or a summary left pointing at nothing, or
  at the wrong topics, after a branch is moved, copied or deleted.
- An XMind file that crashes the app, or that comes in with its topics
  in another order.
- A library that an older version opens and harms.

## Approaches

**What a map is in the library.**

1. A table of topics, a row each. A second way of storing content
   beside documents, with its own search text, record of pictures, copy
   and change feed. Turned down for the whiteboard for the same reason.
2. A document whose topics hold their children, a node inside a node.
   The natural shape, and it cannot be stored: the library reads a
   stored document with a limit of 128 levels of nesting, two to a
   node, and refuses one that is deeper
   (`core/src/doc/mod.rs`). A map sixty topics deep would fail to save,
   which is work lost.
3. **A document whose topics lie side by side, each naming its parent.**
   **Chosen.** However deep a map is, its document is three levels
   deep. Saving, the revision that keeps two windows in step, search,
   the record of pictures and duplicating are the ones a page has, as
   they are for a whiteboard. The order of the topics in the document
   is the order of siblings.

**How a topic is shown and typed in.**

1. An editor for each topic, as a whiteboard's card has. A topic is a
   line of text and a map has hundreds: far too heavy.
2. **The canvas draws every topic itself, and one text view is moved to
   the topic being typed in.** **Chosen.** It is how a table shows its
   cells, with the same text engine measuring and drawing, so a title
   does not shift when it is clicked into.

**The outline.**

1. A second view, built on the system's outline view. A second way to
   type, select, fold and drag that has to be kept level with the
   first.
2. **The same canvas, laid out as a list, with a list's keys.**
   **Chosen.** One document, one way of typing a title, one slash
   menu.

**Where files are read and maps are converted.**

1. In the app. Quicker to write, and the Windows app would write it
   again.
2. **In the core.** **Chosen.** The readers of zip and XML that a hostile
   file has already been thrown at are there, and so is everything that
   turns one document into another.

**Which side of the map a main topic is on.**

1. Worked out each time, to balance the two sides. Adding a topic on
   the right can then send another to the left.
2. **Kept with the topic.** **Chosen.** A new main topic goes to the
   side with less on it, and stays there until it is dragged across.

## In the library

The schema's fifth version adds one table and alters none.

```sql
-- The notes that are mind maps. Each is a page underneath, whose
-- document holds the map.
CREATE TABLE mind_maps (
    note_id TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE
) WITHOUT ROWID;
```

- **A note with a row in `mind_maps` is reported as a kind of its
  own**, `MindMap`. `create_note` makes one, with a document that holds
  a centre topic with no title. Duplicating one copies the row.
- **Its document is saved, read, searched and copied by the calls a
  page's is.**
- **An older version refuses the library**, as with the schemas before.

The document:

```json
{"type": "doc", "content": [
  {"type": "mindMap",   "attrs": {"theme": "classic"}},
  {"type": "mindTopic", "attrs": {"id": "a", "structure": "map"},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Trip"}]}]},
  {"type": "mindTopic", "attrs": {"id": "b", "parent": "a", "side": "right", "color": "blue"},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Friday"}]},
               {"type": "mindLabel", "content": [{"type": "text", "text": "booked"}]},
               {"type": "image", "attrs": {"src": "heracles-image://local/…", "alt": null, "title": null}},
               {"type": "mindNote", "content": [ …the blocks a page holds… ]}]},
  {"type": "mindTopic", "attrs": {"id": "c", "parent": "b", "check": "done", "markers": ["⭐"],
                                  "href": "https://…", "folded": true},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Book the car"}]}]},
  {"type": "mindTopic", "attrs": {"id": "s", "parent": "a", "summary": ["b"]},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Before we go"}]}]},
  {"type": "mindTopic", "attrs": {"id": "f", "x": 320, "y": -140},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Ideas"}]}]},
  {"type": "mindBoundary", "attrs": {"id": "g", "topics": ["b"], "color": "gray"},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "Booked"}]}]},
  {"type": "mindRelation", "attrs": {"id": "r", "from": "c", "to": "f"},
   "content": [{"type": "mindTitle", "content": [{"type": "text", "text": "depends on"}]}]}
]}
```

- **The centre is the first topic with no parent.** Every other topic
  with no parent floats, at its `x` and `y`: its top left corner, in
  points, measured from the middle of the centre topic.
- **A topic's children are the topics that name it as `parent`, in the
  order they come in the document.** The app writes a topic before its
  children, and reads them in any order.
- **A title is a line of text with marks**, as a paragraph's is: bold,
  italic, underline, strikethrough, code and links, and line breaks.
- **A note is blocks**, everything a page holds.
- **A label is a child of its topic and not an attribute**, so that
  search finds it. So is the title of a boundary and of a relationship.
- **A picture is an `image` node**, which is how the library already
  records that a picture is in use.
- **`side`** is `left` or `right`, and matters only for a child of the
  centre of a map on both sides.
- **`structure`** is `map`, `right`, `left`, `org`, `tree`, `timeline`
  or `fishbone`. A topic without one has its parent's. The centre
  without one is a `map`.
- **`color`** is one of the whiteboard's nine names. A topic without one
  has its parent's.
- **`check`** is `todo` or `done`, and absent for a topic with no
  checkbox.
- **`markers`** are emoji, in order.
- **`href`** is a web or mail address, or a link to a note
  (`heracles://`).
- **A summary is a topic** that names the siblings it sums up in
  `summary`. Its `parent` is theirs. It has children like any other.
- **A boundary** names the sibling topics it goes round. It frames them
  and everything under them.
- **What a boundary or a summary names is always a run**: siblings next
  to each other, on one side of a map with two. See
  [Between topics](#between-topics) for how that is kept so.
- **A relationship** names the topic it leaves and the topic it reaches.
- **What the app does not know it keeps**: a node of another type, and
  an attribute or a child of a topic that it does not use, are written
  back as they were. Nodes of another type are written after the map.

**A map written by something else** is read without a crash, and made
whole:

| What is found | What is done |
|---|---|
| No topic without a parent | A centre is made, and every topic whose parent is missing hangs from it |
| A parent that is not there | The topic hangs from the centre |
| Topics that are each other's ancestors, in a ring | The first of them in the document hangs from the centre, which breaks the ring. The others keep the parents they name |
| Two things with one id, or one with none | The later one gets a new id |
| A topic more than 100 deep | It hangs from its ancestor at the limit |
| A boundary naming topics that are not siblings under one parent, or not on one side | It keeps the ones that share the parent and the side of the first it names that is there, and takes in the siblings on that side lying between them. With none left it is gone |
| A summary naming topics that are not children of its own parent, or not on one side | It keeps the ones that are, on the side of the first of them, and takes in the siblings on that side lying between them. It is never moved to another parent. With none left it is an ordinary topic |
| A relationship with an end that is not there, or both ends one topic | It is gone |
| A number that is no number, or past ten million | 0, or the limit |

**A map is at most 100 topics deep.** Nothing a person makes comes near
it, and it means that nothing which walks a map can run out of stack. A
key that would go deeper does nothing.

## The canvas

```
┌──────────────────────────────────────────────────────────────────────┐
│ 🧭  Trip                                                             │
├──────────────────────────────────────────────────────────────────────┤
│ ＋ Topic  ↳ Child   ⤳ ▭ ❴    ☑ ☺ ✎   ● ▾   Shape ▾  Look ▾   ▤   − 100% ＋ ⤢ │
├──────────────────────────────────────────────────────────────────────┤
│                                           ╭────────────╮             │
│                                     ╭─────┤ Ferry 07:40│             │
│              ╭────────────╮   Friday┤     ╰────────────╯             │
│   Packing ⊕4 ┤            ├─────────╯ ☑ Book the car ✎               │
│              │    Trip    │                                          │
│     Budget ──┤            ├── Saturday ── 🥾 Coast path              │
│              ╰────────────╯                                          │
└──────────────────────────────────────────────────────────────────────┘
```

- **It is the whiteboard's canvas**: a view in a scroll view that
  magnifies, with no edges, panned by scrolling and by a drag with
  Space held, zoomed by a pinch, by Command with the scroll wheel, by
  the bar and by View ▸ Zoom In, Zoom Out, Actual Size and Zoom to Fit,
  between a tenth and four times. The part of the whiteboard that does
  this is shared with the map, not written twice.
- **It draws the map itself.** Topics, lines, boundaries, summaries and
  relationships are drawn by the canvas from the layout, by the
  ordinary route, so that a PDF of the map holds its text as text. What
  is under the pointer is answered from the layout.
- **A new map opens with its centre in the middle of the pane** and the
  caret in it. An old one opens fitted to the pane and no closer than
  its true size.
- **Text too small to read is drawn as a bar.** Below about four points
  on the screen a title is a grey line the length of its text.
- **As wide as its pane**, like a whiteboard.
- **A map in the trash is shown and cannot be changed.**

## A topic

- **The centre** is the largest, in a filled, rounded box. **A main
  topic**, a child of the centre, is in a box washed with its colour.
  **Every other topic** is its text on a line of its branch's colour.
  The look chosen changes these: see [Looks](#looks).
- **It is as wide as its title**, up to 300 points, and then the title
  wraps.
- **In a topic, in this order:** its picture above everything, at most
  240 points wide and 180 tall; then on one line a checkbox, its
  markers, its title, and small signs that it has a note and a link;
  then its labels beneath, as small rounded tags.
- **A topic with no title** shows "Topic" in grey, and the centre
  "Central topic". A topic whose link is to a note and which has no
  title of its own shows that note's icon and name, and follows it when
  the note is renamed. A note that is gone shows as "Missing note".
- **Folded**, a topic shows a small round count of the topics hidden
  under it. A topic with children showing has a small dot in the same
  place while the pointer is over it or it is selected. A click on
  either folds or unfolds.
- **Selected**, it has an outline in the accent colour, and a small
  round **＋** on the side its children grow from, which adds a child.

## Shapes

One menu, **Shape**, in the bar and in the Mind Map menu. With nothing
selected or the centre selected it sets the shape of the map. With
another topic selected it sets the shape of that branch, and **Same as
the Map** takes it away again.

| Shape | How it grows |
|---|---|
| **Mind Map** | Main topics to the right and the left of the centre, each side read from the top. Deeper topics grow away from the centre |
| **Tree to the Right**, **Tree to the Left** | Children in a column beside their parent, which stands at their middle |
| **Org Chart** | Children in a row beneath their parent, which stands over their middle |
| **List** | Children beneath their parent, each indented, joined by lines with square corners |
| **Timeline** | Main topics along a line from left to right, one above it and the next below, each with its own topics as a list growing away from the line |
| **Fishbone** | A spine from the centre, main topics on bones slanting off it above and below in turn, and each bone's topics along it |

- **A branch inside a map can have another shape**, an org chart on one
  side of a mind map for one. Mind Map is the shape of a whole map
  only: a branch set to it is a tree to its side.
- **A tree to a side never grows back toward its parent.** On the left
  of a map, or under any topic whose children grow to the left, Tree to
  the Right is a tree to the left, and the other way about. Under an
  org chart, and for a floating topic, each means what it says.
- **No two topics overlap**, in any shape or mixture of them, and
  siblings keep their order.
- **Lines** are curves in a mind map and a tree to a side, and square
  in an org chart and a list.
- **A floating topic** is the root of a small map of its own, a tree to
  the right unless it is given another shape.

## Typing

With a topic selected and no caret in it:

| Key | What it does |
|---|---|
| Any letter | Types a new title in place of the old |
| Command-Return, or a double-click | Puts the caret in the title, keeping it |
| Tab | Adds a child, ready to type |
| Return | Adds a sibling below, ready to type. On the centre it adds a child |
| Shift-Return | Adds a sibling above |
| The arrow keys | Go to the nearest topic that way |
| Option with up or down | Moves the topic among its siblings |
| Delete | Removes the topic and everything under it. The centre stays |
| Command-/ | Folds or unfolds |
| `/` | Opens the menu of what a topic can carry |
| Escape | Selects nothing |

With the caret in a title:

| Key | What it does |
|---|---|
| Return | Ends the typing. **In a topic just made, it also makes the next sibling**, so a run of topics is typed with one key between them |
| Return in a topic just made and left empty | Takes the empty topic away and ends the run, with the topic before it selected |
| Tab | Ends the typing and adds a child, ready to type |
| Shift-Return | A line break in the title |
| Escape | Ends the typing and keeps what was typed |
| `/` at the start, or after a space | Opens the menu |

- **Marks are typed with the keys a table's cell has**: Command-B, I, U
  and E, Shift-Command-X, the marks in the Format menu, the Markdown
  marks as you type (`**`, `_`, `~~` and backticks), and a web address
  made a link. `[] ` at the start of a title gives the topic a
  checkbox. Format ▸ Link… and Emoji… are a page's: a topic's link is
  the topic's, and its emoji are markers, or typed with the Mac's own
  panel.
- **The `/` opens the menu where the editor's would**: where a word
  could start, so a slash inside a date or a path is a slash.
- **A map made and not yet named takes the name of its centre topic**
  the first time that is typed. After that the two are separate.
- **The topic being typed in stays where it is on the screen** while
  the map rearranges round it, and a topic just made is brought into
  view.
- **A double-click on empty canvas** makes a floating topic there, ready
  to type.

- **What is selected is what is shown.** A topic folded out of sight,
  left out of a branch shown alone, or taken away is not selected: its
  nearest ancestor that shows is, in its place. A boundary that is not
  drawn and a relationship without both ends showing are not selected.
  So no key acts on what cannot be seen.
- **A command aimed at a topic that has gone does nothing.** A topic
  just made and given nothing goes when the caret leaves it. A command
  chosen then, from a menu or the bar, that would act on what is
  selected does not go on to act on the topic before it.

## What a topic carries

The menu opened with `/` lists these, and typing after the `/` narrows
the list, as in a page. The right-click menu holds the same things. The
bar holds the commonest: a checkbox, a marker, a note, a colour, the
shape and the look.

| Item | What it does |
|---|---|
| **Checkbox** | Gives the topic a checkbox, or takes it away. A click on the box ticks it |
| **Marker…** | Opens the emoji panel. A topic takes any number. A click on a marker changes it or takes it away |
| **Label…** | A field for labels, with commas between them, offering the labels already on this map |
| **Colour** | The nine colours, and None, which is the parent's |
| **Link…** | A field for a web or mail address, or a link to a note copied with Note ▸ Copy Link |
| **Picture…** | Chooses a picture file |
| **Note** | Opens the topic's note |
| **Relationship** | See below |
| **Boundary**, **Summary** | See below |
| **Shape** | The shapes, for this branch |

- **A note** opens as a sheet under its topic, 360 points wide and not
  magnified with the map. It is the editor a page has, set up as a
  whiteboard's card is, as tall as its text up to 420 points and
  scrolling inside itself past that. It follows its topic as the map is
  scrolled and zoomed, and closes when its topic goes out of sight.
  Escape, or a click anywhere else, closes it: on the map, in the
  sidebar, in another pane. The editor's own menus and fields are part
  of the note and are closed with it, and another app coming forward
  closes nothing. When a note closes, the keyboard goes back to its map
  only if it was in the note. A click
  on a note's sign opens the note, and a click on the sign of the open
  note closes it. A note with nothing in it is no note.
- **A link** is opened by a click on its sign beside the title, and a
  link to a note with Command held opens it in a pane beside the map.
  A topic that only stands for a note, with no title of its own, opens
  it on a double-click.
- **With several topics selected**, a checkbox, a marker, a label and a
  colour are given to all of them. Labels are added to the ones each
  topic has. With one topic selected, the field shows its labels and
  what is typed takes their place.
- **A topic just made and given nothing is taken away** when the caret
  leaves it: no title, no marker, no label, no picture, no link and no
  note. A checkbox or a colour alone is nothing. So a new topic can be
  given a picture or a marker and no words, and stay.

## Between topics

- **A relationship** is a curved, dashed arrow from one topic to
  another, with words on it if any are typed. **Mind Map ▸
  Relationship**, Command-L: with two topics selected it joins the
  first to the second. With one or none the pointer draws a line: drag
  from a topic to another. A double-click on the arrow types its words.
  It is routed by the map and follows its topics: of a few curves
  between the two, the map takes the one that crosses the fewest other
  topics, and the plain bowed curve when nothing is in the way. A map
  with more than two hundred relationships showing gives each the plain
  curve, so that a file made to be slow is not. Its
  words sit on the curve at the place nearest its middle where they
  cover no topic, and at its middle if there is no such place. Deleting either topic
  deletes it. While either end is folded out of sight it is not drawn.
- **A boundary** is a rounded frame with a wash of colour round one or
  more sibling topics and everything under them, with a title if one is
  typed. **Mind Map ▸ Boundary** makes one round what is selected. A
  topic dropped between two that a boundary holds is inside it. A click
  on its edge selects it, and Delete removes the frame and not the
  topics.
- **A summary** is a bracket on the far side of one or more sibling
  topics, with a topic of its own beyond it. **Mind Map ▸ Summary**
  makes one for what is selected, with its topic ready to type.
  Deleting that topic removes the summary.
- **A boundary or a summary always holds a run of siblings**, next to
  each other and on one side of the map. Made of topics with others
  between them, it takes those in too. It is not made of topics on both
  sides of a map, or under different parents: the menu's item is grey.
- **A topic moved leaves the ones it was in**, unless it is still next
  to another topic of the same one: so a topic moved about inside a
  boundary stays in it, and one moved out past its edge is out. **A
  topic put down between two that one holds is in it.**
- **When every topic one holds is moved, it goes with them.** A
  boundary round one branch stays round it wherever the branch is put,
  and a summary's own topic goes to the new parent with what it sums
  up. Moved to float, where there are no siblings, a boundary is
  dropped and a summary's topic stays behind as an ordinary topic.
- **After every change these are made whole again.** A relationship
  with an end that has gone is removed. A boundary or a summary drops
  the names of topics that have gone or are no longer its siblings. A
  boundary with none left is removed. **A summary with none left stops
  being one, and its topic stays**, an ordinary topic with everything
  under it: nothing a person typed is deleted by moving something else.
  When a map's shape is changed from two sides to one, siblings that
  were on the other side may come to lie inside a run, and are then in
  it.
- **A copy of topics takes with it** the relationships, boundaries and
  summaries that lie wholly inside the copy.

## Moving things

- **A drag on a topic moves it and everything under it**, and with
  several selected, all of them. With Option it moves a copy.
- **While it is dragged the map shows where it will land.** Over a
  topic: that topic is outlined, and the branch becomes its last child.
  Near a gap between two siblings, or before the first or after the
  last: a line shows the gap. Far from any topic: a ghost of the topic
  shows it floating there. On a map with two sides, a gap on the left
  is on the left.
- **A branch cannot be dropped inside itself**, and the centre is not
  dragged.
- **A branch dropped on a folded topic unfolds it**, so that what was
  dropped stays in sight. So does a paste under one.
- **A floating topic** is the one thing placed by hand. Dropped on a
  topic or in a gap it is attached.
- **Selecting** is the whiteboard's: a click, Shift-click to add or
  take away, a box dragged on empty canvas, Command-A.

## Copy, paste and what is dropped

- **Command-C, X, V and D** work on the selected topics with everything
  under them. Command-D is the map's while a map has the keyboard, by
  the rule the whiteboard set.
- **A copy is also text**: an indented list, which pastes into any app,
  and into a page as a list.
- **What is pasted becomes children of the selected topic.** With
  nothing selected it floats in the middle of what is in view.
- **Text from anywhere is pasted as topics**, a line to a topic. Lines
  indented under others, by tabs, spaces, list marks or headings, are
  their children. Blocks copied in a page arrive as Make a Mind Map
  would make them. With the caret in a title, what is pasted is text in
  the title.
- **A note dragged from the sidebar** becomes a topic that stands for
  it, by the rules of a dragged topic: a child, a sibling or floating.
- **A picture file dropped on a topic** becomes that topic's picture.
  Dropped anywhere else, or pasted, it becomes a new topic holding it.

## The outline

**View ▸ as Outline** and the bar's switch show the same map as a list
from the top of the pane: a row to a topic, indented by its depth, with
its checkbox, markers, title, labels and signs. Floating topics come
last, under a rule.

- It is the same canvas, the same selection and the same undo. Nothing
  is stored about which view a map was last seen in.
- **Its keys are a list's.** Return makes the next row, Tab moves a row
  in under the one above it, Shift-Tab moves it out, up and down go
  from row to row, and left and right fold and unfold.
- Relationships and boundaries are not drawn in it. A summary's topic
  is listed after the topics it sums up, marked as a summary.
- It does not zoom.

## Looks

**Look**, in the bar and the Mind Map menu, chooses one of five for the
whole map. Each says how the centre, a main topic and any other topic
are drawn, and how lines are.

| Look | What it is |
|---|---|
| **Classic** | Main topics washed with their colour, other topics on a line of it, curved lines |
| **Boxes** | Every topic in an outlined box, square lines |
| **Soft** | Every topic in a pale rounded box of its colour, curved lines |
| **Bold** | Main topics filled with their colour, thick lines |
| **Ink** | No colour at all: black on white, or white on black |

- **Every look is drawn in the Mac's own colours**, so it follows light
  and dark.
- **Each main topic gets a colour of its own when it is made**: the
  first of the nine that the fewest of its siblings have. It is kept
  with the topic, so it does not change when branches are reordered.
  A topic with no colour of its own that comes to hang from the centre
  is made a main topic then, and gets one the same way: pasted,
  dropped, duplicated, or dragged there. So is each main topic of a map
  made from a file or from a page, where the file gave it none. A
  summary's topic gets none.

## Finding and focus

- **Edit ▸ Find in Mind Map…** opens a field in the bar. Topics whose
  title, labels or note hold what is typed are marked, and Return goes
  to each in turn, unfolding what hides it. Command-F is its key while
  a map has the keyboard, and Find in PDF's while a PDF has, by the
  rule Command-D follows.
- **Mind Map ▸ Show Branch Only** shows the selected topic and what is
  under it as if it were the whole map, with a button to go back. It is
  a way of looking, and nothing about it is stored. The topic shown as
  the whole map cannot be dragged or given a sibling or a parent, and
  deleting it shows the whole map again. As an outline, a branch's
  first row starts below the button.
- **While the find field has the keyboard**, what is typed, Return,
  Delete, Tab, the arrows, Escape and Command-Z are the field's. The
  menus and their Command keys still act on the map whose field it is.
  Unfolding a branch to show what was found is not a change: it is not
  a step to undo and is not saved until something else is.
- **Mind Map ▸ Fold All** and **Unfold All**.

## Pages, files and export

- **Note ▸ Make a Mind Map of This Page** makes a map beside the page.
  The page's name is the centre. Headings are topics, each under the
  nearest heading above it of a higher level, and the items of lists
  are topics under theirs, with a task's tick as a checkbox. Anything
  else, a paragraph, a table, a picture, code or a quote, is the note
  of the topic it comes under. The page is left as it was.
- **Note ▸ Make a Page of This Mind Map** makes a page beside the map.
  Topics one, two and three deep are headings of those levels, and
  deeper topics are lists inside lists. A checkbox is a task. A topic's
  note follows it. Floating topics come last. Markers go before the
  title, labels after it, and a link is on the title. A page holds
  lists about twenty deep, so the topics of a map deeper than that keep
  their words and become plain paragraphs.
- **File ▸ Import…**, and a file dropped on the sidebar, take `.xmind`,
  `.mm` and `.opml`, and each becomes a mind map named for the file.
  Markdown comes in as a page, as it always has, and is made a map from
  there.
- **Export as Markdown…** writes what Make a Page would make.
- **File ▸ Export Mind Map** as a PDF, a PNG or OPML. The PDF and the
  picture show the map as it looks, folded branches folded, with a
  margin and without the selection. They are of the whole map as a
  map, whatever the pane shows: the outline, or one branch alone. The
  PDF is a document to print or send: it is drawn in the light colours
  whatever the Mac is set to, and has no paper behind it. The picture
  is the map as it looks on this Mac, light or dark, on its paper, as a
  whiteboard's picture is. The picture is at twice the size and no more
  than 8,000 pixels a side. A topic's picture that the pane has not
  loaded yet is loaded for the export. OPML holds every topic, with its
  note as text. A map in the trash can be exported, as a whiteboard
  there can.

What comes across from a file:

| From | Kept | Not kept |
|---|---|---|
| XMind, both its current files (`content.json`) and XMind 8's (`content.xml`) | Topics in their order, titles, notes, labels, links to the web, pictures, folding, floating topics and where they float, summaries, boundaries, relationships and their words, the shape, and how many main topics are on the right | Styles and themes, links to another topic or to a file, attachments, comments, callouts (which become children), equations and audio, and a picture inside a note: a note's picture could name an address on the web, which the app would then fetch each time the note is shown. A map XMind drew clockwise has its left side read from the top here, where XMind read it from the bottom |
| FreeMind and Freeplane (`.mm`) | Topics, titles, notes, and Freeplane's details as the first part of the note, links, folding, which side, arrows between topics as relationships, clouds as boundaries. The names HTML has for characters and XML has not (`&nbsp;` and the like) are read | Icons other than the common ones, fonts and colours, links to another topic, an arrow from a topic to itself, and Freeplane's summary nodes, which come in as ordinary topics |
| OPML | Topics, titles, `_note` as the note, `url` or `htmlUrl` as a link to the web, and `_status` as a checkbox | Everything else |

- **XMind's markers become emoji** where there is one that says the
  same: a priority its number, a flag, a star, a face, an arrow, a tick
  or a cross. A task marked done becomes a ticked checkbox, and one in
  progress an empty one. A marker with no likeness is left out.
- **An XMind file with several sheets** becomes a section named for the
  file, holding a map for each sheet, named for the sheet. One sheet
  becomes one map, named for the file.
- **A file is read without opening anything outside it or reaching the
  network**, by the readers of zip and XML the core already has. It is
  checked before it is read for being nested too deep to read safely,
  and a file of more than 20,000 topics is cut there and says so in a
  floating topic. No more than 20,000 boundaries and 20,000
  relationships are kept from one file either.

## Saving, two windows, and undo

- **A map is saved a third of a second after the last change**, whole,
  through the call that saves a page, and when its pane closes, and
  when the app quits. A title being typed is in the map at every
  keystroke, and so is a note.
- **A map changed in another window is read again here**, by the rules
  a whiteboard has: unless this one has changes not yet saved, and
  before anything is done in one view every other view of the map hands
  over what it holds. Handing over settles first what that view has
  open: a note, a panel, and a new topic held behind either. So nothing
  a view settles late is saved over what another has done since.
  Typing is one of the things done: a letter typed in a title or a
  note, and an undo there, make every other view hand over first.
- **A title or a note being typed gives way to a later change of it
  made in another view.** A view reads another's change only when it
  has nothing unsaved, so a different title there is the other view's
  later one, and it is shown. Only what is in the text and not yet in
  this view's map, a keystroke on its way, is kept over it.
- **Every change is a step that can be undone**, a hundred of them.
  While the caret is in a title or a note, Command-Z undoes the typing
  there first, and then goes on to the map. Steps are dropped when
  another window's change is read in.
- **Where the reader was**, the scroll, the zoom and which view, is kept
  for each map in each window while the app runs. Going back from
  the outline to the map fits the map again, so only the place in the
  view left showing is kept.

## Menus

- **File ▸ New Mind Map**, and the same in the toolbar's New menu and
  the sidebar's menus, wherever a whiteboard can be made.
- **File ▸ Export Mind Map as PDF…, as PNG…, as OPML…**
- **Note ▸ Make a Mind Map of This Page**, **Make a Page of This Mind
  Map**.
- **A Mind Map menu**: Add Child, Add Sibling, Add Parent, Edit Title,
  Delete Topic Only (which keeps what is under it); Relationship,
  Boundary, Summary; Checkbox, Marker…, Label…, Link…, Picture…, Note;
  Colour; Shape; Look; Fold, Fold All, Unfold All, Show Branch Only.
  Its items are greyed while no map has the keyboard, as the
  Whiteboard menu's are.
- **Edit ▸ Find in Mind Map…**
- **View ▸ as Outline**, Shift-Command-O, and the zoom items a
  whiteboard has, with the keys they have there.
- **No key is taken from anything else.** New Mind Map has none, as New
  Whiteboard has none.
- A mind map holds no notes, as a whiteboard holds none, and the
  sidebar shows it with a symbol of its own.

## How big

A map is saved whole, so it has a size past which it drags. The aim is
a page's: a save under 50 ms, and a keystroke in a title that lays the
map out again in under a frame. It is measured at 2,000 topics, and the
record says what that took: to open, to save, to lay out, to type a
letter and to draw. Titles are measured once and remembered until they
change. The app does not stop a map growing.

## Asked by a second reader, and settled

A reader who had not seen this written read it and the code it leans
on, as its builder would, and asked three things. Each was settled here
and not put to the owner, and each is theirs to overturn.

1. **Which topics does a boundary or a summary hold when the ones it
   names are not next to each other?** The run from the first to the
   last, on one side, with what lies between: see
   [Between topics](#between-topics). The first draft also said in one
   place that a summary with nothing left is removed and in another
   that it becomes an ordinary topic. It becomes an ordinary topic: the
   other reading deletes a branch because something else was moved.
2. **Where are the three real XMind files?** Public samples, fetched,
   and not kept: see [What cannot be checked here](#what-cannot-be-checked-here).
3. **Does Link… find a note by name in a map when a page's does not?**
   No. The first draft had a field that found notes. A page's link
   takes an address only, and links to pages are a piece with a design
   of their own still to come (`docs/status.md`). A map is not to do
   what a page cannot. A note gets onto a map by being dragged from the
   sidebar, and a topic takes a link to a note that was copied with
   Copy Link.

The same reading found what the first draft took for granted that the
code does not do. Each changes the build and not what is built:

- **A title's marks are not a cell's for free.** A cell types as it
  does because it is a block of the page's editor. A title is typed in
  a text view of the map's own, which uses the parts of the editor that
  stand alone: the text engine that measures and draws a cell, rich
  text and its marks, and the two rules that make marks and links as
  you type.
- **The slash menu shares its look only.** The editor's is never opened
  in a cell, lists kinds of block, and keeps its rule for where a `/`
  opens it to itself. The map has a menu of its own in the same view.
- **The whiteboard has no part to share yet.** Its pan, zoom and
  endless canvas are taken out of it into a part both use, as the first
  thing done to the app, under the whiteboard's own tests.
- **A copy is a list in a page only if it carries the editor's own
  kind of copy**, which it does. Plain text is pasted a paragraph to a
  line.
- **An import gives back one note**, which is why several sheets become
  a section and not several maps side by side.
- **The reader of XML refuses a document type**, and so every name for
  a character that XML has not. FreeMind's files are given those names
  before they are read. A file with a document type is refused, as a
  Word file's part is.
- **The reader of JSON stops at 128 levels**, which is a map about
  forty topics deep in XMind's file. An XMind file is read with that
  limit lifted, after its nesting has been counted and found within
  what is safe.
- **A page holds lists about twenty deep**: see
  [Pages, files and export](#pages-files-and-export).
- **A whiteboard's card has no scroll view**, and the layer that is not
  magnified does not move with the canvas. A note's sheet has a scroll
  view of its own and is moved when the canvas is.
- **Command-F is Find in PDF's whatever has the keyboard.** That item
  follows the rule too.

## The Windows app, and older versions

- A library opened by this version cannot be opened by an older one:
  the schema has a fifth version.
- The core's half is the table, the kind, the map as a document, the
  two conversions and the three readers. The Windows app, when it takes
  this, needs a canvas of its own. Until then a map is a note it cannot
  open, in a library it cannot open.

## What cannot be checked here

- A mouse and a trackpad. The canvas is driven in tests by the events a
  drag, a click and a key make, put to the real view in a window nobody
  sees. Whether a drag feels right, and whether the place a branch will
  land is easy to read, are not things a test can say.
- `--snapshot` draws a map in each shape and each look, in light and
  dark, and they are looked at.
- Files written by the programs themselves, beyond a few. The readers
  are tested on files made in the tests to the shape the real ones
  have. The XMind reader's shape was taken from three real files, from
  2018, 2019 and 2026: the samples in the tests of `xmindparser`, an
  open-source reader, fetched on 2026-12-18. It is tried on those by
  hand. The other two readers were tried on 2026-12-19 on three of the
  examples the OPML 2.0 specification gives and on three of Freeplane's
  own maps, the largest of 1,466 topics seventeen deep, and what came
  in was read against the files. None is kept in the repository,
  because they are someone else's. No file written by FreeMind itself
  was tried.
- Whether it is more intuitive than XMind is the owner's to judge.

## Left to the builder

- Names of functions and files, and the order of the work.
- Every measure: gaps, sizes of type, the slant of a fishbone's bones,
  how near a gap a drag must be.
- How each look draws, within what the table says of it.
- How the arrow keys choose the nearest topic.
- The curve a relationship takes. It need not go round what lies
  between its ends.
- Where a summary's bracket and a boundary's frame go in a timeline and
  a fishbone.
- Whether the map glides to its new arrangement. If it does, not in
  tests, and not with Reduce Motion on.
- The symbols in the bar and the sidebar.
