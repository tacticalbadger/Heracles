# Changelog

All notable changes to Heracles are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.8.0] - 2026-12-21

A library folder: the library kept in a folder you choose, in OneDrive,
in iCloud Drive or anywhere on the Mac, and shared by every Mac pointed
at it. Build 14.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0 and
later finds it. To install it by hand, get `Heracles-0.8.0-mac.dmg` from
the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.8.0).

**The library's format moves forward.** The first time this version opens
a library it adds what the folder needs. Nothing that was in it is
changed, and a version before this one will no longer open it.

The library folder has passed its tests and has not had a day's use. It
has not been tried with a real OneDrive or iCloud Drive folder, or on a
second Mac.

### Added

- **A library folder.** **File ▸ Library Location…** chooses a folder,
  and Heracles keeps the library there: one file, `library.heracles`,
  only ever replaced whole, and a file for each picture and PDF. A
  second Mac pointed at the same folder shows the same notes, and a
  change made on one appears on the other while it is running. There is
  no sign-in: the service's own app carries the folder.
- **A working copy on each Mac.** Every window still reads and writes the
  library in `~/Library/Application Support/Heracles/`, so the app never
  waits on the folder, and goes on working when it cannot be reached.
- **What is in the folder is chosen with care.** An empty folder gets the
  library, a folder of other things gets a `Heracles` folder inside it,
  and a library that has never been used, with nothing typed in it,
  gives way without a question.
  Two libraries that both have notes make Heracles ask: **Add This Mac's
  Notes to It** (the default), **Use That Library** or **Cancel**.
- **Pages changed on both Macs are kept twice.** A page, whiteboard or
  mind map, or a task's title or notes, changed on both Macs is kept
  twice: the later version in the note, the earlier beside it, titled
  with the Mac it came from. Anything else changed on both goes to the
  later change. A delete
  reaches another Mac only if the Mac that deleted had seen everything
  done to that thing there. So a page deleted or put in the Trash on one
  Mac can come back if the other added or reordered pages in the same
  notebook before the two had synced. Deleting it again settles it.
- **A working copy put back from a backup, or copied to make a second
  one,** notices that it is in another file and becomes a new working
  copy before it counts anything. What it then changes is kept beside
  what the other Macs hold, and what it did not change catches up.
- **A page that arrives from another Mac always has a place in the
  sidebar.** With every notebook in the Trash or archived, one titled
  `Notebook` is made, or brought back out, and the GitHub board goes
  there too. A page added to a notebook the other Mac archived stays
  inside it.
- **A picture that arrives after its note** shows by itself, in a page,
  on a whiteboard and in a mind map.
- **One line of state** in the sheet, and at the foot of the sidebar when
  something is wrong: the folder cannot be reached, holds another
  library, or its library was written by a newer version, cannot be
  read, or could not be taken in.
- **A copy kept for safety.** Before the first change taken in from the
  folder each day, the library is copied into `backups/`, with its
  pictures and PDFs beside it. The newest five are kept. A copy found
  damaged is renamed aside, never deleted. The library set aside by
  **Use That Library** is kept the same way, and never removed.
- **Conflict copies a service makes** of the library file are taken in
  and moved to the Trash. iCloud's hidden versions of it are taken in,
  and marked resolved once every one of them has been. A file that is
  another library's is left alone.
- `macos/folder-check.sh` runs two copies of the app on one folder, takes
  them through seven steps in turn, and checks both databases are whole.

### Changed

- **The library's format moves forward**, to a sixth schema, which
  adds four tables for the folder and one index, and alters nothing that
  was there. A library this version has opened is refused by 0.7.0 and
  every version before it, which say it was written by a newer version.
  The Windows app cannot open such a library either until it takes this
  core.
- **A field writes only what was typed in it.** A note's title, a task's
  title, notes and location, a column's name, and Rename in the sidebar
  remember what they showed when the caret arrived, write only when the
  text differs from that, and follow a change made elsewhere until then.
  Before, a field left with the caret resting in it wrote its old text
  back over a change made in another window.
- **A save of a page, whiteboard or mind map names the revision it was
  made from.** With no folder chosen, a save does exactly what it did.

## [0.7.0] - 2026-12-21

Mind maps, and XMind, FreeMind and OPML files brought in as mind maps.
The library is whole in its database file when the app is not running.
Build 13.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0 and
later finds it. To install it by hand, get `Heracles-0.7.0-mac.dmg` from
the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.7.0).

