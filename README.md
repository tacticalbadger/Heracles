# Heracles

<img src="macos/Icon/Heracles.png" width="128" alt="The Heracles app icon: a notebook page with a heading, a checklist and lines of text">

A local-first, hierarchical notebook for macOS: pages in notebooks, a block editor with tables, split panes and kanban boards. Everything is stored on your Mac in one SQLite database.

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
- **Tables.** Type `/table`, or choose **Format ▸ Table ▸ Insert Table**. Tab goes from cell to cell and adds a row after the last, Return is a new line in a cell, and the arrow keys go up and down a column. Rows and columns are added, moved and removed from **Format ▸ Table** or a right-click, a column's edge is dragged to size it, and a table has a header row, a header column and columns aligned left, centre or right. A cell holds text, with every mark and links. Not yet in a release.
- **Markdown as you type**, a slash menu of blocks, and a Format menu with the usual shortcuts.
- **Every emoji.** A note's icon, a callout's icon and the text itself take any emoji in Unicode's list, from one panel: find one by a word, choose a skin tone, and see what you chose lately first. In the text it is **Insert Emoji…** on a right-click, or **Format ▸ Emoji…**. Emoji your Mac has no picture for are left out.
- **Blocks you can pick up.** Each block has a handle to drag it, make columns with it, duplicate it, turn it into another kind of block, or copy a link to it. Whole blocks can be selected, copied and moved together.
- **Kanban boards.** A todo list is a board with your own columns, which you can rename and reorder. A card opens as a task in a window of its own, so the board stays in reach and several tasks can be open at once. Tasks carry notes, priority, a due date, a deadline, labels, a location, reminders, comments and subtasks nested to any depth.
- **GitHub issues as a board.** Connect a GitHub account and the issues of the repositories you choose become cards on one board, in GitHub's own statuses. Moving a card sets the status on GitHub, and titles, descriptions, labels and comments go both ways. What a card has besides (notes, subtasks, priority, dates, reminders) stays on your Mac. See [GitHub](#github). New in 0.5.0.
- **Reminders** arrive as system notifications, whether or not the app is open.
- **Search** across every note's title and text.
- **Quick Open** (⌘K) to jump to a note by name.
- **Import and export.** Import Markdown, HTML, Word (`.docx`), Excel (`.xlsx`) and CSV files as pages, from **File ▸ Import…** or by dropping them on the sidebar. A sheet comes in as a table showing what Excel showed, and a Word file with its headings, lists, tables and pictures. Nothing is saved back as Word or Excel. Export a note as Markdown with its pictures beside it. Word, Excel and CSV are not yet in a release. See [Importing files](#importing-files).
- **Links between notes.** `heracles://` links open a note, or scroll to one block of it.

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

A file becomes a page that is edited like any other. The file itself is not kept.

| File | Becomes |
|---|---|
| Markdown, HTML | A page, with tables as tables and the pictures beside the file brought in |
| Word (`.docx`) | A page: headings, lists, bold, italic, underline and strikethrough, links, tables, the pictures inside the file, footnotes at the end |
| Excel (`.xlsx`, `.xlsm`) | A page with a table for each sheet, under the sheet's name. A cell shows what Excel showed: a number through its format, a formula as its last result |
| CSV, TSV | A page with one table |

- **A page takes 10,000 cells of tables**, which is 1,000 rows of ten columns, with 1 MB of text in them, and a table 50 columns. A note is saved whole as it is typed in, and that is what keeps it quick. A longer sheet is cut, and a line under the table says which rows were left out. A workbook whose sheets together are more than that becomes a page for each sheet.
- **The first row of a sheet or a CSV file is made the header row.** That is a guess. **Format ▸ Table ▸ Header Row** turns it off.
- **A table that only lays a page out** comes in as its text when it holds pictures or other tables. One of plain text comes in as a table, and **Convert to Text** turns it back.
- **Left out:** in Word, comments, headers and footers, fonts, colours and alignment; in Excel, formulas themselves, charts, pictures, colours and column widths. The old `.doc` and `.xls`, and files with a password, are not read.
- A Word or Excel file is read without opening anything outside it or reaching the network.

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
├── src/doc/               Block document model, HTML and Markdown conversion
├── src/store/             SQLite schema, notes, boards, search, image store
├── src/github/            The GitHub board's rules, and GitHub's answers as they are read
├── src/emoji/             Unicode's list of emoji, and finding one in it
├── src/formats/           Readers of Word, Excel and CSV files, and of the zip the first two come in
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
├── Sources/HeraclesApp/   Model, sidebar, panes, board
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
| `backups/` | The copy made of the original app's library before it was imported |

The original Heracles app (version 0.1) kept its library in the same folder, in `heracles.sqlite`. The first time the app starts and finds that file, it backs it up, reads the backup, and copies the library into `heracles.db`. The old file is never changed.

To try the app on a different folder, start it with `HERACLES_DATA_DIR` set:

```bash
HERACLES_DATA_DIR=~/heracles-trial build/Heracles.app/Contents/MacOS/Heracles
```

## Documentation

- [`CHANGELOG.md`](./CHANGELOG.md) — notable changes per release
- [`BUILDING.md`](./BUILDING.md) — build, signing, release and update guide
- [`docs/status.md`](./docs/status.md) — what is built, the choices behind it, what is missing and what has not been checked

## License

Heracles is proprietary software, not open source. Copyright © 2026 tacticalbadger. All rights reserved.

The source is public so that it can be read. You may download and run the released app. Copying, changing or redistributing the code or the app needs written permission. The terms are in [`LICENSE`](./LICENSE).

The list of emoji in `core/src/emoji/data.tsv` is made from Unicode's data files. Those are Unicode's, used under the Unicode License v3, whose notice is in [`core/src/emoji/UNICODE-LICENSE.txt`](./core/src/emoji/UNICODE-LICENSE.txt) and in the app. That license covers Unicode's data and nothing else here.
