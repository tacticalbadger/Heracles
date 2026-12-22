# Heracles

<img src="macos/Icon/Heracles.png" width="128" alt="The Heracles app icon: a notebook page with a heading, a checklist and lines of text">

A local-first, hierarchical notebook for macOS: pages in notebooks, a block editor with tables, whiteboards of cards that hold real notes, PDFs kept beside your notes, split panes and kanban boards. Everything is stored on your Mac, in one SQLite database and a folder beside it.

Heracles is a native Mac app, written in Swift over a Rust core.

## Status and download

The native app is a preview. The latest build is on the [releases page](https://github.com/tacticalbadger/Heracles/releases): a universal app for macOS 14 or later. Download the `.dmg`, open it, and drag Heracles onto the Applications folder beside it.

- The build is signed with a Developer ID certificate and notarized by Apple, so it opens like any other downloaded app.
- From 0.4.0 on it updates itself. It looks for a new version once a day and from **Heracles ▸ Check for Updates…**, shows what changed, and installs it when you agree. **Check for Updates Automatically** turns the daily look off. Keep the app in Applications for this to work.
- Version 0.3.3 and earlier cannot update themselves. Install a current version by hand once, and later ones arrive in the app.
- Nobody has used it day to day yet. It passes its automated tests, which cannot move a mouse.
- If the original Heracles app (version 0.1) left a library on your Mac, it is copied into the new database the first time the app starts. See [Data storage](#data-storage).

What is built, what is missing and what has not been checked is recorded in [`docs/status.md`](./docs/status.md).

## Features

- **Notebooks, sections and pages** in a sidebar, nested as deep as you like, with favorites, archive and trash. Trashing, restoring and deleting apply to a page and everything under it.
- **Panes and tabs.** Split a window right or down, drag the dividers, and drag tabs between panes. Drag a pane by the grip in its row of tabs, or a tab, to any side of any pane or group of panes: two side by side over one across the bottom, or any other arrangement. Each window remembers its layout, and any number of windows can be open on the same library (**File ▸ New Window**).
- **Block editor.** Headings, lists, task lists, quotes, callouts, toggles, code blocks, images, tables and column layouts. Each block's text is a system text view, so typing, selection, spelling and dictation work as they do across the Mac.
- **Tables.** Type `/table`, or choose **Format ▸ Table ▸ Insert Table**. Tab goes from cell to cell and adds a row after the last, Return is a new line in a cell, and the arrow keys go up and down a column. Rows and columns are added, moved and removed from **Format ▸ Table** or a right-click, a column's edge is dragged to size it, and a table has a header row, a header column and columns aligned left, centre or right. A cell holds text, with every mark and links.
- **Whiteboards.** A whiteboard is a note that is an endless canvas, to pan and zoom. Cards go anywhere on it and are any size, and each holds real note content, typed in place with the same editor a page has: headings, checklists, tables, pictures. A sticky note is a card with a colour. A note dragged from the sidebar sits on a board as a link that opens it. There are shapes, arrows that stay joined to what they connect, and a pen. Things are moved, sized, snapped into line, grouped, put in front and behind, copied and undone, a board is exported as a PDF or a picture, and search finds a board by the words on it. **File ▸ New Whiteboard.** See [Whiteboards](#whiteboards).
- **Mind maps.** A mind map is a note typed from the keyboard that arranges itself: type, Tab for a child, Return for the next topic. A topic carries a checkbox, emoji markers, labels, a colour, a link, a picture and a real note, all from one menu opened with `/`. Relationships, boundaries and summaries, seven shapes, five looks, the same map as an outline, a page made into a map and a map into a page, XMind, FreeMind and OPML files brought in, and a map exported as a PDF, a picture, Markdown or OPML. **File ▸ New Mind Map.** See [Mind maps](#mind-maps).
- **PDFs, kept whole.** A PDF is imported as a note that shows the PDF itself: its pages as laid out, in the Mac's own PDF view, to scroll, zoom, select and copy from, with thumbnails and a field to find a word. Search finds a PDF by the words in it. **Note ▸ Make a Page of Its Text** makes an ordinary page of its text to edit, and **File ▸ Export PDF…** gives the file back exactly as it came in. See [Importing files](#importing-files).
- **Markdown as you type**, a slash menu of blocks, and a Format menu with the usual shortcuts.
- **Every emoji.** A note's icon, a callout's icon and the text itself take any emoji in Unicode's list, from one panel: find one by a word, choose a skin tone, and see what you chose lately first. In the text it is **Insert Emoji…** on a right-click, or **Format ▸ Emoji…**. Emoji your Mac has no picture for are left out.
- **Blocks you can pick up.** Each block has a handle to drag it, make columns with it, duplicate it, turn it into another kind of block, or copy a link to it. Whole blocks can be selected, copied and moved together.
- **Kanban boards.** A todo list is a board with your own columns, which you can rename and reorder. A card opens as a task in a window of its own, so the board stays in reach and several tasks can be open at once. Tasks carry notes, priority, a due date, a deadline, labels, a location, reminders, comments and subtasks nested to any depth.
- **GitHub issues as a board.** Connect a GitHub account and the issues of the repositories you choose become cards on one board, in GitHub's own statuses. Moving a card sets the status on GitHub, and titles, descriptions, labels and comments go both ways. What a card has besides (notes, subtasks, priority, dates, reminders) stays on your Mac. See [GitHub](#github). New in 0.5.0.
- **Reminders** arrive as system notifications, whether or not the app is open.
- **Search** across every note's title and text.
- **Quick Open** (⌘K) to jump to a note by name.
- **Import and export.** Import Markdown, HTML, Word (`.docx`), Excel (`.xlsx`) and CSV files as pages, and PDFs as themselves, from **File ▸ Import…** or by dropping them on the sidebar. A sheet comes in as a table showing what Excel showed, and a Word file with its headings, lists, tables and pictures. Nothing is saved back as Word or Excel. Export a note as Markdown with its pictures beside it. See [Importing files](#importing-files).
- **Links between notes.** `heracles://` links open a note, or scroll to one block of it.
- **A library folder.** Keep the library in a folder you choose, in OneDrive, in iCloud Drive or anywhere on the Mac, and a second Mac pointed at the same folder shows the same notes. There is no sign-in: the service's own app carries the folder. Choose it in **File ▸ Library Location…**. See [A library folder](#a-library-folder).

## GitHub

**File ▸ GitHub Issues** opens the board. There is one to a library.

Connecting takes two steps, both on GitHub's own pages in your browser:

1. **Sign in.** Heracles shows a code, and you type it at github.com. Type a code only if you asked for it in Heracles.
2. **Choose repositories.** You install the app Heracles is registered as, [Heracles Notes](https://github.com/apps/heracles-notes), on your account or an organization, and pick which repositories it may see. It asks to read and write issues and for nothing else: it cannot read code.

Then:

- Every issue is a card. An issue first seen lands in **New**, unless GitHub already has it at Todo or further, in which case it goes straight there. The other columns are GitHub's statuses.
- Moving a card sets the issue's status. **Done**, **Not planned** and **Duplicate** close it with that reason, and moving it back reopens it. A status changed on GitHub moves the card the next time Heracles looks.
- Issue statuses are a preview on GitHub's side. In a repository without them the three closed columns work the same, and the open ones are kept in Heracles only.
- Title, description, labels and comments are the issue's. A description is typed as a draft and goes to GitHub when you press **Send to GitHub**.
- Notes, priority, dates, location, reminders and subtasks are yours, and never leave your Mac.
- What Heracles does on GitHub shows there as you, with the app's badge beside your picture.
- Nothing that happens on GitHub deletes a card. If an issue is deleted there, its card stays, marked, until you remove it.

What goes where:

| What | Where |
|---|---|
| The sign-in | Your Mac's keychain, and nowhere else |
| Issues as last seen, private repositories' included | The library, as plain text like your notes |
| Requests | To `api.github.com` and `github.com`, and only while the board or one of its cards is on screen |
| Anything at all | Not to a server of Heracles' own. There is none |

To sign out, use the menu under your name on the board. To withdraw Heracles' access altogether, revoke it in your GitHub settings, under Applications.

## Importing files

A file becomes a page that is edited like any other, and the file itself is not kept. A PDF is the exception: what a PDF is, is its layout, so it is kept whole and shown as it is.

| File | Becomes |
|---|---|
| Markdown, HTML | A page, with tables as tables and the pictures beside the file brought in |
| Word (`.docx`) | A page: headings, lists, bold, italic, underline and strikethrough, links, tables, the pictures inside the file, footnotes at the end |
| Excel (`.xlsx`, `.xlsm`) | A page with a table for each sheet, under the sheet's name. A cell shows what Excel showed: a number through its format, a formula as its last result |
| CSV, TSV | A page with one table |
| PDF | A note that shows the PDF. The file is copied into the library, and its text is kept beside it for the search |
| XMind (`.xmind`) | A mind map: topics in their order, titles, notes, labels, links to the web, pictures, folding, floating topics, summaries, boundaries and relationships. A file of several sheets becomes a section holding a map for each |
| FreeMind, Freeplane (`.mm`) | A mind map: topics, titles, notes, links, folding, which side, arrows as relationships and clouds as boundaries |
| OPML (`.opml`) | A mind map: topics, titles, notes, links and checkboxes |

- **A page takes 10,000 cells of tables**, which is 1,000 rows of ten columns, with 1 MB of text in them, and a table 50 columns. A note is saved whole as it is typed in, and that is what keeps it quick. A longer sheet is cut, and a line under the table says which rows were left out. A workbook whose sheets together are more than that becomes a page for each sheet.
- **The first row of a sheet or a CSV file is made the header row.** That is a guess. **Format ▸ Table ▸ Header Row** turns it off.
- **A table that only lays a page out** comes in as its text when it holds pictures or other tables. One of plain text comes in as a table, and **Convert to Text** turns it back.
- **Left out:** in Word, comments, headers and footers, fonts, colours and alignment; in Excel, formulas themselves, charts, pictures, colours and column widths. The old `.doc` and `.xls`, and files with a password, are not read.
- A Word, Excel, XMind, FreeMind or OPML file is read without opening anything outside it or reaching the network.
- **Left out of mind map files:** styles and themes, links to another topic or to a file, attachments, comments, equations and audio, icons with no emoji like them, and a picture inside a note. A file of more than 20,000 topics is cut there and says so.

About PDFs:

- **A PDF up to 256 MB is taken.** A long one takes a moment to read, and the foot of the sidebar says so while it comes in. The window stays in use meanwhile.
- **A scanned PDF is kept and shown, and not found by its words:** it has pictures of pages and no text. The same goes for a PDF with a password, which asks for it when it is opened. Its text is never written into the library.
- **A PDF that forbids copying is found by its words, and its text is not copied out:** no page is made of it and it is not exported as Markdown. Preview treats such a PDF the same way.
- **A page made of a PDF's text holds 200 of the PDF's pages and about 1 MB.** A longer PDF makes a page with pages inside it, named for the pages each holds. What is kept of a PDF's text for the search has a limit too: 16 MB, which is thousands of pages.
- **A link in a PDF is followed only to a web or a mail address.** A PDF is shown by the system's own reader, which runs nothing a PDF carries.
- **The file leaves the library when its note is deleted for good,** and no other note shows the same file.
- **Left out:** writing on a PDF (highlights, notes, filling a form, signing), printing, and opening a PDF at the word a search found.

## Whiteboards

**File ▸ New Whiteboard**, or New Whiteboard in the sidebar's menus, makes one. It is a note like any other: it is named, moved, duplicated, linked to and trashed, and opens in a pane or two.

| To | Do this |
|---|---|
| Move about | Scroll to pan. Pinch, or hold Command and scroll, to zoom. Hold Space and drag to pan with the mouse. **View ▸ Zoom to Fit** (⌘9) shows the whole board, and ⌘0 its true size |
| Make a card | Double-click empty canvas, or choose Card (C) or Sticky Note (S) in the bar and click. Drag with Card to set its width |
| Type in a card | Double-click it, or select it and press Return. Escape, or a click elsewhere, ends the typing |
| Make a shape | Rectangle (R), Ellipse (O) or Diamond (D), then drag, or click for one of the usual size |
| Join things | Arrow (A), then drag from one thing to another. An end on a thing follows it. An end let go on empty canvas stays where it is |
| Draw | Pen (P), then drag. Escape puts the pen down |
| Select | Click, Shift-click to add or take away, or drag a box on empty canvas. ⌘A selects everything |
| Move and size | Drag what is selected, or use the arrow keys. Option-drag moves a copy. One card or shape selected alone has handles to size it by. Things catch on each other's edges and middles as they move: hold Command to stop that |
| Arrange | **Whiteboard ▸ Group** (⌘G), **Ungroup** (⇧⌘G), **Bring to Front** (`]`), **Send to Back** (`[`), **Duplicate** (⌘D) |
| Colour | The swatch in the bar, or **Whiteboard ▸ Colour**: nine colours, and none for a card. With nothing selected, it is the colour of what is made next, the pen's too |
| Change an arrow's heads | **Whiteboard ▸ Arrowheads**: at the end, at both ends, or none |
| Link to a note | Drag it from the sidebar onto the board. A double-click on the link opens the note, and with Command held, in a pane beside the board |
| Add a picture | Drag a picture file onto the board, or paste one: it arrives in a card. Text pasted from elsewhere arrives in a card too |
| Move notes between a page and a board | Blocks copied in a page are pasted on a board as a card holding them. A card copied on a board is pasted in a page as its blocks |
| Export | **File ▸ Export Whiteboard as PDF…** or **as PNG…** |

- **A card is the real editor.** Markdown as you type, the slash menu and the Format menu work in a card as in a page. The handle beside a block does not: a card is too narrow for it.
- **Undo is in two steps.** While the caret is in a card, ⌘Z undoes the typing there, and then goes on to the board. Once the caret has left, all that was typed is one step of the board's.
- **A board is saved whole, like a page.** One of 200 cards, 50 arrows and 500 strokes opens in under two seconds and saves in a hundredth of one. Nothing stops a board growing past that.
- **Left out:** text inside a shape (lay a card over it), arrows that bend, turning things round, sizing several things at once, an eraser (select a stroke and delete it), templates, and working on a board with someone else.

## Mind maps

**File ▸ New Mind Map**, or New Mind Map in the sidebar's menus, makes one. It is a note like any other, and opens with its centre in the middle of the pane, ready to type.

| To | Do this |
|---|---|
| Type a map | Type the centre. Tab adds a child and Return the next topic, each ready to type. Return in a topic left empty ends the run |
| Go about it | The arrow keys go to the nearest topic that way. Escape selects nothing |
| Change a title | Type over it with a letter, or keep it with ⌘Return or a double-click |
| Give a topic things | `/` in a topic, the right-click menu or the **Mind Map** menu: Checkbox, Marker…, Label…, Colour, Link…, Picture…, Note. The bar has the commonest: a checkbox, a marker, a note, a colour, the shape and the look |
| Join topics | **Mind Map ▸ Relationship** (⌘L) with two selected, or drag from one to another. A double-click on it types its words |
| Group topics | **Mind Map ▸ Boundary** draws a frame round the siblings selected, **Summary** a bracket with a topic beyond it |
| Move a branch | Drag it. The map shows where it will land before it is let go: under a topic, between two, or floating. Option-drag moves a copy. Option with ↑ or ↓ moves a topic among its siblings |
| Fold | ⌘/ or a click on the dot beside a topic. **Fold All**, **Unfold All**, and **Show Branch Only** |
| Change its shape | **Shape**: Mind Map, Tree to the Right or Left, Org Chart, List, Timeline, Fishbone, for the whole map or one branch |
| Change its look | **Look**: Classic, Boxes, Soft, Bold, Ink |
| See it as a list | **View ▸ as Outline** (⇧⌘O) |
| Find a topic | **Edit ▸ Find in Mind Map…** (⌘F while a map has the keyboard) |
| Move between a page and a map | **Note ▸ Make a Mind Map of This Page**, **Make a Page of This Mind Map**. A list pasted on a map becomes topics |
| Export | **File ▸ Export Mind Map as PDF…**, **as PNG…** or **as OPML…**, and **Export as Markdown…** |

- **A map is saved whole, like a page.** One of 2,000 topics saves in a hundredth of a second, and a letter typed in it is laid out again in a few milliseconds. Nothing stops a map growing past that.
- **The PDF is light, with no paper behind it**, whatever the Mac is set to. The picture is the map as it looks on your Mac, light or dark.
- **What is selected is what shows.** Fold a branch away and the topic that holds it is selected in place of what went out of sight, so no key acts on what cannot be seen.
- **One map in two windows keeps in step.** Before anything is done in one, a letter typed too, the others hand over what they hold. A title being typed in one gives way to a later change of it made in another.
- **Left out:** slides, the matrix and table shapes, equations, audio notes, attachments, writing `.xmind` files, a font or a width of one's own for a topic, a relationship bent by hand, printing, VoiceOver for the topics of a map, and working on a map with someone else.

## How it is built

| Layer | Choice |
|---|---|
| Interface | Swift 6, SwiftUI and AppKit |
| Core | Rust (`heracles-core`): storage, documents, search, import and export, and the readers of Word, Excel and CSV files |
| Bridge | UniFFI, which generates the Swift bindings to the core |
| Storage | SQLite with full-text search, bundled into the core |
| Editor | Native: a document model in Swift, shown as one system text view (TextKit 2) per block |
| GitHub | The rules are in the core, which talks to no network. The app does the talking, with the system's own networking |
| Build | Cargo and Swift Package Manager, run by the scripts in `macos/` |

The core owns the data. Every window reads from it and subscribes to its change feed, which is what keeps two windows showing the same note in step. Documents are stored as blocks in JSON, and pictures are stored once each, outside the notes that use them.

## Building

You need Rust (through [rustup](https://rustup.rs), with the `aarch64-apple-darwin` and `x86_64-apple-darwin` targets) and Xcode.

```bash
macos/build-app.sh              # universal build → build/Heracles.app
macos/build-app.sh --host-only  # this Mac's processor only, faster
```

To run the tests:

```bash
cargo test                           # the core
swift test --package-path macos      # the bindings, the app's model and the editor
build/Heracles.app/Contents/MacOS/Heracles --self-test
macos/window-check.sh                # the running app's menus and windows
```

[`BUILDING.md`](./BUILDING.md) has the details, including how to sign and publish a release.

## Project structure

```
core/                      heracles-core: the app's data layer (Rust)
├── src/doc/               Block document model, HTML and Markdown conversion, a mind map and its conversion to and from a page
├── src/store/             SQLite schema, notes, boards, search, image store, the store of files kept whole
├── src/github/            The GitHub board's rules, and GitHub's answers as they are read
├── src/emoji/             Unicode's list of emoji, and finding one in it
├── src/formats/           Readers of Word, Excel, CSV, XMind, FreeMind and OPML files, and of the zip some come in; OPML written; a PDF's text as a document
├── src/transfer.rs        Import and export of files
├── src/legacy.rs          One-time import of the original app's library
├── src/changes.rs         Change feed that keeps every window current
└── tests/                 Behaviour tests, one file per area
macos/                     The Mac app (Swift)
├── build-app.sh           Builds build/Heracles.app
├── build-core.sh          Builds the core and its Swift bindings
├── sign-app.sh            Signs the app and the updater inside it
├── release.sh             Signs and notarizes a build, makes its disk image and its update feed
├── publish.sh             Publishes a release on GitHub, feed included
├── update-config.sh       Where updates come from and the key they are checked against
├── github-config.sh       The app Heracles is registered as on GitHub
├── update-rehearsal.sh    Rehearses a whole update on this Mac
├── check-build-number.sh  Stops a release nobody would be offered
├── verify-update.sh       Checks an update's signature against a key
├── test-release-scripts.sh  Checks of the two scripts above
├── window-check.sh        Checks the running app's menus and windows
├── make-icon.sh           Compiles the app icon after a change to it
├── Icon/                  The app icon: its source and its compiled forms
├── Sources/HeraclesCore/  Generated bindings to the core
├── Sources/HeraclesApp/   Model, sidebar, panes, board, the PDF pane
│   ├── Whiteboard/        The whiteboard: the board as a value, its canvas, its cards
│   ├── MindMap/           The mind map: the map as a value, its layout, its canvas, the text view a title is typed in
│   ├── Editor/            The block editor: document model, text views, page
│   ├── Emoji/             The panel emoji are chosen from
│   └── GitHub/            The GitHub board: sign-in, client, model, views
└── Tests/                 Binding, app model and editor tests
tools/bindgen/             UniFFI's Swift bindings generator, version-pinned
tools/emoji/               Writes the core's list of emoji from Unicode's data files
```

## Data storage

The app keeps everything in `~/Library/Application Support/Heracles/`:

| Path | Holds |
|---|---|
| `heracles.db` | Notes, documents, boards, GitHub issues as last seen, and the search index, in SQLite |
| `images/` | Pictures, one file each, named by their content |
| `files/` | PDFs, kept whole, one file each, named by their content |
| `backups/` | The copy made of the original app's library before it was imported. With a library folder, also a copy of the library made before the first change taken in from the folder each day (`before-folder-<date>.db`, the newest five kept), and the library set aside by **Use That Library** (`set-aside-<date and time>.db`, never removed). Each has a folder of the same name beside it holding its pictures and PDFs |
| `folder/` | With a library folder, private copies of the folder's library file, made to read it and to write it. Heracles never opens a database inside the folder itself |

Two more files sit beside `heracles.db`: `heracles.db-wal`, the log SQLite writes each change to first, and `heracles.db-shm`. They are part of the database. To copy a library or back it up, quit the app and copy the whole folder. Through 0.6.0 the log is folded into `heracles.db` only once it has grown to about 4 MB, so a small library can sit in the log for weeks, and a copy of `heracles.db` alone would be empty. From 0.7.0 on, the app folds the log in and empties it when it quits and when it opens a library.

A version of Heracles with PDFs and whiteboards brings the library's format forward the first time it opens it. Nothing in it is altered, and a version from before will no longer open it: it says the library was written by a newer version. Version 0.7.0, which has mind maps, moves the format forward once more, in the same way: a library it has opened is refused by 0.6.0 and every version before. Version 0.8.0, which has the library folder, moves it forward again, to a sixth schema: a library it has opened is refused by 0.7.0 and every version before.

The original Heracles app (version 0.1) kept its library in the same folder, in `heracles.sqlite`. The first time the app starts and finds that file, it backs it up, reads the backup, and copies the library into `heracles.db`. The old file is never changed.

To try the app on a different folder, start it with `HERACLES_DATA_DIR` set:

```bash
HERACLES_DATA_DIR=~/heracles-trial build/Heracles.app/Contents/MacOS/Heracles
```

Such a run uses no library folder, whatever was chosen, unless `HERACLES_LIBRARY_FOLDER` names one for it.

## A library folder

**File ▸ Library Location…** chooses a folder, in OneDrive, in iCloud Drive or anywhere else on the Mac, and Heracles keeps the library there. A second Mac pointed at the same folder shows the same notes. There is no sign-in to any service and nothing to export: the service's own app carries the folder, as it carries everything else in it.

- **Choosing.** An empty folder gets the library. A folder that holds this same library is used, and what it has is taken in. A folder of other things gets a folder named `Heracles` made inside it, and the sheet says so. A library that has never been used (one notebook named "Notebook", with nothing typed in it, and nothing else) gives way without a question, on either side. If the folder holds another library and both have notes, Heracles asks: **Add This Mac's Notes to It** (the default: both sets of notes in one library, nothing lost), **Use That Library** (this Mac's notes are set aside in a file that is kept, and the folder's take their place) or **Cancel**. Until it is answered, nothing is written to the folder.
- **Day to day, nothing.** What is typed is in the folder a few seconds after the typing stops, and appears on the other Mac once the service has delivered it, in whatever is open there. The sheet shows one line of state. The foot of the sidebar shows it too, but only when something is wrong. Nothing about the folder ever appears as an alert.
- **A working copy stays on each Mac.** The library in `~/Library/Application Support/Heracles/` is still the one every window reads and writes, with its pictures and PDFs. The app opens, types and quits as fast as before, and goes on working when the folder cannot be reached: the sheet says so, and it catches up by itself when the folder is back.
- **Changed on both Macs.** If one page, whiteboard or mind map, or one task's title or notes, was changed on both Macs before either saw the other's change, both versions are kept. The note keeps the later one, and the earlier becomes a note beside it, titled with the Mac it came from: "Garden plan (from Study MacBook)". Anything else changed on both, a title, an icon, a place, a task ticked on one and dated on the other, goes to the later change. A title typed on both Macs within the same half minute goes to the later typing, with no copy.
- **Deleted on one Mac.** A delete reaches the other Mac only if the Mac that deleted had seen everything done to that thing there. Otherwise the thing stays, and a section deleted on one Mac comes back holding a page that was edited in it on the other. So a page deleted or put in the Trash on one Mac can come back if the other Mac added or reordered pages in the same notebook before the two had synced: nothing is lost, and deleting it again settles it.
- **What does not travel:** the GitHub board (each Mac's is its own, filled by its own sign-in), window layouts and the app's preferences. The choice of folder belongs to the Mac.
- **Stop Using This Folder** leaves the folder and everything in it as it is. The Mac carries on with its working copy alone.
- **A copy kept for safety.** Before the first change taken in from the folder each day, the library is copied whole into `backups/`, with its pictures and PDFs beside it. The newest five are kept. Going back to one is done by hand, as [`docs/status.md`](./docs/status.md#a-library-folder) says.

The folder holds:

```
library.heracles      the whole library in one file, only ever replaced whole
images/ab/abcdef…     pictures, one file each, named by their content
files/ab/abcdef…      PDFs, one file each, named by their content
```

Heracles never opens a database inside the folder. A file is written somewhere private, or in the folder under a hidden name, and then moved into place whole in one step, so whoever reads it reads a whole file.

- **The size is the limit.** The library file is written and uploaded whole after each pause in typing, so the cost of a save grows with the library. A library of 2,000 pages of about 2 KB each makes a file of about 17.8 MB.
- **Not tried:** a real OneDrive or iCloud Drive folder, and a second Mac. The tests run two and three libraries, and two copies of the app's model, on ordinary folders of one Mac, and `macos/folder-check.sh` runs two real copies of the app on one ordinary folder. See [`docs/status.md`](./docs/status.md#a-library-folder).

## Documentation

- [`CHANGELOG.md`](./CHANGELOG.md) — notable changes per release
- [`BUILDING.md`](./BUILDING.md) — build, signing, release and update guide
- [`docs/status.md`](./docs/status.md) — what is built, the choices behind it, what is missing and what has not been checked

## License

Heracles is proprietary software, not open source. Copyright © 2026 tacticalbadger. All rights reserved.

The source is public so that it can be read. You may download and run the released app. Copying, changing or redistributing the code or the app needs written permission. The terms are in [`LICENSE`](./LICENSE).

The list of emoji in `core/src/emoji/data.tsv` is made from Unicode's data files. Those are Unicode's, used under the Unicode License v3, whose notice is in [`core/src/emoji/UNICODE-LICENSE.txt`](./core/src/emoji/UNICODE-LICENSE.txt) and in the app. That license covers Unicode's data and nothing else here.