**The library's format moves forward.** The first time this version opens
a library it adds what mind maps need. Nothing that was in it is changed,
and a version before this one will no longer open it.

Mind maps have passed their tests and have not had a day's use. Nobody
has made one with a mouse, and only a handful of real XMind, FreeMind and
OPML files have been read.

### Added

- **Mind maps.** A new kind of note, **File ▸ New Mind Map**, that opens
  with its centre ready to type. Type a topic, Tab for a child, Return
  for the next one, and the map arranges itself. The arrow keys go from
  topic to topic, and a branch is dragged to a new place, with the map
  showing where it will land before it is let go.
- **What a topic carries**, from one menu opened with `/`, which is also
  the right-click menu and the **Mind Map** menu: a checkbox, emoji
  markers, labels, one of nine colours, a link, a picture, and a note
  typed with the editor a page has. The bar holds the commonest of them:
  a checkbox, a marker, a note, a colour, the shape and the look.
- **Relationships, boundaries and summaries.** An arrow from one topic to
  another with words on it (**Mind Map ▸ Relationship**, ⌘L), which takes
  the way round that crosses the fewest other topics, a frame
  round a group of siblings, and a bracket over several with a topic of
  its own.
- **Seven shapes and five looks.** Mind Map, Tree to the Right and to the
  Left, Org Chart, List, Timeline and Fishbone, for the whole map or one
  branch; Classic, Boxes, Soft, Bold and Ink, in light and dark. Each
  main branch has a colour of its own.
- **The same map as an outline** (**View ▸ as Outline**, ⇧⌘O), **Find in
  Mind Map…**, folding, and **Show Branch Only**.
- **A page made into a map and a map into a page**, from the Note menu.
  A list pasted on a map becomes topics, and a note dragged from the
  sidebar becomes a topic that opens it.
- **XMind, FreeMind and OPML files come in as mind maps**, from **File ▸
  Import…** or dropped on the sidebar. An XMind file of several sheets
  becomes a section holding a map for each.
- **A map goes out** as a PDF, a picture, OPML or Markdown.
- **Search finds a map** by the words on it.
- `--snapshot` also draws a map in each shape and look, in the dark, as
  an outline and being typed in, and the self-test and the window check
  each make a map and type in it.

### Changed

- **The library's format moves forward again**, to a fifth schema, which
  adds a table for mind maps and alters nothing that was there. A
  library this version has opened is refused by 0.6.0 and every version
  before it, which say it was written by a newer version. The Windows
  app cannot open such a library either until it takes this core, and
  then cannot open a mind map until it has a canvas of its own.

- **The library is whole in `heracles.db` when the app is not running.**
  SQLite writes each change to a log beside the database,
  `heracles.db-wal`, and copies the log into the database when the log
  has grown to about 4 MB or the database is closed. The app never
  closed it: it exits. So through 0.6.0 a small library sat in its log
  for weeks, beside a database file with nothing in it. Nothing was lost
  by that, since SQLite reads the two together, but a copy of
  `heracles.db` alone was an empty library. Now the log is folded in and
  emptied as the app quits, after every editor has saved, and again when
  a library is opened, for a run that ended some other way.

## [0.6.0] - 2026-12-13

Whiteboards, tables, PDFs kept whole, and Word, Excel and CSV files
brought in as pages. A screenshot can be pasted. Build 12.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0 and
later finds it. To install it by hand, get `Heracles-0.6.0-mac.dmg` from
the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.6.0).

**The library's format moves forward.** The first time this version opens
a library it adds what PDFs and whiteboards need. Nothing that was in it
is changed, and a version before this one will no longer open it.

Tables, the new imports, PDFs and whiteboards have passed their tests and
have not had a day's use. No Word, Excel or PDF file but the ones the
tests make has been read, and nobody has drawn on a whiteboard with a
mouse.

### Added

- **Tables.** A note can hold a table. Type `/table`, or choose
  **Format ▸ Table ▸ Insert Table**: three columns and three rows, the
  first a header row. A cell holds text, with every mark, links and line
  breaks.
- **Keys in a table.** Tab and Shift-Tab go to the next cell and the one
  before, with its text selected, and Tab in the last cell adds a row.
  Return is a new line in the cell. ↑ and ↓ go up and down a column, and
  out of the table from its top and bottom rows.
- **Format ▸ Table**, and the same in the menu a right-click brings up in
  a cell: insert a row above or below and a column left or right, move a
  row or a column, delete them, Header Row and Header Column, Align Column,
  Reset Column Widths, Convert to Text, and Delete Table.
- **A column's edge is dragged** to size it, and two buttons, shown while
  the pointer is over a table or the caret is in it, add a row under it
  and a column at its right. A table wider than the page scrolls sideways.
- **Word, Excel and CSV files are imported**, beside Markdown and HTML:
  `.docx`, `.xlsx`, `.xlsm`, `.csv`, `.tsv`. A sheet becomes a table whose
  cells show what Excel showed: a number through its format (`7.5%`,
  `$1,234.50`, a date), a formula as its last result. A Word file comes in
  with its headings, lists, marks, links, tables, pictures and footnotes.
- **A file dropped on the sidebar is imported where it is let go.**
- **Tables in HTML and Markdown come in as tables**, from a file and from
  a paste out of a web page or a spreadsheet, and Markdown export writes
  them. A table copied alone is offered as tab-separated text, which a
  spreadsheet pastes as cells.
- `--snapshot` also draws a note with a table (`table`, `table-dark`), and
  the self-test and the window check each import a CSV file and type in a
  cell of it.
- **PDFs are imported, and kept whole.** A `.pdf` from **File ▸ Import…**
  or dropped on the sidebar becomes a note that shows the PDF itself, in
  the Mac's own PDF view: its pages as laid out, to scroll, zoom, select
  and copy from. The file is copied into the library and can be had back
  exactly as it came in, with **File ▸ Export PDF…**.
- **A bar over a PDF's pages**: thumbnails, the page and how many there
  are (type a number to go to it), zoom out, in and to the pane's width,
  and a field that finds a word, with Return for the next and Shift-Return
  for the one before. **Edit ▸ Find in PDF…** (⌘F) goes to the field.
- **Search finds a PDF by the words in it.**
- **Note ▸ Make a Page of Its Text** makes an ordinary page of a PDF's
  text, right after it. A PDF with more than 200 pages or about 1 MB of text
  makes a page with pages inside it.
- **A long PDF is imported without holding the window still.** The foot
  of the sidebar says what is coming in.
- `--snapshot` also draws a PDF note (`pdf`, `pdf-dark`), and the
  self-test and the window check each import a PDF drawn for the purpose.
- **Whiteboards.** A new kind of note, **File ▸ New Whiteboard**: an
  endless canvas to pan and zoom, from a tenth of its size to four times.
- **Cards.** A card is put anywhere on a board and made any width, and
  holds real note content, typed in place with the editor a page has:
  headings, lists, checklists, tables, pictures, the slash menu and the
  Format menu. A sticky note is a card with a colour.
- **Links, shapes, arrows and a pen.** A note dragged from the sidebar
  becomes a link that opens it. Rectangles, ellipses and diamonds in nine
  colours. An arrow drawn from one thing to another stays joined to both
  as they move. A pen draws strokes, which are smoothed.
- **Working on a board.** Select with a click, Shift-click or a box.
  Move with a drag or the arrow keys, and Option-drag a copy. Size one
  card or shape by its handles. Things snap to each other's edges and
  middles. Group, ungroup, bring to front, send to back, cut, copy,
  paste, duplicate, and a hundred steps of undo.
- **Whiteboard ▸ Arrowheads** sets an arrow's heads: at its end, at both
  ends, or none.
- **Blocks copied in a page are pasted on a board as a card holding
  them**, and a card copied on a board is pasted in a page as its blocks.
- **A Whiteboard menu**, a bar over the canvas with the tools, the colour
  and the zoom, and **View ▸ Zoom In, Zoom Out, Actual Size, Zoom to
  Fit**.
- **File ▸ Export Whiteboard as PDF…** and **as PNG…**. The PDF keeps a
  card's text as text.
- **Search finds a whiteboard by the words on it**, and a picture or text
  pasted onto a board, or a picture file dropped on one, arrives in a
  card.
- `--snapshot` also draws a whiteboard (`whiteboard`, `whiteboard-dark`,
  `whiteboard-zoomed`), and the self-test and the window check each make
  one and type in a card on it.

### Fixed

- **A screenshot on the clipboard can be pasted into a note.** With only
  a picture on the clipboard, Edit ▸ Paste was greyed out and Command-V
  did nothing: the text view was asked whether there was anything to
  paste, and it knows text and no pictures. The editor answers now. A
  picture is still not pasted into a table's cell or a code block, which
  hold text only, and Paste is greyed there to say so.

### Changed

- **An HTML table of text is no longer read as loose paragraphs.** One
  that lays a page out, with pictures or other tables in it, still is.
- **A page takes 10,000 cells of tables, and 1 MB of text in them.** A
  longer sheet is cut and a line under the table says which rows were
  left out. A workbook whose
  sheets together are more becomes a page for each sheet.
- The core has two more crates, `miniz_oxide` and `roxmltree`, and reads
  the zip container of a Word or Excel file itself.
- **The library's format, with PDFs and whiteboards.** It gains a
  folder, `files/`, and three tables, and nothing that was in it is
  altered. Once this version
  has opened a library, a version before it will not: it says the library
  was written by a newer version of Heracles. Tables alone do not change
  the library: a version before them shows a table as a block it does not
  know, which it keeps.
- **Command-D duplicates what is selected on a whiteboard** while one
  has the keyboard. Everywhere else it duplicates the note, as before.
- **A note dragged in the sidebar can also be dropped on a whiteboard.**
  In the sidebar it is still moved.
- **A PDF with a password is kept and shown, and its text is not read**
  into the library, so search does not find it by its words. A PDF that
  forbids copying is found by its words, and no page is made of its text.

## [0.5.4] - 2026-12-11

Every emoji, for an icon and in the text. Build 11.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0 and
later finds it. To install it by hand, get `Heracles-0.5.4-mac.dmg` from
the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.4).

### Added

- **Every emoji can be chosen.** The panel a note's icon is chosen from,
  and a callout's, holds Unicode's whole list in its nine groups: Emoji
  18.0, 3,963 emoji, shown as 1,923 with their skin tones on them. It held
  48 for a note and 12 for a callout. A word typed finds one by its name
  or by another word for it ("heart", "happy", "france"), and Return takes
  the first found. ↓ goes into the pictures, where the arrow keys move and
  Return or Space chooses. What was chosen lately comes first.
- **Skin tones.** A menu in the panel sets the tone every emoji that has
  one is shown and chosen in, and it is remembered. A right-click on a
  picture offers every tone of it, and for two people every pairing of
  two, whatever the menu is set to.
- **Insert Emoji…** in the menu a right-click brings up on text, also in a
  code block, and **Emoji…** in the Format menu. The emoji goes where the
  click was. The word a right-click selects is left as it is. Text you had
  selected yourself is replaced, as typing would replace it.
- **An emoji the Mac has no picture for is left out**, so that nothing is
  offered as a box with a question mark in it. The emoji font is asked,
  not the system's version. On macOS 27.0.1 that is 19 of the newest.
- The list is in the core (`core/src/emoji/`), so that the Windows app can
  offer the same one, and what is chosen is a standard sequence either can
  store and read back. `tools/emoji/generate.py` writes it from Unicode's
  own files: `BUILDING.md` says how.
- `--snapshot` also draws the panel as it opens for an icon
  (`emoji-panel`), and in the dark with a word typed and a skin tone
  chosen (`emoji-search`).
- `macos/window-check.sh` puts a right-click to a note's text in the
  running app, chooses Insert Emoji… and an emoji from the panel that
  opens, and checks where it landed. Then it opens the panel for the
  note's icon and sets one.

### Changed

- The emoji the old panels offered are still there, first, as Suggested.
- The field in the panel looks for an emoji by a word. It was "Or type
  one", and took the first character typed, whatever it was. An emoji or a
  sign typed or pasted there can still be chosen. A letter cannot be an
  icon any more.
- The app carries Unicode's license notice, beside Sparkle's
  (`Contents/Resources/Licenses/Unicode.txt`): the list is made from
  Unicode's data.

## [0.5.3] - 2026-12-02

Panes that are arranged by dragging. Build 10.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0, 0.5.0
and 0.5.2 finds it. To install it by hand, get `Heracles-0.5.3-mac.dmg`
from the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.3).

### Added

- **Panes are arranged by dragging.** A pane is picked up by the grip at
  the start of its row of tabs, with every tab in it. A tab is picked up
  by itself, as before. Let go on a side of a pane, it takes that half.
  Let go in the middle, it joins that pane's tabs. Where a pane's edge is
  also the edge of a group of panes, the last 24 points lead to the side
  of the whole group, so two panes side by side can have a third across
  the bottom of both, and the edge of the window is always the whole
  window's. The half it would take is tinted while it is held. Nothing
  counts panes, limits how deep they are split, or fixes which way.
- Split Left and Split Up in a tab's menu, beside Split Right and Split
  Down.
- `--snapshot` also draws three panes as dragging arranges them
  (`panes-arranged`), and a pane held over another with the half it would
  take tinted (`pane-drop`).
- `macos/window-check.sh` drags a pane and a tab in the running app, by
  putting a drag to the view that takes one, and checks how the window's
  panes are laid out afterwards.

### Changed

- While a tab or a pane is dragged, each pane of its window is covered by
  what takes the drop. A tab let go over a note lands there. It used to do
  nothing, or type its own name into a title that was being typed.
- A pane among others always has its row of tabs, where its grip is, even
  with no tab in it.

### Fixed

- **A divider in a long row of panes.** No pane could be dragged under 12%
  of its split. In a row of nine each pane has less than that to begin
  with, and a divider there jumped to one place and stayed. In a longer
  row a pane could be given less than no room. The least is now 12%, or a
  quarter of what the two panes beside the divider have between them.

## [0.5.2] - 2026-12-02

A sidebar that is arranged by dragging, underline, headings that fold, and
a `/` menu that shows everything it has. Build 9. There is no 0.5.1.

It arrives in the app: **Heracles ▸ Check for Updates…** in 0.4.0 and
0.5.0 finds it. To install it by hand, get `Heracles-0.5.2-mac.dmg` from
the [release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.2).

### Added

- **The sidebar can be arranged by dragging.** Any note in a notebook can
  be picked up: a section, a page, a to-do list, the GitHub board, and the
  notebook itself, by its heading. Let go between two rows, it goes there.
  Let go on a notebook, a section or a page, it goes inside at the end, and
  that row opens to show it. A notebook moves among the notebooks. A row
  under Favorites moves the note itself. Nothing goes inside itself, or
  inside a to-do list or the GitHub board, which show a board and not what
  is under them: let go on one, a note lands beside it. Favorites, Archive
  and Trash keep their own order and take no drops.
- **Underline.** ⌘U, Format ▸ Underline, and Underline in the menu on
  selected text. Underlined text keeps its underline when it is pasted or
  imported from HTML. Markdown has no underline, so an export writes it as
  `<u>…</u>`, which an import reads back. The underline a web page draws
  under its links is not taken for one.
- **Toggle heading 1 to 3**, in the `/` menu and under Turn Into: a
  heading that folds what is under it. It is a Toggle whose first line is
  the heading, so nothing about how a note is stored is new.
- The `/` menu finds a block by the other words for it as well as by its
  title: "collapsible" and "fold" for a toggle, "separator" and "line" for
  a divider, "header" for a heading, "checkbox" for a task list.
- `--snapshot` also draws the `/` menu with every block in it
  (`editor-menu-all`), the sidebar with its tree open (`sidebar-open`) and
  the sidebar with a search typed into it (`search`).
- `macos/window-check.sh` drags in the running app's sidebar, by putting a
  drag to it the way the system does, and checks where the note ended up.

### Changed

- The sidebar's list is the system's outline view, in place of a SwiftUI
  list, which is what lets its rows be dragged. The search field above it
  is the app's own. Both are meant to look and work as they did. (Not yet
  tried by hand: see `docs/status.md`.)

### Fixed

- **The `/` menu shows everything it has.** It drew nine of its rows and
  gave no sign of the rest, so Callout, Toggle, Divider and Code could only
  be reached by pressing ↓ past the last row in sight, or by typing their
  names. The list now scrolls with the wheel and the trackpad, a click
  chooses the row under the pointer wherever the list is, and a scroll bar
  is drawn the whole time there are rows out of sight.

## [0.5.0] - 2026-11-30

A board for GitHub issues. And what the Windows app (0.3.1) could do and
the Mac app could not, brought across.

This is the first version to arrive in the app: **Heracles ▸ Check for
Updates…** in 0.4.0 finds it. To install it by hand, get
`Heracles-0.5.0-mac.dmg` from the
[release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.0).

### Added

- **GitHub issues as a board.** File ▸ GitHub Issues opens the library's
  one GitHub board. Connect it to a GitHub account, choose which
  repositories it may see, and their issues become cards: every repository
  on one board, with a menu to show all of them or one.
  - The columns are GitHub's own issue statuses (Backlog, Todo, In
    progress, In review, Done, Not planned, Duplicate) and one more, New,
    where an issue lands when it is first seen. Moving a card sets the
    status on GitHub, a status changed on GitHub moves the card, and the
    three closed columns close the issue with that reason. In a repository
    that has no statuses yet the closed columns work the same, and the open
    ones are your own arrangement.
  - A card is a card: notes, subtasks, priority, dates, a location and
    reminders, which stay on your Mac. Its title, description, labels and
    comments are the issue's, and are changed on GitHub when you change
    them. A description is written as a draft and goes to GitHub when you
    send it. New issues are filed from the board.
  - Signing in is a code typed at github.com. Heracles asks for issues and
    nothing else: it cannot read code. The sign-in is kept in the keychain,
    there is no server in between, and GitHub is asked only while the
    board, or a card of it, is on screen.
  - It is new: it has passed its tests, and has not had a day's use.
    `docs/status.md` says what has and has not been tried.
- **A board's columns can be renamed and moved.** Click a column's name to
  change it, where it stands. The **…** button beside it, and a right-click
  on the heading, move the column left or right and delete it. Until now a
  column could only be deleted.
- **A task opens in a window of its own**, in place of a sheet over the
  board. The board stays in reach behind it, each task that is opened has
  its own window, and a task asked for again brings its window forward. The
  window is called what the task is called, closes when the task is deleted
  or its list goes to the trash, and its button says Close. A subtask that
  is made a card becomes the task its window starts from.
- **File ▸ New Window** (⌥⌘N) opens another window on the library. The
  File menu's own commands had taken the place of the system's item, and
  there was no way left to ask for a second window.
- **Format ▸ Divider.**
- Return, or the down arrow, in a note's title moves on into the note.
- A right-click on a search result in the sidebar offers what a right-click
  on the note does.
- `macos/window-check.sh` checks the running app's menus and windows, in a
  copy of the build with an identifier and a library of its own.

### Fixed

- A reminder follows its task when the task is renamed. The notification
  kept the old name.
- An import says which files could not be read, each by name. A file that
  failed was passed over in silence when a later one came in.
- When something goes wrong the app says it in plain words. It showed the
  error's internal name around them.
- A field of a task (its title, notes and location) is saved when the
  keyboard leaves it, and shows a change made elsewhere unless it is being
  typed in. Quitting takes the keyboard from a title or a task's field
  first, so that what is still being typed there is handed over. (Not yet
  tried by hand: see `docs/status.md`.)
- A run on a library named in `HERACLES_DATA_DIR` leaves the system's
  reminders alone. It used to take back the real library's and schedule
  its own.
- Text dropped on a board that is not one of its cards (a tab, a card of
  another board) is no longer taken for a card.
- A picture named by a `file://` address on another machine is left as
  written when a file is imported. Its address was read as a path on this
  Mac.

### Removed

- **The original app.** Heracles began as an app built on web technology
  (version 0.1), which lived in this repository beside the native Mac app.
  It is gone from the repository, with everything that built, signed and
  released it and the documents that described it. Heracles is the native
  Mac app. The app still brings across a library that the original left
  behind, the first time it starts.
- **The downloads of versions 0.2.1 to 0.3.3.** Their release pages were
  deleted on 2026-11-24, because those builds held file paths from the Mac
  they were made on. The entries below are kept as the record of what each
  one changed. 0.4.0 is the oldest version that can be downloaded.

### Changed

- **The library gains tables for the GitHub board the first time this
  version opens it.** Nothing that was there is altered. A version before
  this one will no longer open the library.
- The first time this version starts, it may open one window without the
  tabs the last one had. The windows on the library have a name now, so
  that the menu can open another, and the system keeps a window's place
  and its panes under that name. No note is affected.
- `docs/status.md` replaces `docs/review-and-native-rewrite.md`: what is
  built, the choices behind it, what is missing and what has not been
  checked. `BUILDING.md` covers the native app only.
- The copy an import makes of the original library is now named
  `heracles-original-<time>.sqlite`. Copies made earlier keep their names.

## [0.4.0] - 2026-11-24

The native Mac app updates itself from this version on. It is the last one
to download by hand: get `Heracles-0.4.0-mac.dmg` from the
[release page](https://github.com/tacticalbadger/Heracles/releases/tag/v0.4.0),
open it, and drag Heracles onto the Applications folder beside it. Versions
0.3.3 and earlier have no updater and cannot be told that this one exists.

### Added

- **Updates over the air.** The app looks for a new version once a day and
  from **Heracles ▸ Check for Updates…**, shows what changed, and installs
  it when you agree. Installing restarts the app, after every editor has
  saved. **Heracles ▸ Check for Updates Automatically** turns the daily look
  off. Keep the app in the Applications folder for this to work.
- An update is installed only if it carries the developer's signature: the
  feed that announces it and the archive itself are both checked against a
  key built into the app, before anything is unpacked. A check sends the
  app's version and the Mac's language setting, and nothing about your
  notes.
- The updater is [Sparkle](https://sparkle-project.org) 2.10.1, the app's
  first dependency that is not built from this repository. Its window is a
  native one. Release notes are written in Markdown, which it draws as
  text, so the app still has no web view.
- `macos/publish.sh` publishes a release on GitHub: as a draft first, with
  the update feed attached, and only after checking that the feed, the zip
  and the notarization all belong together. `macos/update-rehearsal.sh`
  rehearses a whole update on one Mac, including the updates that must be
  refused. [`BUILDING.md`](./BUILDING.md#releasing) has both.

### Changed

- `macos/release.sh` signs the zip with the update key, writes the feed,
  and stops before building when the build number has not gone up. It finds
  the signing certificate in the keychain; no name is written in the script.

### Fixed

- The app no longer contains file paths from the Mac it was built on.
  Version 0.3.3 held 150 of them, left by the Rust compiler for its error
  messages, each naming the build Mac's home folder.

## 0.3.3 - 2026-11-23

A new icon. Nothing else in the app has changed since 0.3.0.

### Changed

- **A new app icon that shows what the app is for**: a notebook page with a
  heading, a ticked item, an empty one, and lines of text. It replaces the
  letter H of 0.3.2. By default it is a cream page on terracotta, and in the
  dark icon style of macOS 26 and later a terracotta page on black.

## 0.3.2 - 2026-11-23

The app gets an icon. Nothing else in the app has changed since 0.3.0.

### Added

- **An app icon**: an H made of two columns, cream on terracotta. It is a
  layered icon, so macOS 26 and later draw it in each of their icon styles,
  where the dark one is terracotta on black. Earlier versions of macOS show
  the light one. Its source is `macos/Icon/Heracles.icon`, compiled by
  `macos/make-icon.sh`.

## 0.3.1 - 2026-11-23

The app as a disk image. The app itself is the same as 0.3.0.

### Added

- **A disk image download.** `macos/release.sh` now also makes
  `Heracles-<version>-mac.dmg`: the app beside a link to the Applications
  folder. The image is signed, notarized and stapled, as the app in it is.
  The zip of the same app is still published beside it.

## 0.3.0 - 2026-11-22

The second preview. The editor is now native, and the download is
notarized, so it opens without a detour through System Settings. A
universal app for macOS 14 or later. It does not update itself.

### Added

- **The editor is native.** The web editor in a web view is gone, and with it
  the last web technology in the native app. Each block's text is a system
  text view, so typing, selection, spelling, text replacement, dictation and
  input methods behave as they do in every other Mac app. The app no longer
  loads WebKit or bundles any JavaScript.
- **Blocks.** Paragraphs, headings, bullet, numbered and task lists nested to
  any depth, quotes, callouts, toggles, code blocks with a language menu,
  dividers, images and column layouts with dividers to drag. Notes written
  with the web editor open unchanged: the stored format is the same.
- **Keys.** Return splits a block and ends a list on an empty item. Backspace
  at the start of a block joins it to the one above. Tab and Shift-Tab indent
  and outdent list items. The arrow keys cross from block to block and keep
  their column. Shift with an arrow at the edge of a block, a drag from one
  block into another, or a second Select All selects whole blocks, which can
  be copied, cut, deleted, moved or indented together.
- **Markdown as you type.** `# `, `- `, `1. `, `[] `, `> `, ` ``` ` and `---`
  at the start of a line make the block. `**bold**`, `*italic*`, `` `code` ``
  and `~~struck~~` make the mark. A web address becomes a link when the space
  after it is typed.
- **Slash menu.** `/` where a word could start lists the kinds of block, and
  narrows as you type.
- **Block handle.** The handle beside the block under the pointer adds a block
  below, drags the block to a new place or to the right-hand end of another to
  make columns, and opens a menu to turn the block into another kind,
  duplicate it, copy a link to it or delete it.
- **Format menu**, with shortcuts for bold, italic, strikethrough, code,
  headings and lists. ⌘K links the selected text, and is still Quick Open when
  nothing is selected.
- **Undo and redo for the whole note**, not one block at a time.
- **Copy and paste.** Blocks copy to other apps as Markdown, and back into
  Heracles as blocks. Rich text from other apps still goes through the core's
  allow-list. A web address pasted over selected text links it. Pictures can
  be pasted, or dropped in as files.

### Changed

- The download is notarized by Apple and has its ticket stapled.
- A click on a link opens it. The web editor wanted ⌘-click.
- The build no longer needs Node.js. `macos/release.sh` also accepts an
  Apple ID with an app-specific password, and checks the credentials with
  Apple before it builds.

### Removed

- The web editor in a web view, and WebKit with it.
- The floating toolbar over selected text. The Format menu, its shortcuts and
  the context menu do its job.

## 0.2.1 - 2026-11-22

The first preview of the native Mac app: a universal app for macOS 14 or
later. It was signed with the Developer ID certificate and **not
notarized**, so macOS refused to open it the first time. It did not update
itself.

### Added

- **Native Mac app, first stage** — the start of the app in Swift over a
  Rust core.
  - `core/` is **heracles-core**, a Rust library that owns the data: a SQLite
    schema with foreign keys and WAL, one write transaction per user action,
    documents stored as block JSON in ProseMirror's shape, images in a
    content-addressed store outside note content, FTS5 search, and a change
    feed that tells every window what each write touched.
  - A one-time importer brings the original app's library
    (`heracles.sqlite`) across: it backs the old database up first, only reads it, converts each
    note's HTML to block JSON, moves base64 images into the image store, and
    repairs what the old schema allowed and the new one does not (orphaned
    notes, cards in no column), reporting every repair.
  - `macos/` is the app: a SwiftUI shell (sidebar, search, kanban board,
    multiple windows) over the core through UniFFI bindings, with a web
    editor hosted in a web view until a native block editor replaced it.
  - Build with `macos/build-app.sh`. See
    [`BUILDING.md`](./BUILDING.md#building).
- **Native Mac app, second stage** — the pieces the first stage left out:
  - **Panes and tabs.** Split a window right or down, as deep as you like,
    drag the dividers, drag tabs between panes, and ⌘-click a note in the
    sidebar to open it beside the current one. Each window remembers its
    layout.
  - **Block handle in the editor.** Hover a block for its handle: drag to
    reorder or to make columns, + to add a block, ⋮⋮ for a menu with copy
    link, duplicate, delete and "turn into". Selecting text shows the
    formatting toolbar.
  - **Task details.** Click a card for its notes, priority, due date,
    deadline, location, labels, reminders, nested subtasks and comments.
  - **Reminders** are scheduled as system notifications, so they arrive
    whether or not the app is open. Clicking one opens its todo list.
  - **Import and export.** Import Markdown and HTML files as pages, with the
    pictures beside them brought into the image store. Markdown images are
    now image blocks, not links. Export a note as Markdown, with its pictures
    copied into a folder beside the file.
  - **Quick Open (⌘K)**, an icon picker, and a menu bar with shortcuts.
  - **Links to blocks.** "Copy link to block" gives a `heracles://` link that
    opens the note and scrolls to the block.
  - **Paste goes through the core.** Rich text pasted into the editor is
    converted by the same allow-list as an import.
  - **`macos/release.sh`** builds a universal app, signs it with the
    Developer ID certificate under the hardened runtime with no exceptions,
    notarizes it and staples the ticket.

## 0.2.0 - 2026-11-22

Published on GitHub without its download, by mistake. The repository's
releases are immutable, so the file could not be added afterwards. 0.2.1 was
the same app with the download attached.

## 0.1.0

The original app, built on web technology: a local-first, hierarchical
notebook with a block editor, split panes and kanban boards. It is no
longer in this repository. The native app replaced it from 0.2.1 on.

[0.8.0]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.8.0
[0.7.0]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.7.0
[0.6.0]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.6.0
[0.5.4]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.4
[0.5.3]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.3
[0.5.2]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.2
[0.5.0]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.5.0
[0.4.0]: https://github.com/tacticalbadger/Heracles/releases/tag/v0.4.0
