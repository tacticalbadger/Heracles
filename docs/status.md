# Status

Updated 2026-12-21. What is built, the choices behind it, what is missing
and what has not been checked.

Version 0.8.0, build 14, is the version this describes. It was published
on 2026-12-21 from commit `d223e85`. The version before it, 0.7.0 (build
13), was published the same day from commit `b128b89`. 0.6.0 (build
12) was published on 2026-12-13 from commit `1ddbeed`. 0.5.4 (build
11) was published on 2026-12-11 from commit `a90d3b8`. 0.5.3 (build
10) was published on 2026-12-02 from commit `d56d003`:
the tree was given its number on a Mac that cannot make a release, and the
Mac that can built and published it. 0.5.2 (build 9) was published the
same day from commit `261f6cf`. There is no 0.5.1. The version before
that, 0.5.0 (build 8),
was published on 2026-11-30 from commit `8cf5696`, and was the first to
reach installed copies over the air: 0.4.0 (build 7, published from commit
`b5559c6`) was the first that updates itself, and the last installed by
hand.

New in 0.8.0: a library folder, the library kept in a folder the person
chooses and shared by every Mac pointed at it (see
[A library folder](#a-library-folder)). The owner asked for it on
2026-12-18 and said what it should be on 2026-12-21, and it was built
that day. **0.8.0 changes the library's format** (a sixth schema): a
library it has opened is refused by 0.7.0 and everything before it. The
library folder has not been used by hand, with a real OneDrive or iCloud
Drive folder, or on a second Mac: see its section.

New in 0.7.0: mind maps, with XMind, FreeMind and OPML files brought in
as mind maps (see [Mind maps](#mind-maps)); and the library's log folded
into its database file when the app quits and when a library is opened
(see [The database file](#the-database-file)). The owner asked for mind
maps on 2026-12-18, and they were built from then to 2026-12-21.
**0.7.0 changes the library's format** (a fifth schema): a library it
has opened is refused by 0.6.0 and everything before it. Mind maps have
not been used by hand: see [Not verified](#not-verified).

New in 0.6.0: tables, and Word, Excel and CSV files brought in as pages
(see [Tables and files](#tables-and-files)); PDFs, kept whole (see
[PDFs](#pdfs)); whiteboards (see [The whiteboard](#the-whiteboard)); and
a screenshot pasted into a note (see
[Pasting a screenshot](#pasting-a-screenshot)). All of it was asked for
and built on 2026-12-12. **0.6.0 changes the library's format**: a
library it has opened is refused by 0.5.4 and everything before it.
None of it has been used by hand: see [Not verified](#not-verified).

New in 0.5.4: every emoji Unicode lists can be chosen, for a note's icon,
a callout's icon and in the text, where a right-click offers it (see
[Emoji](#emoji)). The owner asked for both on 2026-12-11.

New in 0.5.3: panes and tabs are dragged to any side of any pane or group
of panes (see [Panes](#panes)).

New in 0.5.2: underline, a heading that folds, and a slash menu that
scrolls and finds a block by more than its title (see
[The native editor](#the-native-editor)), and a sidebar whose notes and
notebooks are dragged to a new place (see [The sidebar](#the-sidebar)).
They were the first two of six pieces that were planned together. The
emoji of 0.5.4 are the third. Tables, in 0.6.0, are the fourth. The
other two are not built: links to pages and sections, and
attachments, each to have a design of its own in
`docs/superpowers/specs/`.

On 2026-12-12 the owner asked for two more things: files of other kinds
brought in and worked with (HTML, Word, PDF, Excel, CSV), and a
whiteboard to stand beside xTiles. That was agreed as three pieces in
this order: tables with Word, Excel and CSV; PDFs, kept whole in the
library and shown as they are; and the whiteboard. All three were built
that day. The same day the owner wrote that a screenshot could not be
pasted into a note, which is put right, and asked for a release "once
all of today's changes are finished". That release is 0.6.0.

New in 0.5.0: what the Windows app could do and this one could not (see
[The Windows app](#the-windows-app) below), and a board for GitHub issues
(see [The GitHub board](#the-github-board)), which nobody has used yet.

Heracles began as a different app, built on web technology (version 0.1).
The native app replaced it from 0.2.1 on. The original is no longer in this
repository, though its git history is, and the native app still brings
across a library that it left behind.

## Built

**The core** (`core/`, Rust, 671 tests via `cargo test`):

- SQLite schema with foreign keys, `ON DELETE CASCADE`, WAL, and one write
  transaction per user action. `CHECK` constraints hold the invariants:
  notebooks at the top level and nothing else there, and every task either in
  a column or under a parent.
- Documents as block JSON in ProseMirror's shape, kept apart from the note
  row. Unknown node types and attributes survive a round trip.
- HTML to document conversion, used for migrating stored notes, importing
  HTML, and pasting. Output is built from an allow-list, so nothing from the
  input is copied through.
- Markdown to document and document to Markdown.
- File import (Markdown or HTML, with the pictures beside the file) and
  Markdown export (with pictures copied into a folder beside the file).
- Content-addressed image store. Saving a document moves any embedded
  `data:` image into it.
- FTS5 search over titles and text, with prefix matching and snippets.
- A change feed: each committed write announces what it touched, in commit
  order.
- The importer for the original app's library, with a backup first and a
  report of every repair.
- The GitHub board's rules and its data: where an issue's card sits, what
  to ask GitHub for each change, and how an answer changes the library. It
  talks to no network and never sees the sign-in.
- Unicode's whole list of emoji, with the words each is found by, and a
  search over it. See [Emoji](#emoji) below.
- Tables: a table node, made from an HTML or a Markdown table, written
  back as Markdown, and found by search a row to a line.
- Readers of CSV, Excel and Word files, over a reader of the zip container
  the last two come in, and Excel's number formats. See
  [Tables and files](#tables-and-files) below.
- A store of files kept whole, named by the hash of their bytes, and
  PDF notes over it: the file, the text the app read from it, and pages
  made of that text. See [PDFs](#pdfs) below.
- Which notes are whiteboards. A board's things are its document, so
  the core knows nothing else of one. See
  [The whiteboard](#the-whiteboard) below.
- Which notes are mind maps, a map as values, a page made into a map and
  a map into a page, readers of XMind, FreeMind and OPML files, and OPML
  and Markdown written from a map. See [Mind maps](#mind-maps) below.
- UniFFI bindings for Swift.

**The app** (`macos/`, Swift, 1,414 tests via `swift test`, plus `--self-test`
and `macos/window-check.sh`):

- Sidebar with notebooks, nested notes, favorites, archive, trash, and
  search. Its notes and notebooks are dragged to a new place. See
  [The sidebar](#the-sidebar) below.
- Panes and tabs: splits within splits, draggable dividers, tabs that move
  between panes, ⌘-click to open beside. The layout is kept per window.
  A pane or a tab is dragged to any side of any pane or group of panes.
  See [Panes](#panes) below.
- A native block editor. The first two previews showed a web editor in a
  web view, and 0.3.0 replaced it. It reads and writes the same block
  JSON, so notes carried over unchanged. See
  [The native editor](#the-native-editor) below.
- Kanban board with drag between columns. A column is renamed where its
  name is, and its menu moves it left and right and deletes it.
- A task in a window of its own, one for each task: notes, priority, dates,
  location, labels, reminders, nested subtasks, comments. It is not modal,
  so the board stays in reach and several tasks can be open. It closes when
  its task is deleted or its list goes to the trash.
- Reminders scheduled through `UNUserNotificationCenter`. One follows its
  task when the task is renamed. A run on a library named in
  `HERACLES_DATA_DIR` schedules none and takes none back.
- A board for GitHub issues: the issues of every repository the person
  lets Heracles see, as cards, in GitHub's own statuses and one more
  column, New. See [The GitHub board](#the-github-board) below.
- Import of Markdown and HTML files, and Markdown export.
- Tables in the editor, and import of Word, Excel and CSV files, also by
  dropping them on the sidebar. See
  [Tables and files](#tables-and-files) below.
- PDFs kept whole and shown as their pages in the system's PDF view,
  found by search, with a page made of a PDF's text. See
  [PDFs](#pdfs) below.
- Whiteboards: a canvas to pan and zoom, with cards that hold the
  editor every page has, sticky notes, links to notes, shapes, arrows
  that stay joined, and a pen. See
  [The whiteboard](#the-whiteboard) below.
- Mind maps: a map typed from the keyboard that arranges itself, in
  seven shapes and five looks, with what a topic carries, relationships,
  boundaries and summaries, an outline, and export as a PDF and a
  picture. See [Mind maps](#mind-maps) below.
- Quick Open (⌘K), and a menu bar with a Format menu.
- A panel of every emoji the Mac can draw, for a note's icon, a callout's
  icon and the text. See [Emoji](#emoji) below.
- An app icon: a notebook page with a heading, a checklist and lines of
  text. It is a layered Icon Composer icon, which macOS 26 and later draw in
  their light, dark, clear and tinted styles.
- Multiple windows on one shared model, opened with File ▸ New Window.
- `heracles://note/<id>` links, with `#block=<id>` to scroll to a block.
- Updates over the air, through Sparkle 2.10.1. The app looks once a day
  and from Heracles ▸ Check for Updates…, shows the release notes, and
  installs when the user agrees. It takes an update only if the feed and
  the archive are both signed with the update key. A run with a library
  named in `HERACLES_DATA_DIR`, the self-test and the snapshot do not look.
- `macos/release.sh`: universal build, Developer ID signing under the
  hardened runtime, notarization, stapling, a disk image that is signed
  and notarized in its own right, and the signed update feed. It checks
  every executable in the bundle, and stops when the build number has not
  gone up.
- `macos/publish.sh`: the GitHub release, as a draft until its files have
  been read back, and refused when the feed, the zip and the notarization
  do not belong together.
- `macos/update-rehearsal.sh`: a whole update between two relabelled copies
  of the build, with a key made for the run, and the updates that must be
  refused.

## What the design rules out

Each of these is a way a notes app loses or mangles work, and how the
design keeps it from happening.

| Risk | How it is ruled out |
|---|---|
| The last edit is lost on quit | Quitting waits for every editor to hand over its pending change. Closing a window does the same. |
| Two windows show different things | Every window reads one model, which the change feed keeps current. |
| Deleting a notebook half happens | One transaction, and adopted notes get positions of their own. Tested. |
| The database is left in a state the app does not expect | WAL, foreign keys, a busy timeout, and cascades in the schema. |
| Duplicating a board half happens | One transaction in the core. Tested. |
| Listing notes drags every note's content along | Listing notes never reads content. |
| Imported or pasted HTML carries something hostile | Import and paste both go through the core's converter, whose output is allow-listed, with link and image URLs checked by scheme. Tested with hostile input. |
| Markdown import turns pictures into links | Markdown images become image blocks, and local ones are brought into the image store. Tested. |
| A link leads somewhere it should not | A click opens a link, as in other Mac text. Only web, mail and note links are followed. |
| A task belongs to no column | Refused by the core and by a `CHECK` constraint. The importer gives such tasks a column. |
| Script runs inside the app | There is no web page in it. The app runs no JavaScript and shows no web view. |
| The app holds more rights than it needs | It has no entitlements. It runs under the hardened runtime with no exceptions, checked on a signed build. |
| A card shows what GitHub never agreed to | The library records a public change only from GitHub's answer, never from the asking. Tested. |
| Heracles changes issues by itself | A look at GitHub only reads. Each change is one request for one thing the person did, and a request that makes something is never sent twice. Tested. |
| Something on GitHub destroys what is only in Heracles | Nothing that happens there deletes a card: an issue that has gone leaves its card, marked, and a repository out of sight has its cards hidden. Tested. |
| The GitHub sign-in ends up in the library | It is kept in the keychain, by the app. The core, which owns the library, is never given it. |
| Issue text does something | It is shown as text. Nothing in it is drawn, fetched or followed. |
| A test or a trial reaches GitHub | One decision at launch, tested: a test never connects, and a trial library only when told to, with a keychain item of its own. |
| A Word or Excel file made to do harm | Every offset and size in the zip is checked against the bytes there are, a part is unpacked against a limit and not the size it states, XML with a document type is refused, and nothing outside the file is opened or fetched. Nothing a file says makes the reader keep or do more than the file is long: a list is no deeper than Word's nine levels, a cell holds no more than Excel lets it, a sheet's shape is learnt before any of it is kept. Tested with archives that lie about themselves, every cut of a good one, a file nested 5,000 deep, a list nested 20,000 deep, 20,000 fields left open, one string named by every cell of a sheet, and a picture the file only points to. The first build had three ways for a file of a few kilobytes to take the app down or its memory, which a second reader found: see [Tables and files](#tables-and-files). |
| An edit leaves half a table | A table is selected, moved, copied and removed whole, and no edit names a row or a cell. After every edit a table is made whole again. Tested. |
| A big sheet makes a note slow to type in | A page takes 10,000 cells of tables and 1 MB of text in them, and a sheet past either is cut and says so. Measured: see [Tables and files](#tables-and-files). |
| An HTML table made to do harm | A cell is not placed past a table's last column, whatever its spans say. Tested with a table whose every cell claims fifty columns and every row below, which was once as big as the square of its rows. |
| A PDF made to do harm | The core never reads a PDF: it copies the file and keeps the text it is handed. The PDF is read and drawn by PDFKit, the system's reader, which runs no script a PDF carries and fetches nothing. A link is followed only to a web or a mail address, by the rule a note's links have, and a link to another file or one that prints does nothing. Tested for the links. What PDFKit does with a damaged PDF is Apple's, and is not tested here. |
| A kept file is deleted while a note still shows it | A file is deleted in one place: the write that deletes a note for good, or empties the trash, and only when no note is left that shows it. The database refuses to forget a file a note still points at. Tested, with the same PDF imported twice and with a duplicate. |
| Half a file is left under a name that promises all of it | A PDF is copied into a folder of its own under a name nothing knows, put on the disk, and only then moved to its place. An import that fails before that leaves nothing. Tested, with a file that is no PDF, a parent that is gone, a file past the limit, and one that grows past it while it is copied. If the write itself fails after the file has its place, the file stays with no record of it: not tested, and not cleaned up. |
| A large PDF cannot be imported, or holds the window still | It is copied a piece at a time and never held in memory, and it is read and copied off the thread that draws. Tested that the import returns before the PDF is in. Not measured on a PDF of hundreds of megabytes. |
| What is behind a PDF's password ends up in the library unlocked | A locked PDF's text is not read, at import or after it is unlocked in the view. Tested. |
| A page made of a PDF's text is too big to type in | It holds 200 of the PDF's pages, 400 blocks, and 1 MB of text counted as what it costs to keep (its letters, and a charge for every line and paragraph), and a PDF with more makes pages inside one. One page of a PDF keeps 256 KB counted that way and 100 paragraphs, and the whole 16 MB. Measured in seven shapes of text: see [PDFs](#pdfs). The first build counted letters only, and a file of 98 KB got past it: see what a second reader found there. |
| Looking for a word in a long PDF holds the window still | The word is looked for off the thread that draws, and the first place found is shown as it is found. Tested on 600 pages: asking returns in under 150 ms. |
| A card on a whiteboard that is not the real editor | A card holds the page of blocks a note's editor lays out, put straight into the card. There is no second editor to fall behind the first. Tested: a card's blocks go to an editor and come back the same, and a card is typed in at half size, true size and twice. No test types a table or a checklist into a card: that they work there rests on the editor being the one a page has. |
| What is typed in a card is lost | The board's document takes a card's text at every change in it, the board is saved a third of a second after the last change, when its pane closes and when the app quits, and a board another window has saved is read in without the caret leaving its card. A save that is waiting is made though its pane has gone. Before a view of a board is worked on, every other view of it saves and this one reads that, so two views changed within a moment of each other keep what both did. Tested, with two views of one board in one window and in two. The first build lost the first view's words there, which a second reader found: see [The whiteboard](#the-whiteboard). |
| An arrow is left pointing at nothing, or at the wrong thing | An end names the thing it is joined to, and where it meets that thing's edge is worked out each time it is drawn. Deleting a thing makes the ends joined to it points where they were. A copy of two joined things and their arrow is joined to the copies, and a copy of the arrow alone has points. Tested. |
| A whiteboard an older version opens and harms | It cannot open the library: the schema has a fourth version, and 0.5.4 and earlier refuse it. Nothing that was in the library is altered, tested against a library made by each earlier schema. |
| Something on a board this version does not know | It is kept as it is, drawn as nothing, and written back where it was in the order. Tested. |
| A stray drag or key moves or loses a branch on a mind map without showing it would | While a branch is dragged the map shows where it will land: the topic outlined, a line at the gap, or a ghost floating. A branch is never dropped inside itself, and the centre is not dragged. Delete with the caret in a title never deletes the topic, a letter with nothing selected does nothing, and Return while an input method is composing only confirms it. What is selected is what is shown: a topic folded out of sight, left out of a branch shown alone or taken away gives its place to its nearest ancestor that shows, and a boundary or a relationship that is not drawn is not selected, so Delete, Tab and Paste act only on what can be seen. A command chosen for a topic just made and left empty, which goes as the caret leaves it, does nothing to the topic before it. Tested, with the events a drag and a key make put to the real canvas. Not tried with a real mouse. |
| A mind map shown in a web view | The canvas draws every topic itself, and one text view is moved to the title being typed in. There is no web view and no script. |
| Work lost on a mind map | A title being typed and a topic's note are in the map at every keystroke. The map is saved a third of a second after the last change, when its pane closes and when the app quits. A map saved in another window is read in without the caret leaving its title, and before a view of a map is changed every other view hands over what it holds: at a command, a press, a key, a letter typed in a title or a note, and an undo there. A title or a note being typed gives way to a later change of it made in another view, and only a keystroke on its way into the map is kept over it, so two carets left in one title come to rest. A view that has not yet been told of another's save reads it before it changes the map. A hundred steps can be undone. Tested, with the caret in a title while the map is saved, read in from elsewhere, its topic deleted or folded away elsewhere, the note trashed, the pane closed, the app quitting, Undo chosen, and the look or the shape changed; and with two and three views of one map, a title typed in each, a letter typed and an undo made after another pane's bar was used, and a topic just made in one while another is changed. |
| A mind map gets slow at a few hundred topics | Titles are measured once and remembered, and only what changed is drawn again. Measured at 2,000 topics with twenty relationships: a letter typed lays the map out again in 7.0 ms and a save takes 8 ms, built for release. See [Mind maps](#mind-maps). |
| A deep mind map cannot be saved | Its topics lie side by side in its document, each naming its parent, so the document is three levels deep however deep the map is. A map is at most 100 topics deep, held where a map is read, and nothing recurses over a file's own nesting. Tested with chains 5,000 deep, in the app and in each reader. |
| A relationship, a boundary or a summary on a mind map left pointing at nothing, or at the wrong topics | After every change they are made whole again: a relationship with an end gone is removed, a boundary or a summary keeps only the siblings it still holds, and a summary with none left becomes an ordinary topic, so nothing typed is lost to a move. A copy takes what lies wholly inside it. Tested through a move, a copy, a delete and the step undone. |
| An XMind file crashes the app, or comes in with its topics in another order | It is read by the core's readers of zip and XML, its nesting counted before it is read, without opening anything outside it or reaching the network. A file of more than 20,000 topics is cut there and says so. Tested with a million open brackets, topics 5,000 deep, 30,000 topics, links to nowhere and pictures that are not there; the order of topics is checked in each reader. Three real XMind files were read by hand; later ones were not. |
| A library with mind maps that an older version opens and harms | It cannot open it: the schema has a fifth version, and 0.6.0 and earlier refuse it. Nothing in the library is altered by the fifth version, tested against a library made by the fourth. |
| The library sits in a file that looks like one to throw away | SQLite's log, `heracles.db-wal`, is folded into `heracles.db` and emptied as the app quits and when a library is opened, so with the app closed the database file is the whole library. Tested, by opening a copy of that file alone. From 0.7.0; through 0.6.0 it is not so: see [The database file](#the-database-file). |
| A note restored from the Trash, or moved, on one Mac is still deleted by the other's Empty Trash | A gone mark deletes only if it is ahead on what the thing says and on where it sits. Tested: `folder_gone::a_restore_the_deleter_had_not_seen_keeps_the_note`, `folder_gone::a_move_the_deleter_had_not_seen_keeps_the_note`. |
| A page added to a notebook the other Mac deleted is moved into that notebook and deleted with it | Something with a thing staying inside it stays, and a join deletes only what it names. Tested: `folder_gone::a_page_added_to_a_notebook_the_other_mac_deleted_is_not_lost`, `folder_gone::nothing_goes_by_the_cascade`. |
| A page added to a section the other Mac trashed is shown nowhere, and goes with the Trash | Moved up out of the Trash after a join. Tested: `folder_right::a_page_added_to_a_section_trashed_elsewhere_moves_up_out_of_the_trash`. |
| A title field with the caret resting in it writes its old text over a rename from the other Mac | A field writes only what the person changed. Tested: `LibraryFolderEditorTests.aTitleFieldWithTheCaretRestingInItDoesNotUndoARename`, `FieldTextTests.anUntouchedFieldWritesNothingWhenTheCaretLeaves`. |
| A page being typed in refuses the other Mac's version and then saves over it | A save says what it was made from, and the version from the folder is kept beside the note first. Tested: `folder_saves::a_save_made_from_before_a_version_arrived_keeps_that_version_first`, `LibraryFolderEditorTests.aPageBeingTypedInKeepsItsTextAndTheOtherMacsIsKeptBesideIt`. |
| A second Mac pointed at the folder too early leaves the first with a question whose wrong answer empties it | A library never used gives way, on either side; "Add" is the default; nothing is written until the question is answered. Tested: `LibraryFolderAskingTests.twoMacsPointedAtAnEmptyFolderBeforeEitherSawTheOther`, `LibraryFolderAskingTests.aSecondMacNeverUsedSimplyTakesTheLibrary`, `LibraryFolderAskingTests.cancellingLeavesEverythingAsItWas`. |
| Two Macs reordering the same notes have no winner | A time for each part, then the hash. Tested: `folder_apart::two_macs_reordering_the_same_pages_end_the_same`, `folder_right::two_macs_reordering_the_same_pages_end_with_three_places`. |
| The two Macs put a rescued page in two different places | One rule, by position and id, and what it moves is stamped. Tested: `folder_right::what_a_join_puts_right_is_stamped_and_travels`, `folder_right::two_notes_each_moved_into_the_other_end_in_the_first_notebook`. |
| A page made between the stamp and the copy travels with no counts, and comes back as a copy | Stamp and copy in one hold of the store; a reader leaves what has no counts. Tested: `folder_file::making_the_file_holds_the_store`, `folder_join::a_thing_the_file_does_not_account_for_is_left_for_the_next_file`. |
| A copy kept twice that the person deleted comes back | A copy's counts are fixed, as its id is, and stay fixed when it is given a place of its own. Tested: `folder_apart::a_copy_the_person_deleted_is_not_made_again`, `folder_right::a_copy_given_a_place_of_its_own_keeps_its_fixed_counts`. |
| A PDF is removed from the folder under a note still showing it | Carried both ways every round, and checked again before it is removed. Tested: `folder_carry::a_pdf_another_note_still_shows_is_put_back`, `folder_carry::a_pdf_imported_again_before_the_carry_is_not_removed`. |
| Two Macs ticking different tasks of one list duplicate the list | Columns, tasks and comments are joined one by one. Tested: `folder_apart::tasks_ticked_on_two_macs_are_not_a_clash`. |
| The copy made by "Use That Library" is pruned in days | Kept, under its own name, with its pictures and PDFs. Tested: `folder_library::pruning_the_safety_copies_removes_their_folders_and_leaves_a_set_aside_one`, `folder_library::the_library_set_aside_keeps_its_pictures_and_pdfs`. |
| "Use That Library" clears unsent GitHub drafts | The board is left as it is. Tested: `folder_library::using_that_library_keeps_this_macs_github_board`. |
| Three turns of the write step replace a file nobody has joined | Left to the next round instead. Tested: `LibraryFolderRoundTests.theWriteStepTurnsBackWhenTheFileChangedUnderIt`, `LibraryFolderRoundTests.aWriteLeftToTheNextRoundLeavesTheStateAsItWas`, `folder_place::putting_refuses_when_the_folders_file_is_not_the_one_expected`. |

## The native editor

The editor is the hard part of the app. It is in
`macos/Sources/HeraclesApp/Editor/`, in three layers:

- **A document model in plain Swift.** A note is a tree of blocks. A list
  item is a block with its text on it and what is nested in it as its
  children, which is the shape an editor wants, and it is converted to and
  from the stored JSON's lists-of-items shape on the way in and out. Every
  edit that changes the shape of a note (split, join, indent, move, make
  columns, paste) is a function on this model, with no view involved, and
  each is tested on its own.
- **One system text view per block** (`NSTextView` on TextKit 2). Typing
  inside a block is the text view's own business, which is where the native
  behaviour comes from. What crosses blocks (Return, Backspace at the start,
  arrows at an edge) is passed to the editor, which changes the model and
  then makes the views match.
- **The page**, which stacks the block views, and draws what floats over
  them: the block handle, the selection of whole blocks, the drop line and
  the slash menu.

Choices made in it:

- **A selection is either text inside one block, or whole blocks.** A drag
  from one block into another selects whole blocks, as in other block
  editors. Text cannot be selected from the middle of one block to the
  middle of another.
- **Undo is the editor's own**, one history for the note, kept as snapshots
  of the document. A run of typing in one block is one step.
- **A click on a link opens it.**
- **Only `http`, `https`, `mailto` and `heracles` links can be made or
  followed.**
- **Remote pictures are fetched** when a note that refers to one is
  opened.
- **No floating toolbar over a selection.** The Format menu, its shortcuts
  and the context menu replace it.
- **The slash menu is a list that scrolls**, nine rows tall. Through 0.5.0
  it drew nine of its rows and gave no sign of the rest. Its scroll bar is
  the kind that is drawn the whole time there are rows out of sight,
  whatever the system is set to, because the menu has no other way to say
  so. A block is found by its title first and then by other names for it,
  each of them one word, since a space closes the menu.
- **A heading that folds is a Toggle whose first block is a heading.** It
  is not a heading that hides everything down to the next one. Nothing is
  stored that an earlier version, or the Windows app, does not know.
- **Underline is a mark of its own**, stored as `underline` after strike.
  From HTML it comes from `<u>`, `<ins>` and an underline in a
  `text-decoration` style, but not from a style on a link or on what is
  inside one, which is how pages draw their links. Markdown has no
  underline: an export writes `<u>…</u>` and an import reads it back.

## The sidebar

Built from `docs/superpowers/specs/2026-12-01-sidebar-dragging-design.md`.
The owner asked for dragging twice and did not want more questions, so
that design was not put to them first: its calls are there to be corrected.

- **The list is the system's outline view** (`NSOutlineView`), not a SwiftUI
  list. A drop between two rows of a tree, the line that shows where, rows
  that open under a drag that waits, and scrolling during a drag are the
  outline view's own. What it asks of the app is three calls, which a test
  can make with a pasteboard of its own, and the window check makes in the
  running app.
- **What the sidebar lists and where a drag lands are plain values**
  (`SidebarRows.swift`), worked out with no view: the rows from the
  library, and from a row and a place among its rows, the note to go
  inside and the neighbour to go before.
- **The rules of a drop.** A notebook goes only among notebooks. Anything
  else goes inside a notebook, a section or a page. Nothing goes inside a
  to-do list or the GitHub board, which show a board and not what is under
  them: let go on one, a note lands beside it, and the line is drawn
  there. Nothing goes inside itself. The core would take any of these, so
  the app is what refuses them.
- **A drag is carried under a name of its own**
  (`com.heracles.notes.sidebar-note`), and as nothing else. Nothing but the
  sidebar takes it, and dropped on a text field it types nothing.
- **Favorites, Archive and Trash are not arranged by dragging**, and take
  no drops. Favorites are in the order of their titles, with no order
  stored. A row under Favorites can be picked up, and moves the note.
- **The menus are described once**, as plain values (`SidebarMenu.swift`).
  The outline view draws them as its own menu and the search results as a
  SwiftUI menu.
- **The search field is the app's own.** SwiftUI puts one above a list of
  its own in a sidebar, and stopped when the list became the outline view.
  The app's field declines the keyboard unless a click or a key is being
  handled, so that a window which opens does not start out in it.
- **The outline stays under the search results**, unseen, so that what was
  open in it is still open when the search is cleared.

## Panes

Built from `docs/superpowers/specs/2026-12-02-pane-dragging-design.md`,
which was not put to the owner first either: its calls are there to be
corrected.

- **What is dragged is a tab or a pane** (`PaneDrag`). A pane is picked up
  by a grip at the start of its row of tabs, which is there when the
  window has more than one pane.
- **Where it lands is a place in the layout's tree** (`PaneDropPlace`):
  among a pane's tabs, or in a pane of its own on one side of a pane or of
  a split, which is every pane in it. The tree (`PaneTree.swift`) is a
  value and a drop is a change to it, so the layout a window saves is the
  same shape as before and 0.5.2 reads it.
- **Where the pointer leads is arithmetic** (`PaneDropZones.swift`). The
  outer three tenths of a pane lead to that side and the middle into the
  pane. Where the pane's edge is the edge of a group of panes laid out the
  other way, a band 24 points deep leads to the side of the group, one
  band for each group, the outermost nearest the edge.
- **A pane put beside one in a row that runs the same way joins the row**,
  with half of that pane's room. Anywhere else the two make a split of
  their own. Split Right and Split Down still nest, as they did.
- **A drop that would change nothing is refused**: a pane on itself, or
  where it already is. What is arranged is compared, not what the panes
  are called or how big they are.
- **A view lies over each pane's note for as long as a drag lasts**
  (`PaneDropView`, AppKit), and takes the drop. It is in front of what the
  note has that takes drags, a board's columns among them. AppKit asks it
  about a drag through calls a test can make, and the window check makes
  in the running app. Rows of tabs keep SwiftUI's own drop.
- **Nothing tells the app that a drag ended without a drop.** SwiftUI says
  when one begins. While one is in flight the window looks at the mouse
  button every 0.15 s and ends it at the second look that finds the
  button up, so that nothing is left lying over the panes. A drop ends it
  at once.
- **The tint is SwiftUI's**, over a pane or a whole split, and takes no
  clicks and no drags.

## Emoji

Built from `docs/superpowers/specs/2026-12-11-emoji-library-design.md`,
which was not put to the owner first either: its calls are there to be
corrected. The design says why each call was made. This says what is
there.

- **The list is Unicode's, in the core** (`core/src/emoji/`): Emoji 18.0,
  3,963 emoji in nine groups, with CLDR 49's English words for each. It
  is one file, `data.tsv`, which `tools/emoji/generate.py` writes from
  Unicode's own files. Those are not kept here. `BUILDING.md` says how to
  take a newer list.
- **A choice is an emoji without a skin tone.** Its five tones are on it,
  and for two people its twenty pairings of two: 1,923 choices. The parts
  emoji are built from, a skin tone or a hair colour by itself, are not
  choices.
- **The search is in the core**, so that both apps find the same things.
  Every word typed has to begin a word of the name or of the other words.
  Names that begin with what was typed come first, then names, then other
  words, each in Unicode's order.
- **The Mac leaves out what it has no picture for**
  (`EmojiGlyphs.swift`). It asks the emoji font to lay each emoji out and
  keeps those that come out in the room of one, all from that font. It
  does not count glyphs: two people in two tones are two, one over the
  other. On macOS 27.0.1, 19 of the 3,963 are left out, all of Emoji
  18.0, and 1,914 choices are shown. This is worked out once, off to the
  side, when the app starts.
- **One panel for all three uses** (`EmojiPickerController.swift`, AppKit):
  a field that looks for an emoji by a word, a menu of skin tones, a
  button for each group, the pictures eight to a row in a collection view
  of the system's, and the name of the one pointed at. A SwiftUI popover
  holds it for a note's icon, and one of the editor's for a callout's and
  for the text.
- **Suggested is what the old panels offered**, the 48 for a note and the
  12 for a callout, in their old order, ahead of the groups. Recent, the
  last 24 chosen, is ahead of that.
- **What was chosen lately and the skin tone are in the app's
  preferences** (`emojiRecent`, `emojiSkinTone`), not in the library.
- **In the text, an emoji goes where the click was.** The text view
  selects the word under a right-click before it asks what goes in the
  menu. So it notes what was selected when the click arrived: the emoji
  goes over that if the click was in it, and otherwise where a plain click
  would have put the caret. It is typed as the keyboard would type it.
- **The panel for a note's icon is asked for of the window's workspace**
  (`Workspace.iconPanel`), one pane at a time. The button asks there and
  so does the window check, which cannot press a SwiftUI button.
- **The app carries Unicode's license notice**, beside Sparkle's. The
  list is made from Unicode's data, under the Unicode License v3.

## Tables and files

Built from `docs/superpowers/specs/2026-12-12-tables-and-files-design.md`
on 2026-12-12. The owner was asked one question, what "work with" should
mean for a file, shown the design in outline, and answered "proceed": a
file is turned into a page and not kept. Everything below that is the
designer's call, there to be corrected. The design says why each was made.
This says what is there. It was published in 0.6.0.

- **A table is blocks in the note**, as the design chose: a table holds
  rows, a row holds cells, and a cell has its text on it as a list item
  has (`EditorBlock.swift`, `EditorDocument+Tables.swift`). So typing,
  marks, links, emoji, undo and paste in a cell are the ones every block
  has.
- **A cell holds text and nothing else**, and no cell is merged. A table
  from somewhere else that has more in it (a list in a cell, a merged
  cell) is kept as a block this editor does not know.
- **One view draws a table** (`TableBlockView.swift`), and has one text
  view, which it puts over the cell being typed in. A cell's text is
  measured and drawn by TextKit 2 (`CellTextLayout.swift`), the engine the
  text view uses, so a cell does not shift when it is clicked into. A test
  holds the two to the same height.
- **Plain text on one line is not laid out to be measured.** It is given
  the height of a line of its font. Everything else is laid out. That is
  what lets a sheet of thousands of cells open.
- **The rules that keep a table whole** are in the edits every block has
  (`EditorDocument+Editing.swift`): a cell is not split, joined, moved or
  removed, and whatever would select part of a table selects all of it.
- **The readers are in the core** (`core/src/formats/`): `zip.rs` for the
  container, `csv.rs`, `xlsx.rs` with `numfmt.rs` for Excel's number
  formats, `docx.rs`. `miniz_oxide` unpacks and `roxmltree` reads XML.
  The `zip` crate was tried and left out: with everything optional off it
  still brought `nix`, `getrandom` and `zeroize`.
- **`Store::import_file` chooses a reader by the file's extension**, and
  `import_extensions()` across the binding says which there are.
- **The library's schema did not change.**

**The limit, measured.** A page of one table of 10,000 cells (1,000 rows
of ten, 1.4 MB as stored), on this Mac on 2026-12-12, built for release
as the app is: 254 ms to open, 47 ms to save (33 for the editor to write
the note, 14 for the core to keep it), 3.8 ms for a letter typed in a
cell, 1.7 for Tab, 7 to add a row. The aim was a save under 50 ms, so
`PAGE_CELLS` is 10,000. It is close: the editor's writing of the note is
the larger part and has not been looked at for speed.
`EditorTableLimitTests` prints these.

**What a second reader found.** When the eighteen tasks were done, the
whole change was read by a reviewer that had not seen it built. It found
seven things worth fixing, and each was fixed with a test that failed
first:

- **A Word file of 57 KB overflowed the stack**: 20,000 paragraphs, each
  saying it was a list level deeper than the last. A list is now held to
  Word's nine levels.
- **An HTML table of 48 KB took a gigabyte**: every cell claimed fifty
  columns and every row below, so each row began fifty columns further
  right. Nothing is placed past the fiftieth column now. Reached by a
  paste as well as by a file.
- **A workbook of 2 KB took 424 MB**: one long string, named by every
  cell. A sheet is now gone through twice, first for its shape and then
  for the cells a page could take, a cell holds no more than Excel's
  32,767 characters, a format no more than its 255, and a page takes 1 MB
  of text in its tables.
- **Deleting a block beside a table of 10,000 cells took ten seconds.**
  It looked the note over twice for every place the caret can stop. Now
  it is one walk, and takes milliseconds.
- **A number past fifteen digits lost its last one**, `861234567890123`
  shown as `…124`. A number is now written out to fifteen digits and
  rounded as written, which is what Excel does.
- **A Word file with 20,000 fields left open took seven seconds.** Sixteen
  fields inside one another are followed, and notes are found by a table
  and not by a search.
- **A CSV file of nothing but commas took 27 times its size.** A row
  keeps fifty fields and counts the rest.

Two more came out of the same reading: Excel's `_x000D_`, its way of
writing a carriage return, was shown as typed and is now read, and a tie
between separators in a CSV file now goes to the semicolon before the
comma.

It set these aside as small, and they are as they were:

- An import runs on the thread that draws, so a file of many megabytes
  holds the window still while it is read.
- A click on a column's edge with no drag is a step to undo that undoes
  nothing, and takes the steps to redo with it.
- A picture pasted into a cell does nothing, and says nothing. (Since
  put right with the screenshot fix below: Paste is greyed in a cell
  when the clipboard holds only a picture.)
- Day 0 of Excel's calendar shows as 31 December 1899 where Excel shows
  0 January 1900, and `[ss].00` ends in a dot.
- A Word table with two header rows has one after it is first saved.
- A workbook too big for a page, whose import fails part of the way,
  leaves the pages it had made.

Where it stops short of the design, or went another way:

- **Footnotes and endnotes share one run of numbers**, in the order each
  is first referred to. Word numbers them apart.
- **A numbered heading comes in as a heading**, without its number, and a
  list item with nothing in it is left out.
- **The separator of a CSV file is found by counting each candidate
  outside quotes**, row by row, not by splitting the rows with each, and
  a tie goes to a tab, then a semicolon, then a comma.
- **In the menu bar, Move Row Up and the like are not greyed out at a
  table's edge.** They do nothing there. The menu a right-click brings up
  does grey them out. The menu bar is told three things of the table the
  caret is in, through the window's `Workspace`: its two header switches
  and how the caret's cell is aligned.
- **To accessibility the grid says it is a table and how big.** Its cells
  are not offered one by one: the cell being typed in is a text view like
  any other.
- **Excel's built-in formats 27 to 36 and 50 to 58**, the East Asian date
  forms, are not written out, and a date in one shows as its number.
- **A picture in a Word file that the Mac's pictures do not cover** (EMF,
  WMF) is left out.

## Pasting a screenshot

On 2026-12-12 the owner wrote: "I cannot paste a screenshot from my
clipboard into a note." The editor has turned a picture on the clipboard
into an image block since it was written, and a test said so. The test
called the editor directly. Command-V does not: it is the Edit menu's
Paste, which first asks the text view with the keyboard whether it can
be chosen, and a text view knows the kinds of text it reads and no
pictures. With a screenshot on the clipboard, which is a picture and
nothing else, the answer was no, the item was greyed, and the key did
nothing. A picture file copied in the Finder did paste, because the text
view counts file names as something it reads.

The editor answers that question now (`canPaste` in
`BlockEditorController.swift`): text, the editor's own blocks, a
picture, or picture files. In a code block only text counts, and in a
table's cell text and no picture. Tested through the text view's own
answer to the menu, with a clipboard of the tests' own, and in the built
app by `--self-test`, which pastes a picture that way and sees it shown
from the image store. The system's clipboard is never touched by a test,
so Command-V on a real screenshot in the running app has not been
pressed by anyone but the owner.

Two things the fix left as they were, which a later reading of the whole
found: picture files copied in the Finder still enable Paste with the
caret in a table's cell, where pasting puts nothing in the cell and
keeps a picture nothing uses, and Paste and Match Style is greyed for a
picture alone though it would paste one.

## PDFs

Built from `docs/superpowers/specs/2026-12-12-pdfs-design.md` on
2026-12-12, the second of the three pieces. The owner was shown it in
four lines with the first piece and answered "proceed": a PDF is kept
whole in the library as a note of its own kind, opens as its real pages
in the system's own PDF view, is found by search, and a command makes an
editable page of its text. Everything below that is the designer's call,
there to be corrected. It was published in 0.6.0.

- **The file is kept**, in `files/` in the library's folder, named by
  the hash of its bytes as a picture is, so the same PDF imported twice
  is stored once (`core/src/store/files.rs`). It comes back out byte for
  byte with File ▸ Export PDF….
- **A PDF note is a page underneath.** What makes it a PDF is a row in a
  table of its own, as the GitHub board is a to-do list with a row in
  `github_board`. SQLite cannot add a kind to the list the `notes` table
  checks, and this way no table is altered.
- **The library has a third schema.** It adds `files` and `note_files`.
  A library this build has opened is refused by 0.5.4 and everything
  before it, with "this library was written by a newer version of
  Heracles". That is how the second schema went too, and it means a
  person who tries this build on their real library cannot go back to
  the published app with it. Nothing that was in the library is altered,
  which is tested against a library made by each earlier schema.
- **The core never reads a PDF.** The app reads each page's text with
  PDFKit and hands it over with the file (`PDFReading.swift`,
  `Store::import_pdf`). That text is the note's document: a paragraph
  for each page, a line of the page to a line, a divider between pages,
  and nothing a reader would see that the PDF does not say. So search
  finds a PDF with nothing changed in the search.
- **The pages are shown by PDFKit's `PDFView`**, which is what Preview is
  made of: native, no web view. The bar over it is the app's
  (`PDFNoteView.swift`, `PDFPaneController.swift`): thumbnails, the page
  and how many, zoom, Make a Page of Its Text, and Find.
- **A PDF is imported off the thread that draws.** The foot of the
  sidebar names what is coming in, and the note opens when it is whole.
  Other kinds of file dropped with it come in at once, so the PDFs land
  after them.
- **A file leaves the library with the last note that shows it**, when
  that note is deleted for good or the trash is emptied, and at no other
  time.
- **A PDF holds no notes**, as a to-do list holds none.

**What a second reader asked, and what was decided.** The design was
read by a reviewer that had not seen it written, as its builder would
read it. It asked four things. None was put to the owner, and each is
theirs to overturn:

1. **Whether to add the sweep at launch that the first draft leaned
   on.** There is none. The core has had `collect_unused_images` since
   the image store was built, and the app has never called it, so
   pictures cut from notes are never deleted from the library's folder.
   That was found here and is left as it is: starting to delete
   pictures in libraries that never were swept is not this piece's
   call. A PDF's file goes with its note instead, as above.
2. **A PDF that opens without a password and forbids copying**, as
   statements and tickets often do. Its text is read and kept for the
   search, as Spotlight does. It is not copied out: no page is made of
   it and it is not exported as Markdown. The PDF view does not let it
   be copied either. The other way would have been to leave such PDFs
   unfindable.
3. **How big the page made of the text may be.** 200 of the PDF's pages
   and 1 MB of text, measured below, and since the second reading of the
   whole, 400 blocks, with the megabyte counted as what it costs to
   keep. A PDF with more makes an empty page
   with pages inside it, "Pages 1 to 200" and so on, as a workbook too
   big for a page makes a page for each sheet.
4. **Whether a long PDF may hold the window still.** No: it is imported
   off to the side.

**The limit, measured.** A page made of a PDF at its limits, on this Mac
on 2026-12-12, built for release as the app is. Each is 200 of the PDF's
pages and about 1 MB as stored, in 399 blocks:

| Lines of | Lines in the page | To open | To save | A letter typed |
|---|---|---|---|---|
| 90 letters, as a book has | 7,301 | 452 ms | 26.5 ms | 5.0 ms |
| 40 letters | 11,400 | 534 ms | 28.0 ms | 7.4 ms |
| 25 letters, as an index has | 13,890 | 582 ms | 28.8 ms | 9.0 ms |
| 12 letters | 16,818 | 625 ms | 29.4 ms | 11.2 ms |
| 6 letters | 18,800 | 625 ms | 26.5 ms | 12.9 ms |

A page of 200 pages of one line each opens in 226 ms and saves in under
2, and so does one of 100 pages of three paragraphs each. The aim is a
save under 50 ms and a key under 16, as for tables, so the limits stand.
`PDFTextLimitTests` prints these. Reading the text of a thousand plain
pages took PDFKit 1.2 seconds, in a program made to try it and thrown
away.

The first build measured the first row only, with the limit counted in
letters: 1 MB of letters was 1.6 MB as stored and saved in 40 ms. Lines
of 6 letters made the same megabyte 7.9 MB as stored, which saved in
214 ms and took a tenth of a second to answer a key. That is what the
second reader measured, below.

**What a second reader found.** When the ten tasks were done, the whole
change was read by a reviewer that had not seen it built. It found no
way for a kept file to be lost, and none for the text of a PDF that
forbids copying, or of a locked one, to get out. It ran 3,000 rounds of
importing a PDF on one thread against deleting every PDF on another,
and no note was left without its file. It found three things worth
fixing, and each was fixed with a test that failed first:

- **A PDF of 98 KB made a note of 655 MB.** It said one glyph was a
  letter and two line ends, 85,977 times to a page. The limits on a
  PDF's text counted letters, and a line costs about 48 bytes to keep
  beyond its letters and a paragraph about 112. The import took 13
  seconds, held the window still for 11 of them, and added 1.3 GB to the
  library's folder, and the page made of it had a million blocks, which
  the editor could not open. Now every line and paragraph is charged
  against the limits, a page of a PDF keeps a hundred paragraphs (past
  that an empty line is a line break, so no word is lost), a made page
  holds 400 blocks, and the app cuts a page's text before it crosses to
  the core. The same text is now kept in under 24 MB and made into
  pages of 400 blocks, in under four seconds where it took forty-one.
- **The first search for a word in a long PDF held the window still**:
  1.2 seconds in a thousand pages, 3.3 in three thousand. A word is now
  looked for off to the side, the first place found from where the
  reader is shows as soon as it is found, and Return steps through what
  has been found. Looking for a word now starts at the page being read
  and not at the last thing selected.
- **A page number of -9223372036854775808 crashed the app.** One was
  taken from it before it was held to the pages there are.

It also found three things untested, which now are: the bar's own
fields, pressed in the real pane in a window nobody sees
(`PDFBarTests`); a file that grows past the limit while it is copied,
with a named pipe; and the made page in more than one shape of text.

It set these aside as small, and they are as they were:

- Importing holds the library's lock while it writes: 60 ms for a book
  of a thousand pages, most of a second for 16 MB of text.
- Making a page of a PDF's text runs on the thread that draws: 92 ms for
  the book, two seconds at the most text there can be.
- If the write fails after a PDF's file has its place, the file stays in
  `files/` with no record. Nothing cleans it up.
- A kept file that is damaged on the disk is not put right by importing
  the same PDF again.
- The core does not itself refuse a note put inside a PDF. The app
  never does it, as with a to-do list.
- A PDF imported into a section that is trashed while it comes in
  arrives there untrashed, and goes with the trash when it is emptied.
- The store of kept files forgets every file no note shows. That is
  right while notes are all that use it, and wrong the day attachments
  do.
- The list of imports under way is never cleared of the ones that
  ended.
- Export as Markdown… is offered for a scan, and writes an empty file.
- A file PDFKit cannot open is said to be "missing from the library".
- Search is slower with large PDFs in the library: 30 to 40 ms for a
  hit in 16 MB of text.

And one thing about the editor that is older than this work: a page of
many short paragraphs opens slowly, and worse than in proportion. 1,000
paragraphs of one letter took 1.8 seconds, 2,000 took 8, and 4,000 took
45. A page made from a PDF is held to 400 blocks, so it cannot be one of
those. A long Markdown or Word file can be.

Other calls made on the way:

- **A PDF with a password is kept and shown, and its text is never
  read**, not when it is imported and not after it is unlocked in the
  view. Text in the library would be the PDF without its lock. So such a
  PDF is not found by its words.
- **One page of a PDF keeps 256 KB of text, and a whole PDF 16 MB.**
  What is past either is shown and not searched. Nothing says so in the
  app.
- **A page's lines are kept as lines.** PDFKit gives a page's text a
  line at a time, with no sign of where a paragraph ends, so the page
  made of it has a line break at the end of every line. Joining lines
  into paragraphs would be a guess that ruins lists and tables.
- **The made page is named for the PDF with " (text)" after**, and goes
  right after it. Made twice, there are two.
- **Export PDF… is named for the note**, not for the file as it was
  called when it came in. The file's old name is not kept.
- **Find goes round** from the end of the PDF to its start, takes no
  notice of capitals, and turns the field's text red for a word that is
  nowhere.
- **Where the reader was**, the page and the zoom, is kept for each PDF
  in each window while the app runs, and not between runs.
- **What a crash leaves half copied** is in `files/incoming/`, and is
  cleared when the library is opened once it is a day old.
- **Duplicating a PDF note** makes a second note showing the same file.

Where it stops short of the design, or went another way:

- **The menu bar's three items were not seen enabled.** Export PDF…,
  Make a Page of Its Text and Find in PDF… follow the window in front.
  The window check's copy of the app is never in front, so every such
  item is greyed there, Move to Trash among them. The rule each item
  reads is tested, and the items are checked to be in the menus.
- **Command-F is new to the app**, and only does anything with a PDF
  open.
- **`page_from_pdf` is three writes**, not one: the page, the pages
  inside it, and the move to its place. A failure between them leaves a
  whole page at the end of its parent.

## The whiteboard

Built from `docs/superpowers/specs/2026-12-12-whiteboard-design.md` on
2026-12-12, the third of the three pieces. The owner asked for "a
feature rich whiteboard capability that rivals xtile", was shown it in
four lines with the first piece, and answered "proceed": a new kind of
note that is an endless canvas; cards placed and sized freely, each
holding real note content edited in place, and a page on a board as a
card that opens it; sticky notes, shapes, arrows that stay joined and a
pen; snapping, grouping, front and back, undo, export, and search.
xTiles was taken to mean cards of real content arranged freely, more
than a drawing board. The owner was told that reading and did not
correct it. Everything below it is the designer's
call, there to be corrected. It was published in 0.6.0.

- **A whiteboard is a page underneath**, with a row in a table of its
  own, `whiteboards`, as a PDF is. **The library has a fourth schema**,
  which adds that table and alters nothing. A library this build has
  opened is refused by 0.5.4 and everything before it.
- **A board's things are its document.** Its top nodes are `boardCard`,
  `boardLink`, `boardShape`, `boardArrow` and `boardInk`, in order from
  the back to the front, and a card's children are ordinary blocks. So
  saving, the revision that keeps two windows in step, search, the
  record of pictures used, duplicating and the Markdown export are the
  ones a page has, with nothing added to the core but which notes are
  boards. A board is saved whole, as a page is.
- **A card is the editor.** The page of blocks a note's editor lays out
  is put straight into the card, one editor to a card, set up as "in a
  card" when it is made: as tall as its text, margins of 12, no handle
  beside a block, the slash menu shown above the canvas
  (`EditorSetting` in `BlockEditorController.swift`). A page's editor
  is as it was.
- **The canvas is AppKit's**, a view in a scroll view that magnifies
  (`Whiteboard/WhiteboardCanvasView.swift`), from a tenth of its size
  to four times. Every thing on it is a view of its own, in the
  document's order, so a stroke can lie over a card and Bring to Front
  means what it says. The canvas answers what is under the pointer from
  the document, and only the card being typed in takes clicks itself.
- **The board is a value** (`BoardDocument.swift` and the files beside
  it): reading and writing, every edit, the geometry, the snapping, the
  pen's smoothing and the history are plain functions of it, tested
  with no view.
- **Undo is the board's**, a hundred steps. While the caret is in a
  card, Command-Z undoes the typing there first and then goes on to the
  board. All that was typed in one visit to a card is one step of the
  board's.
- **A note dragged from the sidebar is a link** on the board, which
  shows the note's icon and name and opens it on a double-click. The
  sidebar's drag had to allow a copy for this: in the sidebar a note is
  still moved.
- **A picture is in a card.** A picture file dropped on the board, or a
  picture or text pasted from elsewhere, arrives in a new card.
- **Export** as a PDF, which keeps a card's text as text, or a PNG at
  twice the size and no more than 8,000 pixels a side. Both leave out
  the selection and the dots.

**What a second reader asked, and what was decided.** The design was
read by a reviewer that had not seen it written. It asked five things.
None was put to the owner, and each is theirs to overturn:

1. **Must a stroke, a shape or an arrow be able to lie in front of a
   card?** Yes. The first draft had the canvas draw them, which would
   put them behind every card. Every thing is a view of its own.
2. **Has the editor been tried in a canvas that magnifies?** It had not.
   The trial was the build's fourth task, in tests, at half size, true
   size and twice: it types, its height in its own points does not
   change with the zoom, and putting the caret in a card in view does
   not move the canvas. A click landing in the right place in magnified
   text, and an input method's window there, are AppKit's and untried.
3. **Command-D is taken**, by Note ▸ Duplicate. It duplicates what is
   selected on a board while a board has the keyboard, and the note
   everywhere else.
4. **Is this pane's undo dropped when another window's save is read
   in?** Yes, as a page's is.
5. **Where would a card's height live if cards out of view had no
   editor?** Nowhere, so every card has its editor from the moment the
   board opens. That is what opening a big board costs: see below.

**Measured**, on a build for release, on this Mac: a board of 200 cards
(a heading, a paragraph and three checklist items each), 50 arrows and
500 strokes of 30 points, 385 KB as stored. To open it, 1.7 seconds. To
save it, 10 ms. A step of a drag, 4.6 ms. A letter typed in a card,
0.2 ms. Zoom to fit, 11 ms. The design's aim was a save under 50 ms,
which it meets five times over. Opening is the cost: 8.5 ms a card,
which is 200 editors made at once. Nothing stops a board growing past
that, and no bigger board was measured.
`WhiteboardLimitTests` measures it again: `BUILDING.md` has the
command.

Other calls made on the way:

- **A new card left with nothing typed in it stays**, empty. Undo takes
  it away.
- **Ungrouping one thing of a group takes the whole group apart**, and a
  group left with one thing is no group. There are no groups in groups.
- **An arrow joins things that have an inside**: cards, links and
  shapes. It does not join an arrow or a stroke. The arrow tool does not
  join a thing to itself. An end dragged by its handle onto the thing at
  its other end still does, and that arrow has no length and is not
  drawn.
- **An arrow is made with a head at its end.** Whiteboard ▸ Arrowheads
  sets the arrows selected to a head at the end, at both ends or at
  neither. The next arrow made has one head again.
- **A colour chosen with nothing selected** is for what the tool in hand
  makes next: the next sticky note with that tool, and otherwise the
  next shape, arrow or stroke.
- **Blocks copied in a page are pasted on a board as a card holding
  those blocks**, and a card copied on a board is pasted in a page, or
  in another card's text, as its blocks.
- **Things catch on the edges and middles of cards, links and shapes**
  in view or near it, and not on an arrow's or a stroke's box.
- **A copy pasted again lands 16 points further on each time**, so that
  two copies never lie exactly on each other.
- **A link has two handles**, to set its width. A card and a shape have
  eight. A card being typed in still shows its handles.
- **A shape made by a click has its middle there**, and a card its top
  left corner. A link made by a drop has its middle where the note was
  let go.
- **A link to a note in the trash still shows its name.** Only a note
  that is gone for good is "Missing note".
- **The colours are Grey, Red, Orange and so on in the menus**, and
  `gray` and so on in the document.
- **The dots are not drawn below 40% zoom**, and are left out of an
  export.
- **The canvas has a colour of the app's own**, a little off white in
  the light and off black in the dark. The system's colour for the
  space round a page looked heavy in the picture.
- **A card's shadow is its layer's**, so an exported PDF shows cards
  with their edge and no shadow.
- **Where the reader was**, the scroll and the zoom, is kept for each
  board in each window while the app runs, and not between runs.

Found on the way:

- **A board opened at a corner of its canvas.** The window check found
  it and no test had: in the app a board is given its document before
  its pane has a window, so there was nothing to scroll. The board now
  waits to be placed until its canvas is in a window with a size, and
  the tests load a board in the order the app does.
- **Going into a card added a line to it each time.** The editor's own
  way of putting the caret at the end begins a new paragraph in a page.
  A card puts the caret after its last text.
- **A picture dropped over a card went nowhere.** AppKit gives a drag to
  the frontmost view that asked for its kind, and a card's page asks
  for picture files. A card takes drags only while it is typed in, and
  a picture let go over any other card makes a new card there.

**What a reading of the whole found.** When the build was done, a
reviewer that had not seen it built read all of it, with the fix for
pasting a screenshot, and ran probes of its own in a copy. It stopped
once on a sign-in error and was started again. It found nothing that
crashes, nothing changed for a page's editor, the sidebar or the menus,
and one way to lose work. Nine things were put right, each with a test
that failed first:

1. **The pen's colour could not be chosen.** A colour could be set only
   with something selected, and the pen selects nothing, so every stroke
   was grey until it was selected afterwards and coloured.
2. **Widening a card by its side fixed its height** at what its text had
   needed when it was narrow, and left it mostly blank.
3. **A click in the empty part of the card being typed in ended the
   typing.** A new sticky note is mostly empty. The click now puts the
   caret after the text nearest it.
4. **Redo in a card could take away what had just been typed**, when a
   step of the board's had been undone before. Typing now ends what
   could be redone, as any other change does.
5. **Two views of one board, each changed within a third of a second of
   the other, kept only the second's change.** This was the rule the
   design took from a page, and the one way found to lose typed words.
   Now every other view of a board saves, and this one reads that,
   before it is worked on: when it takes the keyboard, when its window
   comes to the front, and before a drop.
6. **A change made a moment before a window closed could be lost**: the
   save that was waiting went with the pane. The reviewer could not see
   whether closing a window by its red button reaches the pane's own
   save, so the waiting save now holds on until it is made.
7. **An arrow's heads could not be changed**, though the design gives it
   one, two or none. Whiteboard ▸ Arrowheads.
8. **Blocks copied in a page were pasted on a board as lines of
   Markdown**, and a card copied on a board gave a page only its words.
9. **One suite of tests asked the system's clipboard what it held**, to
   say whether Paste could be chosen. It read and never wrote. Every
   test of a board has a clipboard of its own now.

Left as they are, each small, and each the owner's to ask for:

- Command-Delete deletes what is selected, Command or Option with Left,
  Right or Down nudges while Up does not, and Return with a modifier
  goes into the card: three places where a rule about modifiers reaches
  only the last key named. They are the build's only three warnings.
- After a change to the board made with the caret still in a card (a
  colour from the bar), Command-Z counts the typing twice: text gone,
  text back, colour undone, text gone.
- A run of arrow-key nudges is not ended by a visit to a card, so one
  Undo takes back the typing and the second nudge together. An arrow key
  with only a joined arrow selected leaves a step that undoes nothing.
- A double-click in a card puts the caret at the end of the block
  clicked, not where the click was. A card's top handle moves the card
  when it reaches the text, instead of stopping.
- Space can stay held if its key is let go in another app. Nothing
  scrolls when a thing is dragged to the pane's edge.
- Text pasted twice from elsewhere makes two cards exactly on each
  other. A PDF of a board whose things are very far apart has a page too
  big for some readers.
- The menu bar works out what can be chosen on a board eight times at
  each change: 8.7 ms each for the board of 200 cards, built for
  testing. It is not in the measure above, and a drag on a big board
  has not been watched by hand.
- Two things dropped on two views of one board within a third of a
  second, neither with the keyboard, would still keep only the second.
- An attribute this version does not know, on a card or a shape it does
  know, is dropped when the board is saved. A node it does not know is
  kept.
- A save that fails is not tried again until the next change, as with a
  page.
- No test has the caret in a card when the note is trashed, the pane
  closed or the app quit. The reviewer's probes saw each of them save.
- **The bar's commands do not hand over between two views of one
  board.** Found on 2026-12-19 while the mind map was built, and not
  changed. A command from the bar or the Whiteboard menu (a colour for
  what is selected, say) does not first have the other views of the
  board save, as taking the keyboard does. So a change made from the bar
  within a third of a second of a change in another pane showing the same
  board can lose that pane's unsaved change. On a mind map everything
  that changes the map has the other views hand over first: a command
  from the bar or a menu, a press, a key, a letter typed and an undo.

Where it stops short of the design:

- **The bar and the menu items were not pressed.** What they call is
  tested, and the menus are read off the menu bar by the window check,
  whose copy of the app is never in front, so the items are greyed
  there as the PDF's were.
- **Command with the scroll wheel** is tested through the call the
  wheel makes, and a pinch not at all: neither event can be made for a
  window that is off the screen.

## Mind maps

Built from `docs/superpowers/specs/2026-12-18-mind-maps-design.md` on
2026-12-18 and 2026-12-19, and put right from a reading of the whole on
2026-12-21. Published in 0.7.0. The owner asked for mind mapping "rich
and fully featured similar to xmind, but far more intuitive", was shown
it as a sketch and ten
lines, and answered "proceed". They did not say what in XMind gets in
their way, so "more intuitive" was read by the designer as five rules:
three keys make a map (type, Tab, Return), nothing is placed by hand and
a drag shows where it lands, no panels and no modes (one menu at the
topic, opened with `/`), what Heracles already taught, and things stay
where they were put. That reading is the first thing for the owner to
correct.

- **A mind map is a page underneath**, with a row in a table of its own,
  `mind_maps`. **The library has a fifth schema**, which adds that table
  and alters nothing. A library this build has opened is refused by
  0.6.0 and everything before it.
- **A map's topics lie side by side in its document**, each naming its
  parent, so the document is three levels deep however deep the map is.
  Saving, the revision that keeps two windows in step, search, the
  record of pictures used and duplicating are the ones a page has.
- **The core knows a map's shape**, because it makes a page into a map
  and a map into a page, reads XMind, FreeMind and OPML files, and
  writes OPML and Markdown. The app draws and edits it.
- **The canvas draws every topic itself** from a layout worked out in
  plain Swift, and one text view is moved to the title with the caret.
  Pan and zoom are the whiteboard's, taken out of it into a part both
  use.
- **Seven shapes** for the whole map or one branch: a map on both sides,
  a tree to the right or the left, an org chart, a list, a timeline and a
  fishbone. **Five looks**: Classic, Boxes, Soft, Bold and Ink, each in
  the Mac's own colours, light and dark. **An outline** of the same map,
  with a list's keys.
- **What a topic carries**, from the `/` menu, the right-click menu and
  the Mind Map menu: a checkbox, emoji markers, labels, one of the nine
  colours, a link, a picture, and a note that is the editor a page has.
  The bar holds the commonest of them: a checkbox, a marker, a note, a
  colour, the shape and the look. Labels, a link and a picture are not
  in the bar. **Between topics**: relationships, boundaries and
  summaries.
- **In and out**: Note ▸ Make a Mind Map of This Page and Make a Page of
  This Mind Map; File ▸ Import… takes `.xmind`, `.mm` and `.opml`; File ▸
  Export Mind Map as PDF…, PNG… and OPML…; Export as Markdown… writes
  the page a map would make. Search finds a map by its titles, labels,
  notes and the words on relationships and boundaries.

**The calls made in building it that the owner did not make.** Each is
written as a rule in the design. Any can be overturned.

- The PDF of a map is drawn in the light colours, with no paper behind
  it, whatever the Mac is set to. Its picture (PNG) follows the Mac,
  light or dark, on its paper. A whiteboard's PDF, by contrast, is dark
  on a dark Mac.
- A main topic gets a colour of its own when it is made: the first of the
  nine that the fewest of its siblings have. It keeps it when branches
  are reordered, and a main topic dragged under another branch keeps its
  own colour until Colour ▸ None is chosen for it.
- A map made from a file, or from a page, is given branch colours the
  file did not have, by the same rule. A summary's topic gets none.
- A relationship takes, of eight ways between its two topics, the first
  that crosses no other topic, or else the one that crosses the fewest:
  the plain curve, bowed one way or the other, bowed further, or out and
  round from the same edge of both. That is not always none, and it is
  still drawn over what it crosses. The way can change as topics are
  added or moved. Its words go at the place along it nearest the middle
  where they cover no topic and no fold dot, and at the middle if there
  is none. With more than two hundred relationships showing, each takes
  the plain curve and its words go at its middle: finding the ways is
  work for every relationship against every topic at every layout, and
  a file may bring twenty thousand.
- While the find field has the keyboard, what is typed, Return, Delete,
  Tab, the arrows, Escape and Command-Z are the field's, and the menus
  and their Command keys still act on the map.
- A topic's note opens as a sheet under it, and closes at Escape or a
  click anywhere else: on the map, in the sidebar, in another pane.
  Another app coming forward closes nothing.
- An XMind file of several sheets becomes a section named for the file,
  holding a map for each sheet. One sheet becomes one map.
- A note read from an XMind file holds no picture: a picture in a note
  could name an address on the web, which the app would fetch each time
  the note was shown.
- XMind's markers become emoji where one says the same, and a marker
  with no likeness is left out. A task done becomes a ticked checkbox.
- A map XMind drew clockwise has its left side read from the top here.
- A new main topic goes to the side of the map with less on it, and
  stays there until it is dragged across.
- A topic just made and given nothing is taken away when the caret
  leaves it. A checkbox or a colour alone is nothing. A command chosen
  then that would act on what is selected does nothing more: Delete
  Topic Only, Duplicate, Fold, Checkbox from the bar with the topic held
  behind its Label… panel, and the rest do not go on to the topic before
  it, no panel is opened for another topic, and a press on the ＋ beside
  it makes no child of another. Relationship is one of these, and does
  not leave the pointer drawing a line. The view's and the whole map's
  commands go on: the zooms, the outline, Find, the look, Fold All and
  Unfold All, Select All, Show Whole Map, Undo and Redo.
- What is selected is what is shown. A topic folded out of sight, left
  out of a branch shown alone or taken away is not selected: its nearest
  ancestor that shows is, in its place, once however many of its own
  were selected. A boundary that is not drawn and a relationship without
  both ends showing are not selected, and the outline draws neither. A
  title that no longer shows is no longer typed in: the outline ends
  the typing of a relationship's words or a boundary's title, keeping
  what was typed.
- A title or a note being typed gives way to a later change of it made
  in another view of the map. Only what is in the text and not yet in
  this view's map, a keystroke on its way, is kept over it. What an
  input method is composing counts as one, once: left as it is, it gives
  way to the next change read in, so that two compositions at rest in
  two windows cannot write over each other without end. When the other
  view's title is shown the caret stays where it was, and the title's
  own undo is emptied.
- A topic just made, with the caret in it and nothing typed, is in no
  save, so another view's map has not got it. When that map is read in,
  the topic is made again in it where it was, and stays, unless its
  place has gone.
- Whether Paste can be chosen is asked of the kinds of thing on the
  clipboard, never of what is in them. So Paste is offered for text that
  turns out blank, or a file that turns out to be no picture, and then
  does nothing.
- A link clicked in a title being typed is opened only if it is a web or
  mail address or a link to a note, as a topic's own link is.
- Note ▸ Duplicate of a mind map copies it with what is being typed. A
  page or a whiteboard duplicated within a third of a second of a change
  can still miss that change: left as it is.
- A boundary or a summary always holds a run of siblings on one side;
  made of topics with others between, it takes those in. A summary whose
  topics have all gone becomes an ordinary topic, with everything under
  it, and is not deleted.
- A map made and not yet named takes the name of its centre the first
  time that is typed, and after that the two are separate. A new map
  opens with its centre in the middle of the pane and the caret in it.
- Link… takes an address, or a link to a note copied with Copy Link. It
  does not find notes by name, because a page's link does not.
- A map is at most 100 topics deep; a key that would go deeper does
  nothing. An import stops at 20,000 topics, and says so in a floating
  topic.
- Command-D is the map's while a map has the keyboard, and Command-F is
  Find in Mind Map's, by the rule a whiteboard set for Command-D.
- Where the reader was, the scroll, the zoom and which view, is kept for
  each map in each window while the app runs, and not between runs.
  Nothing is stored about which view a map was last seen in.
- Text under about four points on the screen is drawn as a bar.
- A boundary's title longer than the boundary is cut short with an
  ellipsis.

**Measured** at 2,000 topics eight deep with titles of one to six words
and twenty relationships with words between topics anywhere on the map,
made in memory the same each run, by `MindMapLimitTests` (the test's
own comment has the command to run it built for release). On this Mac, built for
release, then built for testing:

| What | For release | For testing |
|---|---|---|
| Open (read, measure every title, lay out) | 68.0 ms | 146.1 ms |
| Lay out again, every title remembered | 6.5 ms | 65.6 ms |
| Type a letter (measure it, lay out again) | 7.0 ms | 65.5 ms |
| Type a letter and write the map | 13.2 ms | 76.2 ms |
| Save: write the map | 6.0 ms | 10.2 ms |
| Save: the core keeps it | 1.9 ms | 2.1 ms |
| Save in all | 7.9 ms | 12.3 ms |
| Draw what is in view at true size | 5.6 ms | 6.8 ms |

The map is 305 KB as stored. The design's aims were a save under 50 ms
and a letter under a frame (16 ms), and built for release both are met.
Finding the twenty relationships their ways, and placing their words
once with them, is most of the time to lay out again: about 2 ms built
for release, and about 50 ms built for testing, where a letter is then
four frames. Most of a draw is the dashes of the relationships that pass
through the view, each long curve dashed whole: drawn without dashes the
same view takes 1.9 ms.
The test holds each to a second, so that it fails only when something
has collapsed, not when the machine is busy. Nothing stops a map growing
past 2,000 topics, and no bigger map was measured.

**Found on the way, while the build was checked as a whole:**

- **A new map did not open with the caret in its centre**, as the design
  says. The window check found it. The model now marks a map just made,
  and the first pane to show it puts the caret there, taking the
  keyboard once its canvas is in a window.
- **A relationship's words sat over a topic between its ends**, seen in
  an exported map, and then in the snapshot over a folded topic's count.
  One rule now places them, used by the drawing, the click on the words
  and the text view that types them. While the words are typed, the
  place they had when the caret arrived is kept until it leaves, so the
  text view does not jump from under the caret.
- **A relationship ran through the topics between its ends**, through a
  main topic's title in the map and down through eight rows of the list,
  seen in the snapshot. It now takes the way that crosses the fewest, as
  above. A curve is taken as the straight pieces between 48 points along
  it, so that a long one does not step over a topic one line high.
- **In Ink a ticked checkbox was the accent colour.** It is now the
  text's colour with the tick in the paper's, on the map and in the
  outline.
- **The menu bar's keys for a map cannot be read by the window check.**
  The menu bar follows the key window, and the check's copy of the app is
  never the active app, so it has none. The Mind Map menu's keys come
  from one rule, which the window check and a test read instead.

**Left as they are**, each known, and each the owner's to ask for:

- A page made of a map leaves out the centre's markers, labels and link,
  and the titles of boundaries.
- VoiceOver is told nothing of a map's topics: see
  [Not built yet](#not-built-yet).
- A fishbone keeps its bones clear of one another by trying each bone
  against the rows of the others, so the work grows with the bones
  times the rows. No fishbone of many bones was measured.
- Each step kept for Undo holds a copy of the map's topics, a hundred
  steps at most.
- A FreeMind or an OPML file is read whole before anything is kept of
  it, up to 256 MB. An XMind file of up to 20,000 sheets is taken, a map
  for each. A title may be any length.
- The Label… panel does not scroll. On a map with more labels than fill
  the screen, those past its foot cannot be reached there.
- A note open on a topic in one view of a map closes when another view
  of the same map is worked on, keeping what was typed: handing over
  settles it.
- Reading another view's change in drops this view's steps to undo. So
  after a title typed in one window is changed in another, the first
  window cannot undo back to its own.
- When another view of the map folds away or deletes the topic being
  typed in, the typing ends and the nearest topic above it that shows is
  selected. Letters typed next go into that topic's title, in place of
  what it was. One undo brings its title back.

**The pictures.** `--snapshot` draws a map of 29 topics with one of
everything in each of the seven shapes, in each of the five looks, in the
dark, as an outline, and with the caret in a title and the `/` menu open.
All fifteen were looked at on 2026-12-19. Left as they are:

- A boundary's title longer than the boundary is cut short ("Wear on the
  d…").
- In an org chart, the lines down to the topics inside a boundary cross
  the boundary's title.
- Where every way crosses something, a relationship is drawn over what
  it crosses. In the sample, Tree to the Right's arrow crosses the
  picture of one topic and grazes another's title, Tree to the Left's
  the same picture and the end of a title, and the timeline's the title
  of a summary's topic. In the other shapes it crosses lines and no
  topic.
- A floating topic keeps its place when the shape changes, and in Tree
  to the Right it lies over a boundary and a topic of the map.
- In Ink, pictures and emoji keep their own colours.

## The database file

Found on 2026-12-13, in the library's folder on the Mac that makes
releases: a database file of one page, three weeks old, beside a log of
1.5 MB written the night before. That was read from the files' sizes and
dates, and the database was not opened. The owner was told, and answered
that it could be corrected if it needed to be. That it did was the
builder's call, there to be corrected. It is in 0.7.0.

- **Why it was so.** The core opens the database in SQLite's write-ahead
  mode (`core/src/store/schema.rs`). Each change goes to a log beside
  the database, `heracles.db-wal`, and SQLite copies the log into the
  database when the log reaches a thousand pages, about 4 MB, or when
  the database is closed. The app never closes it: it exits. So a
  library that is typed in lightly stays in its log, from one start of
  the app to the next, until the log has 4 MB in it.
- **What it cost.** No work: SQLite reads the database and its log
  together, and the log outlasts a crash. But a copy of `heracles.db`
  alone was an empty library, and the README called that file the
  library. The log is also the kind of file a tidying tool takes for
  rubbish.
- **What is done.** `Store::checkpoint` (`core/src/store/mod.rs`) folds
  the log in and empties it, with `PRAGMA wal_checkpoint(TRUNCATE)`. A
  library is folded in when it is opened. The app asks again as it
  quits, last, after every editor has saved and GitHub has had its few
  seconds (`AppModel.prepareToQuit`: the quit's work, moved out of the
  app delegate as it was so that a test can call it).
- **Held up, it is not an error.** If something else is reading the
  library at that moment, the store waits the five seconds it waits for
  anything, what the reader still needs stays in the log, and nothing is
  lost. A library that cannot be folded in still opens.
- **The schema did not change**, and the binding gains one function,
  `checkpoint`.

Tested. In the core (`core/tests/database_file.rs`, 3 tests), by copying
`heracles.db` alone to another folder and opening that as a library:
after a checkpoint, after a library is opened that a run left without
closing, and with a reader that began before a write, which holds the
checkpoint up for its five seconds. In the app (`AppModelTests`, 1
test): something holding work the library has not got, as an editor does
between a keystroke and its save, then the quit's work, then the same
copy. Three of the four failed before the change was written. The one
with the reader passed the first time it ran, and was seen to fail with
the checkpoint changed to call being held up an error.

Tried once outside the tests, with two runs of a program made for it and
thrown away: the first wrote a page and exited without closing, and a
copy of its `heracles.db` alone had no page. The second opened the
library and exited, and then the log was empty and the copy had the
page.

Not verified: the quit itself. `applicationShouldTerminate` calls
`prepareToQuit`, and nothing here quits the app the way a person does.
A run that ends any other way is folded in the next time the library is
opened. The copy in Applications is 0.6.0 and is as it was, so the
owner's own library stays in its log until a version with this in it
opens it. And `--self-test` and `macos/window-check.sh` were not run
again for this change: no app was built with it.

## A library folder

Built from `docs/superpowers/specs/2026-12-21-library-folder-design.md`
and its plan on 2026-12-21, on the branch `library-folder`. In no release
yet. The owner keeps their things in OneDrive and iCloud Drive, and asked
for the library to live there too, so that it is backed up with
everything else and reaches the other MacBook by itself. They were shown
the design as an outline and answered "I think that nails it. proceed".
What was settled while it was built is at the end of the design, under
"Settled while it was built".

- **A working copy on each Mac, whole files in the folder.** Every window
  reads and writes the library in `~/Library/Application Support/Heracles/`
  as before. The folder holds `library.heracles`, a whole database that
  is only ever replaced whole, and a file for each picture and PDF. The
  app never opens a database inside the folder: it copies the file out to
  `folder/` in the data folder and reads the copy.
- **The library has a sixth schema**, which adds four tables (for each
  note, column, task and comment, a count per working copy, a hash, a
  time and a gone mark for "what it says" and "where it sits"; the names
  of working copies; the library's ids; PDFs let go) and one index,
  `documents(note_id, revision)`. It alters nothing. A library this build
  has opened is refused by 0.7.0 and everything before it.
- **The core** (`core/src/store/folder/`) notices changes by comparing
  hashes (the stamp), makes and checks the library file, joins a library
  file into this one thing by thing in one transaction, puts right what a
  join leaves, keeps both versions of what was changed on both Macs,
  handles another library, makes the safety copies, and carries pictures
  and PDFs both ways. Nothing of the Mac is in it, and it was checked to
  compile for Windows (the gnu target).
- **The app** (`macos/Sources/HeraclesApp/LibraryFolder/`) keeps the
  choice as a bookmark with the path beside it, applies the choosing
  table, and runs rounds (look, take in, write, carry): 5 seconds after a
  change, every 60 seconds, when the folder changes, when the app or the
  Mac goes away or comes back, and once more on quitting, for 10 seconds
  at most. Only the join runs on the main thread. **File ▸ Library
  Location…** opens the sheet, and the foot of the sidebar shows the
  state when something is wrong. A round that fails, or a choice or an
  answer that comes to nothing, leaves a line in the Mac's log, which
  Console shows for the Heracles process under the category
  `library-folder`; no note's title or text is ever written there. The
  Mac's name and hardware are read only when a folder is in use or
  being chosen.
- **The editors.** A save of a page, whiteboard or mind map names the
  revision it was made from, and the core keeps a version from the folder
  stored since as a copy beside the note before it saves. A note's title,
  a task's title, notes and location, a column's name and Rename in the
  sidebar write only what was typed in them. A page, a whiteboard's card
  and a mind map's topic show a picture that arrives late without the
  note being opened again, and a PDF's pane says "This PDF hasn't
  arrived from the folder yet." until its file comes.
- **A working copy knows which file it lives in.** It records the number
  of its database file on the disk, and the moment it finds itself in
  another (a restore from a backup, a data folder copied to make a second
  one, a safety copy put back by hand) it takes a fresh identity before it
  counts anything. What it then changes is kept beside what the other
  Macs hold; what it did not change catches up. A restore that writes
  over the same file in place, or rolls a whole disk back, is noticed
  only when the folder's file shows it, by the earlier and weaker check,
  which stays. On Windows only that weaker check exists.
- **The round, at its edges.** After a round that joined, the exact stamp
  is made once more, so a change saved in the background just as the
  join ended still starts a round. Two copies writing the folder's file
  at the same moment no longer leave one taking the other's file for its
  own. A file put where none was expected never replaces one that came
  first, where the disk can make a link.

Tests: the core has 926 tests in all (`cargo test`), the library
folder's in `core/tests/folder_*.rs`. The app has 1,542 (`swift test`,
with 9 more for the bindings), the library folder's in the
`LibraryFolder…Tests` suites, `FolderCheckTests` and `FieldTextTests`.
Two real copies of the app on one ordinary folder
(`macos/folder-check.sh`): it passed, each of its seven steps in under 8
seconds.

**How the joining was checked.** A test that makes changes of every kind
on three libraries and passes library files between them in random
orders was designed and, at the owner's word on 2026-12-21 ("skip the
joining test. I want to do that manually myself"), not built. The owner
tries the joining by hand. What stands in its place:

- Each rule of the joining has tests of its own, with the order of every
  exchange set by the test. Most end with the Macs settled and their
  libraries the same, table by table, and with one more exchange that
  takes nothing.
- The joining (deletes, kept twice, adding to a library, Use That
  Library, the safety copy) was reviewed once as a whole, and its fixes
  checked again. "Putting things right" was reviewed, and its fixes
  checked again twice. Each time but the last the reviewer wrote and ran
  scenarios of its own in a scratch copy; the last check of "putting
  things right" was a reading. In the first review the ordinary delete,
  kept-twice and later-wins rules held in every one. What they found,
  each fixed with a test made from the scenario that showed it, and each
  fix checked again, except the same-day safety copy's (the last below),
  which only the final review read:
  - A working copy put back from a backup that wrote its file before it
    next took one in lost what was typed after the restore, on every
    Mac. It is now kept.
  - The mirror of it: a restored copy that changed a page more times
    than the restore lost replaced what the other Macs held. And a data
    folder copied to make a second one had the first's identity, so what
    the twin typed was lost. Both led to a working copy that knows which
    file it lives in (above).
  - With every notebook in the Trash, a page added on another Mac was
    hidden, and then lost at Empty Trash; the GitHub board could go the
    same way. There is now always a notebook the sidebar shows.
  - After **Use That Library**, a late file of the library set aside was
    taken back in, undoing the answer. It is now refused for good.
  - **Use That Library** restarted the revisions of a note both
    libraries held, so an open editor kept the set-aside text and would
    save it over the taken one. Revisions now go on.
  - The library set aside lost its pictures and PDFs at the next delete.
    Copies kept for safety now keep them beside them.
  - Joining the same file again counted a thing's staying against a
    delete again each time. It now counts once.
  - Renumbering made every later page in a notebook this Mac's change,
    so a delete or a trashing made elsewhere was undone. It now moves as
    few as it can; what is left of it is a known limit below.
  - The notebook made when none is shown took the first place, which
    pushed every notebook along and brought trashed ones back to the
    Trash. It now sits after everything at the top.
  - Smaller ones: a same-day safety copy could be deleted on a passing
    error, or left without its pictures; two Macs making the same copy
    kept two times for it; a copy could take its original's place.
- The builder of "putting things right" found that its renumbering made
  a kept-twice copy the person had deleted come back on a third Mac, and
  stopped. A copy no one has moved now keeps its fixed counts in its new
  place, and the test that caught it passes unchanged.
- One reviewer, of its own accord, wrote a rough random check of three
  Macs that compares every table that travels after they settle. By the
  last round 875 random histories had ended the same, with nothing
  hidden. That check is scratch, in a review folder outside the
  repository: the owner dropped that test and tries the joining by hand.
  It can be put in the repository if the owner wants it.
- The app's side was reviewed the same way, and its fixes checked again:
  a folder that could not be looked at was still used; this Mac's notes
  could be replaced after a page was made during the choice; **Stop
  Using This Folder** did not stop a round under way; a failed answer
  left a false line; a trial run could choose a real folder; the
  question could trap the person; a late picture showed only in a page;
  a failed save could take a revision its editor never showed. Each is
  fixed (see the choices below).

**The final review.** Three reviewers then read the whole branch: one
the core, one the app and its scripts, one the documents. The core's
reviewer ran again, in a scratch copy, the 875 random three-Mac
histories from before, and 240 new ones that add restores from a
backup, a data folder copied to make a second one, and a Mac that
answers **Add This Mac's Notes to It** or **Use That Library**. In the
new ones every text typed that nobody knowingly wrote over or deleted
was still in a document at the end. All of them held. What the review
found:

- One serious fault. A first note typed into the starting notebook of a
  new Mac was not counted as use, so choosing the shared folder could
  replace it with the folder's library, unasked. It now counts (below).
- Smaller ones, in the core:
  - the GitHub board could be given a new home in an archived notebook;
  - a thing that stayed against a delete took the time of the join, so
    an older change to a small field could win over a newer one;
  - sending files held the library while it removed files from the
    folder;
  - an empty same-day safety copy passed as whole, and a copy that
    failed part-way left its file behind;
  - another program's database was taken for a library from a newer
    version;
  - the name of a PDF's file, read from a library file, was not checked
    as a picture's is;
  - a library opened by an earlier build of this branch could lack the
    sixth schema's index;
  - some comments in the code were no longer true.
- Smaller ones, in the app and its scripts:
  - nothing was written to the log when a round failed;
  - following the folder's bookmark could try to mount a disk or show a
    system dialog;
  - the iCloud hidden versions marked resolved were whatever was there
    at that moment, not the ones joined;
  - a change that does not travel, such as the GitHub board refreshing,
    wrote and uploaded the library file again;
  - the sheet said the library was kept on this Mac only while a chosen
    folder was first looked at;
  - a file found unreadable before sleep could be set aside at once
    after waking;
  - work already queued could go on after quitting gave up on the last
    round;
  - the Mac's name and hardware were read at every launch, on the main
    thread, folder or not;
  - `HERACLES_DEVICE` was honoured outside a trial;
  - a second choice could start while one was running;
  - writing this Mac's library over a never-used one could keep, as
    seen, a mark of a file it had not put;
  - the trial copies of `window-check.sh` and `update-rehearsal.sh`
    could inherit a library folder;
  - the line at the foot of the sidebar did not say what clicking it
    does;
  - the timing tests' own checking slowed the whole suite.

Each was fixed in a last round, and that round's fixes were then read
again by one reviewer: read, with no scenarios run. The reviewers' own
scenarios, the random histories among them, were run once more against
the core's fixes before that, and all passed.

**Measured** in a release build, on a library of 2,000 pages of about
2 KB each in 20 sections, and 10 lists of 20 tasks, by
`core/tests/folder_size.rs` and `LibraryFolderLimitTests` (the commands
are in `BUILDING.md`):

| What | Measured | The design's limit |
|---|---|---|
| Take in a library file in which 20 of the 2,000 pages changed (stamp and join) | 42 to 43 ms in three runs on a busy machine; 39 ms on a quiet one | 50 ms |
| Write the library file | 38 to 46 ms in three runs on a busy machine; 32 ms on a quiet one | 250 ms |
| The main thread held by a round with nothing to do | under 2 ms (the timer that measures it cannot see below about 1 ms) | 20 ms |
| The library file | about 17.8 MB, of which the search index is about 7 MB | none |

The two core figures are the best of five in each of three runs, made
while the machine was busy with other builds; on a quiet machine it was
39 ms. The margin under 50 ms is 7 to 11 ms. The first measurement of
taking in 20 changed pages was about 91 ms, against 50. Most of it was
three stamps, each reading every document's revision past its 2 KB of
content, and the join checking whole a private copy the look had just
checked. The sixth schema gained one index,
`documents(note_id, revision)`, so that a stamp reads revisions alone,
and the join no longer checks whole a private copy this process checked
a moment ago. Every check of each thing in it still runs.

**The calls that are the owner's to overturn.** The design's list:

1. A copy is made only when a document, or a task's title or notes,
   differ. Anything else changed on both Macs is settled by the later
   change.
2. A delete is undone by any change the deleting Mac had not seen, a move
   included, and by anything put or changed inside what was deleted.
   Only what changed comes back, with what holds it.
3. The GitHub board does not travel, and its last-seen issues are in the
   library file.
4. Conflict copies the service makes are joined and moved to the Trash.
5. A folder that holds other things gets a `Heracles` folder made in it.
6. A library that has never been used gives way without a question, and
   "Add This Mac's Notes to It" is the default of the question.
7. The safety copy: one a day, five kept. The set-aside copy: kept.
8. The times: 5 seconds after a change, every 60 seconds, 10 seconds at
   most on quitting.
9. The state is shown outside the sheet only when something is wrong.
10. The library file's name, `library.heracles`.
11. A title, or a task's title or notes, typed on both Macs within half a
    minute: the later typing wins, and no copy is made.

And made while it was built:

- Among the sentences the design did not give, four that say what went
  wrong, or what is under way: "That folder
  can't be reached. Nothing was changed."; "That couldn't be done. The
  folder was left as it was."; "This is a trial run. It uses only the
  folder it was started with."; "Looking at the folder…".
- With no folder, the sheet says "The library is kept on this Mac only."
  With a folder chosen, it says "Looking at the folder…" until the first
  round has spoken. For a folder that holds another library, the foot
  of the sidebar says "This folder already holds a Heracles library."
- A folder in the Trash is not followed: it is treated as a folder that
  cannot be reached.
- A file Heracles set aside as unreadable is never read again.
- Copies kept for safety keep their pictures and PDFs beside them, as
  links to the same bytes where the disk allows, copies where it does
  not. A same-day copy is never deleted on a doubt: one found damaged is
  renamed aside with `.incomplete` added and made again, and any other
  error in checking it stops the join. Checking one leaves nothing
  beside it.
- The sixth schema gained one index.
- A working copy records the number of the file it lives in, and takes a
  fresh identity when it finds itself in another. The file's number
  alone: a Mac numbers its disks afresh at start-up.
- With no notebook the sidebar shows (not in the Trash and not
  archived), one titled `Notebook` is made, or brought back out, and sits
  after everything at the top. Someone who archives or trashes every
  notebook will find a `Notebook` there after the next join.
- Renumbering moves only what shares a place or is pushed, and what it
  moves is this Mac's change. That leaves the trait under Known limits.
- A folder that cannot be looked at when it is chosen is not used, and
  the folder in use before carries on, owed this Mac's changes. So is
  every choice or answer that comes to nothing.
- A library is never used only while its first notebook has nothing
  typed in it: a first note typed there counts as use, so choosing the
  shared folder asks instead of replacing it. An answer of **Add This
  Mac's Notes to It** is always carried out as adding.
- "Never used" is checked again at the last moment before this Mac's
  notes are replaced. **Stop Using This Folder** ends a round under way.
  A failed answer leaves the question waiting and says so.
- Closing the sheet while a choice is looked into forgets a question that
  comes of it, as Cancel does. The question always has **Done**, so it
  can be put away while an answer runs, and the answer goes on.
- A trial run uses only the folder `HERACLES_LIBRARY_FOLDER` names,
  applies the choosing table to it at launch, and can choose no other.
- A change a service's conflict copy brought in makes this Mac write the
  folder's file again. A change that does not travel, such as the GitHub
  board refreshing, does not: the file is written only when the folder
  is owed something or holds no file. Stray files an answer joined go
  to the Trash only once the folder's file holds them.
- iCloud's hidden versions are marked resolved only when every one of
  them was joined. Otherwise none is. Only the versions joined are
  marked: one delivered after the round looked waits for the next.
- After a restore into the same file, which only the join notices, where
  a Mac cannot tell its own older text from a newer one, it keeps both.
- The time a note was made becomes the earlier of the two Macs'.
- A copy of a task takes its list from the version that lost, and its
  column from its original's place.

**Not tried:**

- A real OneDrive or iCloud Drive folder: how late files arrive, what a
  conflict copy is named, files taken off the disk to save room, being
  offline. The design does not depend on any of it, and none of it is
  tried.
- A second physical Mac. Two Macs are two libraries, or two copies of
  the app, on one machine.
- Sleep and wake, with the lid. The round's start on them is wired and
  not tried.
- Migration Assistant, and a restore from a real backup. Both are tried
  only as the core's tests make them.
- iCloud's hidden versions, other than through a stand-in.
- A folder that disappears in the middle of a round. That a round then
  leaves nothing half-written and never makes the folder again is
  covered by reading the code, not by a test: there is no hook to take
  the folder away at the right moment.
- Two Macs on one disk both writing to an empty folder at once. The file
  is placed by a link that refuses a file already there, and that
  refusal is tested, but not the race itself.
- Random orders of exchange between three Macs, other than the
  reviewers' scratch checks (above).
- The steps for going back to a safety copy by hand (below). They were
  written and not tried.
- A hard link made in a real OneDrive or iCloud Drive folder, which is
  how the library file is put where none was expected, refusing one
  that is already there.

**Known limits:**

- A page added on one Mac to a notebook the other Mac archived stays
  inside that archived notebook, and the sidebar does not show what an
  archived notebook holds until it is un-archived. Nothing empties an
  archive, so nothing is lost.
- Outside a join, Empty Trash and a new note with no place chosen can
  still use an archived notebook as their home.
- The library file is written and uploaded whole after each pause in
  typing. For 2,000 pages of about 2 KB it is about 17.8 MB, and the
  search index is about 7 MB of that. Leaving the index out of the file
  was not done.
- A PDF can be lost if one Mac deletes its note for good in the minutes
  before the file has reached a second Mac that still keeps a note using
  it (a copy, or an edit the first Mac had not seen). The first Mac
  removes the folder's only copy.
- A picture or PDF that a service truncates for good is not put right by
  a Mac that holds the whole file. The other Macs wait for it.
- A picture or PDF that arrives inside an existing two-letter subfolder
  of `images/` or `files/` is noticed within a minute, not at once.
- A page deleted or put in the Trash on one Mac can come back if the
  other Mac added or reordered pages in the same notebook before the two
  had synced. Nothing is lost, and deleting it again settles it. It
  follows from the design's own rule that a delete holds only where the
  deleter had seen the page's latest place: the other Mac's join gave the
  page a place the deleter had not seen. A join now moves as few pages as
  it can, which makes this rarer. Ending it would take a count that tells
  a join's move from a person's, a change to the rules too late to prove.
- A PDF that arrives late opens at its first page.
- Two windows of one Mac and a version from the folder: if a second
  window opened after the version arrived saves first, the first
  window's older save then makes no copy. The later save of this Mac
  wins, as between two windows before.
- A restore that writes over the same file in place, or rolls a whole
  disk back, is noticed only when the folder's file shows it. There,
  where both the restored Mac, before the restore, and another Mac
  changed the same page, the Mac cannot tell which is newer, and a spare
  copy of an old version may be kept. On Windows that is the only check.
- A folder moved to the Trash is treated as one that cannot be reached.
- Subtasks that two Macs moved under each other, in a list with no
  column, are left as they are.
- Two copies on one disk writing the folder's file at the same moment
  can replace each other's file for a moment. The Mac whose file was
  lost still holds its changes and writes them again at once.
- Times of making and of last change can differ between Macs until the
  next real change: they never make a Mac write its file by themselves.
- With three Macs, the Mac named in a kept-twice copy's title can depend
  on the order of the joins. All Macs end with the same title.
- While the folder cannot be reached, its coming back is noticed within
  a minute, or when the app or the Mac comes back.
- A file another Mac writes within a second of this Mac's own write can
  wait for the next minute's tick.
- Each **Use That Library** that fails after its copy was made leaves a
  set-aside copy, which is never removed.
- When a page, whiteboard or mind map is left, a save that fails at that
  moment is dropped without a word. This is older than the library
  folder.
- If this Mac's own stored text of a page cannot be read, every join in
  which that page was also changed on another Mac fails.
- A kept-twice copy that putting things right moves out of the Trash, or
  out of a loop of notes, counts as moved by this Mac, so a delete of it
  made on another Mac may not hold.

**Trying it by hand.** Start the second Mac's data empty, and point it at
the folder: a library never used takes the folder's without a question.
Type nothing into it before it is pointed there: a first note typed in
its notebook counts as use, and Heracles will ask. Never copy the data
folder to make the second Mac (a copy now takes a fresh identity anyway,
but there is no need). Try it first on throwaway notes, with a trial
data folder and a trial library folder on each Mac (`HERACLES_DATA_DIR`
and `HERACLES_LIBRARY_FOLDER`, as `BUILDING.md` shows), before the real
library. Day to day nothing should show: the line at the foot of the
sidebar appears only when something is wrong. A page changed on both
Macs before either saw the other's change shows as two notes, one titled
`… (from <Mac's name>)`. A page deleted on one Mac may come back, as
above; delete it again.

**Going back to a safety copy, by hand.** A mistake in the joining would
be carried to every Mac, so a copy of the library is kept before the
first change taken in each day. Going back to one is not a feature. These
steps were written from the design and the code, and have not been
tried.

1. On the Mac that is to go back, open **File ▸ Library Location…** and
   choose **Stop Using This Folder**. If this is skipped, Heracles will
   find a different library in the folder at its next launch and ask
   about it: answer **Cancel**, which stops using the folder.
2. Quit Heracles.
3. Open `~/Library/Application Support/Heracles/backups/`. Each copy is a
   database, `before-folder-YYYY-MM-DD.db`, and beside it a folder of the
   same name holding `files/` and `images/`. Pick the day to go back to.
   A file ending in `.incomplete` is a damaged copy set aside: do not
   pick it.
4. In `~/Library/Application Support/Heracles/`, move `heracles.db`,
   `heracles.db-wal` and `heracles.db-shm` somewhere outside the folder.
   Keep them until all is well. A log left beside the copy would be
   read into it.
5. Copy the chosen `before-folder-YYYY-MM-DD.db` into
   `~/Library/Application Support/Heracles/` and rename the copy
   `heracles.db`.
6. Put back its pictures and PDFs too: copy what is inside the folder
   beside it, `files/` and `images/`, into the data folder's own `files/`
   and `images/`, skipping any file that is already there (a file's name
   is its content, so one already there is the same).
7. Give the library a new id, so that no Mac joins it as the library it
   was: in Terminal, in that folder, run
   `sqlite3 heracles.db "DELETE FROM folder_meta WHERE key IN ('library', 'former')"`.
8. Open Heracles. The library is as it was that day, on this Mac only.
   Being a new file, it takes a fresh working copy identity before it
   counts anything.
9. To share it again, choose a new, empty folder in **File ▸ Library
   Location…**. On each other Mac, choose that folder too: each is asked,
   and the answer is **Use That Library**. Its own library is set aside
   in `backups/set-aside-YYYY-MM-DD-HHMMSS.db`, with its pictures and PDFs
   beside it.

A `set-aside-…` copy is never removed by Heracles. The five newest
`before-folder-…` copies are kept, and an older one is removed with its
folder.

## Choices

Each is easy to change now and harder later.

- **A cell of a table holds text only**, and a table has no merged cells.
  The stored shape is ProseMirror's table, so a cell that held more could
  be read by a later version, and this one would keep it as a block it
  does not know.
- **A page takes 10,000 cells of tables, and 1 MB of text in them.** Each
  is one number in the core. Raising the first wants the editor's writing
  of a note made quicker first.
- **A file that is imported is not kept, except a PDF.** A PDF is kept
  whole and shown as it is. The store it is kept in would hold any file,
  and attachments are meant to build on it.
- **A page made of a PDF's text holds 200 of its pages and 1 MB of
  text.** Each is one number in the core (`formats/pdf.rs`).

- **Minimum macOS is 14.** Set in `macos/Package.swift` and
  `macos/build-core.sh`.
- **No App Sandbox.**
- **The bundle id is `com.heracles.notes.native`.** The original app used
  `com.heracles.notes`, so the two never shared preferences. Every installed
  copy's settings and its updates hang on this id, so it stays.
- **The library lives in `~/Library/Application Support/Heracles/`** as
  `heracles.db`, with images in `images/` and import backups in `backups/`.
  The original app kept its library in the same folder as
  `heracles.sqlite`, which is where the importer looks.
- **SwiftPM builds the app**, and scripts assemble and sign the bundle.
  There is no Xcode project.
- **The release is a plain disk image**, with a zip of the same app beside
  it. The image has no background picture or arranged icons.
- **Export writes the note's content, not its title.** The file name carries
  the title, as it does on import, so an export imports back as it was.
- **A new note goes inside the open note.**
- **Archive does not cascade.** Archiving a page hides the pages under it
  without archiving them, and they come back with it. Whether it should
  cascade, as trash does, is undecided.
- **A task's window is asked for through the model** (`AppModel.taskToShow`),
  and whichever window on the library sees the request first opens it. That
  is the one way in, for a card and for the window check alike.
- **The windows on the library are a named group** (`main`), so that the
  menu can open another. They had no name through 0.4.0, and the system
  keeps a window's place and its panes under the group's name: the first
  start of a later version may open one window with no tabs. No note is
  affected.
- **The update feed is a file on each GitHub release.**
  `releases/latest/download/appcast.xml` always
  serves the newest release's copy, so there is no server and no second
  set of credentials. The address is built into every copy from 0.4.0 on.
- **Heracles has an update key of its own**, in the login keychain of the
  Mac that makes releases. It is not the key the owner's other app uses.
- **Release notes in the feed are Markdown.** Sparkle draws those in a text
  view and HTML in a web view, and the app is to have no web view.
- **The app is no longer a single executable.** Sparkle's framework and its
  two helper programs are in the bundle. Its two XPC services, which are
  for sandboxed apps, are left out. Nothing has an entitlement.
- **The GitHub board signs in with a code typed at github.com.** GitHub's
  own advice on that is split, and the design records both sides and why
  the owner chose it. It needs no secret, so the app and the repository
  hold none. Moving to a sign-in in the browser later would be an app
  update, not a new start for anyone.
- **A library opened by this version cannot be opened by an older one.**
  The board brought the library's second schema, and an older build
  refuses a schema it does not know. Nothing that was in the library is
  altered by it.

## The GitHub board

Built from `docs/superpowers/specs/2026-11-27-github-issues-board-design.md`,
which the owner approved on 2026-11-27. The design says what it does. This
says how it is built, and where it stops short.

- **The core holds the rules, and the app does the talking.** The core
  (`core/src/github/`, `core/src/store/github.rs`) says which column an
  issue's card belongs in, builds each request, and applies each answer in
  one write. A request carries a note of what it is for, so an answer can
  be applied with nothing else remembered. The app sends requests and
  brings answers back, and decides nothing about issues.
- **The library got its second schema**, which adds five tables and alters
  none. The board is a to-do list underneath, marked as the GitHub board
  and reported as a kind of its own, so its cards are ordinary tasks. The
  calls a to-do board uses refuse what would break a card's tie to its
  issue.
- **A look does not count pages.** Each full page is followed by asking
  again from the newest change it held, so an issue that changes while a
  look is under way cannot slip between two pages.
- **The app's side** (`macos/Sources/HeraclesApp/GitHub/`): the decision of
  whether a run may connect, the sign-in by typed code, a client that
  keeps the sign-in good and keeps GitHub's manners (one request at a
  time, a second between changes, waiting when told), the model the views
  read, and the views.
- **Registered on GitHub** as Heracles Notes
  (`https://github.com/apps/heracles-notes`), with read and write access
  to issues and nothing else. Its Client ID is in `macos/github-config.sh`.
  It has no client secret.

Where it stops short of the design:

- **An issue that has gone from GitHub is noticed only when it is
  touched**: when a change to it, or a listing of its comments, is
  answered "not found". Heracles then asks for the issue, and for its
  repository, before it marks the card. There is no sweep for issues that
  went quietly, so such a card stays, looking open, until it is touched.
- **The repository an issue is filed in, with all showing, is chosen in a
  menu under each column's field.** The design had the field ask.
- **One request per repository at each look.** Whether one request across
  all repositories could stand in for them was left to try with the real
  thing, and has not been tried.
- **A change GitHub refuses is said in an alert on a window on the
  library**, as every failed action is, also when it was made in a card's
  own window.

## The Windows app

Heracles for Windows is a repository of its own
([Heracles-Windows](https://github.com/tacticalbadger/Heracles-Windows)):
a C# interface over this same core, built with this app as its reference.
On 2026-11-27 its version 0.3.1 was read against this app, and what it had
that this one lacked was brought across:

- renaming a board's columns and moving them left and right;
- a task in a window of its own, in place of a sheet, and a subtask made a
  card becoming the task its window starts from;
- a New Window command, and Divider in the Format menu;
- a reminder following its task's new name;
- an import naming each file it could not read;
- Return in a title moving into the note, and a menu on search results;
- no reminders handed to the system by a run on a trial library;
- the core's reading of `file://` picture addresses.

Left as they are, on purpose:

- **The Windows app has no GitHub board.** Its copy of the core has not
  taken the board's rules or the library's second schema, so the two cores
  are no longer alike. The rules were put in the core so that it can
  follow.
- **The Windows app has no whiteboards.** The core's half is one table,
  one kind and the library's fourth schema. A board is its document,
  which that app's core already keeps whole, so what it needs is a
  canvas of its own. Until then a board is a note it cannot open.
- **The Windows app has no mind maps.** The core's
  half is the table, the kind, the map as a document, the two
  conversions to and from a page, the three readers and the library's
  fifth schema. To show and edit a map that app needs a canvas of its
  own. Until then a map is a note it cannot open, in a library it cannot
  open.
- **The Windows app has no PDFs.** The core's half, the file store and
  the library's third schema, depends on nothing of this app. To show
  PDFs the Windows app needs a reader of its own for the text and a view
  of its own for the pages. Until it takes the core, it cannot open a
  library this app has opened, which has been so since the GitHub board.
- **The two cores differ in one other place.** Across the binding, the Windows
  app's task patch is a flat record (a value and a `clear_…` flag for each
  field that can be emptied), because C# has no optional of an optional.
  Swift has, so this core keeps the nested one. `core/uniffi.toml` there is
  read only by the C# generator. Everything else in `core/` is the same,
  file for file.
- **The Windows app's core has no list of emoji yet.** Since 2026-12-11
  this one has, in `core/src/emoji/` with its test in
  `core/tests/emoji.rs`. Nothing in them depends on this app or on the
  library, so that repository can take them as they are, with the two
  lines in `core/src/lib.rs` that name them. The binding gains four
  functions and two records. Which emoji Windows can draw is for that app
  to find out: each one says which Emoji version it came in with.
- **The Windows app's core has no tables and none of the readers yet.**
  Since 0.6.0 this one has: `core/src/doc/table.rs`,
  the changes to `html.rs`, `markdown.rs` and `mod.rs` beside it,
  `core/src/formats/`, and `import_file` in `core/src/transfer.rs`, with
  their tests in `core/tests/` and `core/tests/support/office.rs`.
  Nothing in them depends on this app, and `miniz_oxide` and `roxmltree`
  are plain Rust. The binding gains one function, `import_extensions`.
  Until that app's editor knows tables it keeps one as a block it does
  not know, and an import there would make pages it cannot yet show.
- **The Windows app's core does not fold the log in yet.** Since
  2026-12-13 this one does: `checkpoint` in `core/src/store/mod.rs`,
  with its tests in `core/tests/database_file.rs`. Nothing in it depends
  on this app, and the binding gains that one function, for an app to
  call as it closes. Whether that app's library sits in its log the same
  way has not been looked at.
- **The Windows app's core has no underline yet.** Since 2026-12-01 this
  core reads and writes the mark, in `core/src/doc/html.rs` and
  `core/src/doc/markdown.rs`. Nothing in the change depends on this app,
  so that repository can take the two files as they are. Until its editor
  knows the mark it keeps one as a mark it does not know.
- A task's window comes back when the app starts again, if it was open.
  On Windows it does not.
- A card, a tab or a pane being dragged is carried as text here. Let go
  over a text field that is being typed in, it types its own name into the
  field. For a tab or a pane that is now only a field outside its window's
  panes, the search field or one in another window: the panes themselves
  are covered while one is dragged. The Windows app carries them under a
  name of their own.

What this app has and the Windows app does not is recorded in that
repository's notes.

## Not built yet

- On the GitHub board: looking for issues that have gone from GitHub
  without being touched, columns of one's own, pull requests, assignees,
  milestones, Projects, drawn Markdown, and a second account.
- Syntax coloring in code blocks. They are plain monospaced text with a
  language menu.
- Find within a note. Search finds notes, not places in them.
- Selecting text across blocks, and dragging out a rectangle to select
  blocks.
- Resizing an image. It is shown at its own size, or as wide as the text.
- In the sidebar: sort modes for a section, an order of one's own for
  Favorites, dragging a note onto Trash, Archive or Favorites, dragging
  more than one note at a time, dragging a note out of the sidebar into a
  pane or a note, and undo for a move.
- With panes: dragging a pane or a tab to another window, moving a pane
  from the keyboard, dragging a note from the sidebar into a pane, and
  undo for a move.
- Moving a subtask under a different task. A subtask can be promoted to a
  card.
- With emoji: names and words in any language but English, an emoji typed
  by its name between colons, a place for emoji in the slash menu, and an
  emoji for a board's card or a sidebar row other than a note's own icon.
- HTML export.
- In a table: merged cells, a selection of some of its cells, anything in
  a cell but text, sorting, dragging a row or a column to move it, a
  height for a row, and plain tab-separated text pasted as a table (a
  spreadsheet's paste arrives as a table because it carries HTML).
- Of files: `.doc` and `.xls`, `.odt`, `.ods`, `.rtf`, Numbers and Pages
  files, a file with a password, and writing Word, Excel or CSV. Fractions
  and conditions in Excel's number formats show the plain number.
- With PDFs: writing on one (highlights, notes, filling a form,
  signing), reading the words of a scanned page, opening a PDF at the
  place a search found, printing, the place in a PDF kept between runs,
  a word broken across two lines being found whole, a sign that a PDF
  had more text than is kept, and files of other kinds kept whole.
- Deleting pictures that no note uses any longer. The core can
  (`collect_unused_images`) and the app has never asked it to.
- On a whiteboard: working on one with someone else or from another
  device, text inside a shape and shapes beyond three, arrows that bend
  and words on an arrow, heads remembered for the next arrow made, the
  canvas scrolling when a thing is dragged to its edge, a picture as a thing of its own, turning
  things round, sizing several at once, commands to line things up or
  space them out, an eraser, templates, frames, a small map of the
  whole, locking a thing in place, showing a board as slides, opening a
  board from a search at the card the words are on, the handle beside a
  block in a card, the place on a board kept between runs, and cards
  out of view going without an editor so that a big board opens
  quickly.
- VoiceOver for a mind map. The canvas draws every topic itself and
  tells VoiceOver nothing of them: no topic can be heard, reached or
  acted on with it. The outline, which is the same map as rows, is the
  natural place to start.
- On a mind map, each of them something XMind has: showing a map as
  slides, and a mode that hides everything but the map; the matrix, the
  table of a tree, the brace map, a timeline that runs down and an org
  chart that grows upward; equations, audio notes and files attached to
  a topic; writing `.xmind` or FreeMind files; a place of one's own for
  an attached topic, a width of one's own for a topic, a size of one's
  own for a picture, and a relationship bent by hand; a font, a shape or
  a line style for one topic, and a look of one's own making; numbering,
  dates and people on a task, progress worked out from the topics under
  one, and comments; more than one map in a note; showing only the
  topics with a marker or a label; a link that opens a map at one topic,
  and opening a map from a search at the topic the words are on;
  printing, and working on a map with someone else.

Further off, from the app's first goals: sync between Macs, a calendar
integration, notifications to chat, and a command palette for actions as
well as for opening notes.

## Not verified

On 2026-12-11 the owner wrote, of the app as 0.5.3 had it, "all features
are actually great", and sent two pictures of it in use: the icon panel
open over a note's title, and the menu a right-click brings up on text
they had typed and underlined. So the app has been used by hand, by its
owner. Which of the items below that covers was not said, and each is left
as it was written.

- **Mind maps were checked by tests, by pictures and in the running app,
  and not by hand. Nothing here was done with a real mouse or
  trackpad.** The core's half has 98 tests: the kind
  in the store, the map as a document and the two conversions, and the
  three readers and OPML written. The app's half has 470: the map as a
  value and every edit, the layout in every shape, the geometry, and the
  canvas, its keys, its typing, its menus, its note sheet, the clipboard
  and drops, the outline and Find, the coordinator with two and three
  views of one map, the menus and export, and the size measured. Every
  pointer test puts events to the
  views, in a window nobody sees: a press, a drag and a letting go put to
  the controller as places on the map, and one test that puts real mouse
  events to the canvas. `--self-test` in the built app makes a map,
  types a centre and two topics with Tab and Return through the real text
  view, ticks a checkbox with a click, and checks the save, search, the
  name, Undo and the PDF (54 checks in all, with everything else it checks). `macos/window-check.sh`
  (144 checks in all) reads the File, Edit and Mind Map menus off the real menu
  bar, makes a map through the window's own workspace, sees it open with
  its centre in the middle at true size and the caret in it, types in
  it, sees it saved, found and named, and goes to the outline and back.
  The menu bar's keys with a map in front are read from the rule the
  menus follow, not off the menu bar: see [Mind maps](#mind-maps).
  `--snapshot` drew fifteen pictures of a map, and all were looked at.
  What they showed and was left: a boundary's title longer than the
  boundary cut short; in an org chart, lines crossing a boundary's
  title; in Tree to the Right, Tree to the Left and the timeline, a
  relationship that crosses a topic or two because every way it could
  take crosses something, drawn over them; a floating topic lying over
  the map in Tree to the Right; and in Ink, pictures and emoji in colour.
  Never done: a click,
  drag, double-click, right-click or Option-drag with a real mouse; a
  pinch, or Command with a real scroll wheel; Space held to pan; whether
  a drag feels right and the place a branch will land is easy to read;
  a note dragged out of the real sidebar, or a picture out of the Finder,
  onto a map; the bar's buttons and the menus' items pressed, or seen
  enabled; an input method composing in a title, by hand, or in two
  windows at once; right-to-left text, which was not looked at; an
  exported PDF, picture or
  OPML file opened in another app; macOS 14 or 15; an Intel Mac; a map
  bigger than the one measured. No file written by XMind's own app later
  than the three tried by hand (from 2018, 2019 and 2026, public samples
  fetched on 2026-12-18 and not kept) was read, no file written by
  FreeMind itself was tried, and the OPML and Freeplane readers were
  tried on three files each. Whether it is more intuitive than XMind is
  the owner's to say. The tests and the pictures were run on a build for
  this Mac's processor only.
- **The whiteboard was checked by tests, by pictures and in the running
  app, and not by hand. Nobody has drawn on one with a mouse.** The
  core's half has 8 tests of its own and the schema's. The app's half
  has 172. The board as a value is tested with no view: reading and
  writing, every edit, arrows through a move, a copy and a delete,
  snapping, the history. The canvas's tests drive the real views in a
  window nobody sees: a press, a drag and a letting go put to the
  controller as places on the board, one test that puts real mouse
  events to the canvas to see that a place on the screen becomes the
  right place on the board, keys put to the canvas, and typing put to a
  card's real editor at three zooms. `--self-test` in the built app
  makes a board, makes a card with the tool, types in it, sees the
  board saved and found by search, moves the card and undoes the move,
  and exports a PDF whose text holds what was typed (46 checks in all).
  `macos/window-check.sh` (125 checks) reads the Whiteboard menu and
  View's zooms off the real menu bar, makes a board through the
  window's own workspace, sees it open with its origin in the middle,
  makes and types in a card, duplicates it, and puts a note to the
  canvas as a drop. `--snapshot` drew a board in the light, in the dark
  with a card being typed in, and at twice its size (`whiteboard`,
  `whiteboard-dark`, `whiteboard-zoomed`), and all three were looked
  at. Never done: a real click, drag or double-click on a board; a
  pinch, or Command with a real scroll wheel; Space held to pan; the
  pen under a real pointer, and whether its line is pleasant; a click
  landing in the right letter of a card magnified or shrunk; an input
  method composing in a card at any zoom but true size; a note dragged
  out of the real sidebar, or a picture out of the Finder, onto a
  board; a screenshot pasted onto a board from the system's clipboard;
  the bar's buttons and the menu's items pressed, or seen enabled; the
  slash menu seen above a card near the window's edge; a board in two
  windows side by side, by hand; an exported PDF or picture opened in
  Preview; VoiceOver on a board, which was given no thought beyond
  what the views have by default; macOS 14 or 15; an Intel Mac; and a
  board bigger than the one measured; the pointer over a card that is
  not being typed in; the slash menu when the canvas is scrolled under
  it; Tab from the canvas; a window closed by its red button a moment
  after a change; and Split Right on a board, by hand. Whether it rivals xTiles is the
  owner's to say: xTiles has templates, sharing and working together, a
  phone and a web app, and views of a page as a table or a timeline,
  and this has none of them. The tests and the pictures were run on a build for this Mac's
  processor only. The self-test and the window check were run again on
  the notarized build of 0.6.0, and passed.
- **PDFs were checked by tests, by pictures and in the running app, and
  not by hand, and no PDF but ones drawn here has been read.** The core's
  half has 54 tests: the file store, the text as a document, the pages
  made of it, deleting, and a library of each earlier schema coming
  forward. It reads no PDF, so its files are a PDF's first bytes. The
  app's half has 50, which read and show PDFs the app draws itself with
  Core Graphics: three pages of plain text, one with a password, one
  that forbids copying. The pane's tests drive the real `PDFView` in a
  window nobody sees: a page typed in, zoom, find forwards, backwards and
  round, a locked PDF and its unlocking, a file that is gone, which links
  are opened. `--self-test` in the built app imports a PDF, finds it by a
  word, shows it, finds a word in it, makes a page of its text, exports
  it and deletes it (40 checks in all, with the screenshot). `macos/window-check.sh` (106
  checks) imports one through the window's own workspace, sees it open
  in a pane with its three pages, finds a word, makes a page, and puts a
  PDF to the sidebar as a drop. `--snapshot` drew a PDF note in light and
  in dark (`pdf`, `pdf-dark`), and both were looked at: the pages in
  those pictures are what the PDF view draws when asked to print, laid
  over where it sits, because a picture of a window off the screen
  leaves PDFKit's tiles blank. Never done: a real PDF of any kind (a
  scan, a form, a paper in two columns, one from a printer, one of a
  thousand pages or of a hundred megabytes); scrolling, zooming with a
  pinch and selecting text under a pointer, which are PDFKit's and were
  taken as working; typing a password into the view's own request, where
  the tests unlock the document by the call; a click on a link in a PDF,
  where the tests call what the click calls; the Find field taking the
  keyboard on Command-F; the three menu items seen enabled; the spinner
  at the foot of the sidebar seen during a slow import; a PDF dragged
  out of the Finder; VoiceOver in the pane; macOS 14 or 15; an Intel
  Mac; and a published version refusing a library this build has opened,
  where the refusal is tested in this build's core and not by running
  0.5.4. A form in a PDF can be typed in, in the view, and what is typed
  is not kept: nothing stops it. The tests and the pictures were run on a build for this Mac's
  processor only. The self-test and the window check were run again on
  the notarized build of 0.6.0, and passed.
- **Tables and the new imports were checked by tests, by pictures and in
  the running app, and not by hand, and no real Word or Excel file has
  been read.** The readers are tested against files the tests make
  themselves, to the formats' specifications (159 tests: the zip
  container 12, CSV 18, number formats 17, Excel 26, Word 32, tables in
  HTML and Markdown and the import itself the rest). What Word, Pages,
  Google Docs, LibreOffice, Excel and Numbers each really write differs
  in ways a specification does not say, and none of them has been tried.
  The owner's own files were not read to test with. In the editor the
  model's rules were written test first, and the view's tests drive the
  real text view in a window nobody sees: typing in a cell, Tab, Return,
  the arrows, undo with the caret in a cell that goes, a table inside a
  column, a toggle, a callout and a list item, the menus, the two buttons
  by `performClick`, a column's edge by the call a drag makes.
  `--self-test` in the built app imports a CSV file, types in a cell and
  finds the word by search. `macos/window-check.sh` reads Format ▸ Table off the real menu bar, imports a CSV file
  through the window's own workspace, sees the window learn that the
  caret is in a table, types in a cell, adds a row, and puts a file to
  the sidebar as a drop. `--snapshot` drew a table in light with the
  caret in a cell and in dark selected whole (`table`, `table-dark`), and
  both were looked at. Never done: a click in a cell with a mouse, which
  the grid hands on to the text view by a call no test makes; a
  right-click on a cell that is not being typed in; dragging a column's
  edge; the two buttons appearing under a real pointer; a trackpad
  scrolling a wide table sideways and the page up and down through it;
  an input method composing in a cell; a file dragged out of the Finder;
  VoiceOver on a table; a table on macOS 14 or 15; an Intel Mac; and the
  speed of a page at the limit anywhere but on this Mac. The tests and the pictures were run on a build for this Mac's
  processor only. The self-test and the window check were run again on
  the notarized build of 0.6.0, and passed.
- **The panel of emoji was checked by tests, by pictures and in the
  running app, and not by hand.** The core's list is counted against what
  Unicode's file says it holds, and every skin tone is checked to have
  found its emoji (18 tests, which caught the keycap that begins with a
  hash being read as a comment). What the Mac draws was measured for all
  3,963 on macOS 27.0.1, and against sequences made up to be wrong. The
  panel's tests put real mouse and key events to its views in a window
  nobody sees: a click on a picture, a click that ends elsewhere, the menu
  of tones on a picture, Return in the field, the arrow keys into the
  pictures and back. The right-click is an event of the tests' own put to
  the text view, which does what it does for a real one: it selects the
  word, and with the rule for where an emoji goes taken out, the tests
  fail. `macos/window-check.sh` did the same in the built app, where the
  panel is a real popover: Insert Emoji…, a word typed, a click on the
  first found, the emoji in the note where the click was and saved, then
  the panel for the note's icon, which set it. `--snapshot` drew the panel
  in light and in dark (`emoji-panel`, `emoji-search`). Never done: a
  right-click with a mouse; Control-click, which is noted the same way and
  was not put to a test; scrolling the pictures with a trackpad, and how
  smooth that is; whether the field has the keyboard when the panel opens
  under a real pointer, and what Escape does there; the arrow keys
  crossing from one group to the next; VoiceOver; the panel on macOS 14 or
  15, whose emoji fonts are older and should show fewer; and the button by
  a note's title itself, which the window check goes around.
- **The GitHub board has been used by nobody, and has sent GitHub one
  request.** Everything about it was checked against answers written for
  the tests, shaped as GitHub's documentation of 2026-11-27 describes
  them, and against a stand-in in `--snapshot`. On 2026-11-28 the app's
  own request for a sign-in code was sent once over the real network, from
  a test written for the purpose and deleted, and GitHub issued a code,
  which was left to lapse. No sign-in has been made, and no issue has been
  read or changed. Checked without GitHub: the core's rules (123
  tests that failed first), the sign-in, the client and the model against a
  network, a clock and a keychain that are not the real ones (97 tests),
  the board, the connecting panel and a card's window as `--snapshot` draws
  them, in light and dark, and in `macos/window-check.sh` that the board
  opens in a window and asks GitHub nothing. Run once, for that one
  request: the real network transport. Never run at all: the keychain
  store, which no test touches by design. Not known until it is tried: what GitHub answers when a person
  who may not set a status asks for one; whether a closed issue's reason
  can be changed in one request where a repository has no statuses;
  whether GitHub will let the registered app be installed while it has no
  private key; and whether a later version of the app reads the keychain
  item of the one before it without macOS asking. The window check finds
  File ▸ GitHub Issues and opens the board through the model: it does not
  choose the menu item. A column of a thousand cards, which the design asks
  to scroll and drag well, has not been tried. Nor has anyone dragged a
  card, typed a code, or used the board by hand.
- **Versions before 0.4.0 are no longer published.** Their release pages
  and downloads were deleted on 2026-11-24, because those builds held file
  paths from the Mac they were made on, and a published release here
  cannot have its files replaced. Their tags are still in git, and
  `CHANGELOG.md` still says what each one changed.
- 0.4.0, 0.5.0, 0.5.2, 0.5.3, 0.5.4 and 0.6.0 are notarized: Apple
  accepted the app and the disk image of each, both tickets are stapled, and Gatekeeper passes
  the image and the app. For 0.4.0 that was checked from a script, on a
  copy of the image marked the way macOS marks a download, with the app
  copied out of it. From 0.5.0 on it was checked by `macos/release.sh` and
  `macos/publish.sh`, on the image as built and on the app unpacked from
  the zip. Nobody has yet opened an image by hand and dragged the app
  across.
- **0.5.2 and 0.5.3 were each built on a Mac that had not built that tree
  before.** The work since the version before came to it from GitHub.
  Before each release build, on that Mac and on the commit that was
  published: `cargo test`, `swift test` and
  `macos/test-release-scripts.sh`, all passing (327 and 451 tests for
  0.5.2, 327 and 503 for 0.5.3). On each notarized build: its self-test,
  the update rehearsal, and `macos/window-check.sh`, which passed its 36
  checks for 0.5.2, the drops in the sidebar among them, and its 56 for
  0.5.3, with a pane and a tab dragged among the panes. Nothing was tried
  by hand for either release.
- **0.5.4 was built on the Mac it was written on**, on the commit that was
  published. Before the release build: `cargo test` (345), `swift test`
  (556) and `macos/test-release-scripts.sh`, all passing. On the notarized
  build: its self-test, the update rehearsal, and `macos/window-check.sh`,
  which passed its 76 checks, the right-click on text and both panels of
  emoji among them. No executable in it holds a path from that Mac.
  Nothing was tried by hand for the release.
- **0.6.0 was built on the Mac it was written on**, on the commit that was
  published. Before the release build: `cargo test` (567), `swift test`
  (950) and `macos/test-release-scripts.sh`, all passing. On the notarized
  build: its self-test (46 checks), the update rehearsal, and
  `macos/window-check.sh`, which passed its 125 checks, a table, a PDF
  and a whiteboard among them. No executable in it holds a path from that
  Mac. Nothing was tried by hand for the release, and it is the first
  release whose every new feature has been used by nobody: no table typed
  in, no Word, Excel or PDF file of anyone's read, no whiteboard drawn
  on. It also moves the library's format forward twice, so a person who
  opens their library with it cannot go back to 0.5.4 with that library.
  That 0.5.4 refuses such a library was read in its source and tested in
  this version's core, and not seen by running 0.5.4.
- The importer has only been run on databases built by its tests. No real
  library from the original app was on the machine it was written on. Try
  it first with `HERACLES_DATA_DIR` pointing at a copy.
- **What came across from the Windows app was checked by tests and by
  `macos/window-check.sh`, and not by hand.** The rules have tests that
  failed first: moving and renaming a column, which card a drop moves,
  which reminders are scheduled again, which task a window shows, what an
  import says. The window check ran in the built app: the two menu items
  are there, New Window opens a window, a task's window opens once for each
  task, follows the task's name, and closes with the task or its list; with
  the menu items and the window taken out again, the check failed in ten
  places. The board was looked at as drawn by `--snapshot`, in the dark
  style. Never done: typing a column's name in its field, choosing from its
  menu, pressing Return in a title, right-clicking a search result, ⌘W in a
  task's window, and quitting with a title or a task's field half typed,
  which is meant to keep it. Nor has a copy of 0.4.0 with windows open been
  replaced by this version to see what it starts with.
- **Nobody has dragged a pane or a tab.** Nothing that built it can move a
  mouse. What was checked instead: what the tree does with a drop, where
  a point in a pane leads, and the window's part, each on its own (the
  tests failed first); the view that takes a drop, in a window, by the
  calls AppKit makes during a drag; and in the built app, where
  `macos/window-check.sh` puts three notes side by side, one of them a
  board, puts the third across the bottom of the other two through the
  view over a pane, and finds the tree arranged so and the bottom pane as
  wide as the two over it. It finds the view in front of everything else
  at that point that would take a drag of text, the board's own columns
  included, and absent over a row of tabs. It puts a tab into another
  pane, has a pane refused beside itself, and sees that a drag ended only
  by the mouse button leaves nothing over the panes. `--snapshot` draws
  the arrangement and the tint (`panes-arranged`, `pane-drop`). Never
  done: picking up a tab or a grip with a mouse, so whether SwiftUI tells
  the app a drag began, which everything after depends on; a tab let go
  on a row of tabs, which SwiftUI takes and nothing here could put a drag
  to (a stand-in for a drag crashed SwiftUI's own drop); the tint
  following the pointer; the picture that follows the pointer; a drag
  let go outside the window; and a drag begun in one window and let go in
  another, which should do nothing.
- **Nobody has dragged anything in the sidebar.** Nothing that built it can
  move a mouse. What was checked instead: the rules of where a note lands,
  on their own (the tests failed first); the outline view itself, on a
  real library, by making the three calls AppKit makes during a drag, with
  a pasteboard of the test's own; and in the built app, where
  `macos/window-check.sh` puts the same calls to the running window's
  sidebar and finds the note moved in the library and in the rows, the
  section opened to show it, a drop of a section into itself refused, and
  a chosen row's note opened in that window. The window was drawn before
  and after and the two sidebars laid side by side, and drawn again with
  the tree open and with a search typed (`sidebar-open`, `search`). Never
  done: picking a row up with a mouse, and so seeing whether a notebook's
  heading can be picked up at all (AppKit says its row may be dragged, and
  the headings of other apps' sidebars are not); the line that shows a
  drop, and the row lit when a drop is on it; a row opening under a drag
  that waits; a right-click bringing up a row's menu; arrow keys moving
  through the list; typing in the search field, clicking into it, and
  whether a window that opens really leaves the keyboard out of it; the
  sidebar in the light style and in a window that has the keyboard, where
  its unselected rows were drawn brighter than the old list drew them; and
  VoiceOver, which the outline view should serve better than the list did
  and has not been heard.
- **Underline, toggle headings and the slash menu's scrolling were checked
  by tests and pictures, and not by hand.** The tests drive the real text
  views and the real menu in a window nobody sees: ⌘U as the text view
  hands it over, the menu's rows after the selection wraps to the last one
  and after the list is scrolled, a click on a row of a scrolled list, and
  the list coming back into range when a letter leaves fewer rows. The
  window check found Format ▸ Underline in the built app, and `--snapshot`
  drew the menu with a few rows and with all of them and its scroll bar
  (`editor-menu`, `editor-menu-all`). Never done: turning a wheel or a
  trackpad over the menu, pressing ⌘U or choosing Format ▸ Underline in
  the running app, and looking at an underlined link, which may look no
  different from any link. The rule that a link's own underline is not a
  mark was written from how browsers and Google Docs are known to mark up
  what they copy, and has not been tried with a real paste from either.
  The pictures were drawn on a Mac whose scroll bar setting is the system's
  own, Automatic. The menu was not looked at in the dark style, nor with
  that setting at When Scrolling.
- **Nobody has used the app by hand yet.** The windows were checked by
  drawing them offscreen (`--snapshot`), in light and dark, and the editor by
  tests that drive the real text views with keys and the clipboard, in
  `swift test` and in `--self-test` on the built app. What those cannot do is
  move a mouse. Built and never exercised: clicking and dragging in the
  editor (placing the caret, dragging a selection across blocks, the block
  handle, dragging a block to move it or make columns, column dividers,
  dropping picture files), the link and icon popovers, input methods for
  languages that compose characters, and the Edit menu's own Undo item, as
  opposed to ⌘Z. Outside the editor: dragging tabs, dividers and cards,
  reminders arriving, and the open and save panels.
- The icon was looked at as macOS 27 draws it in the dark style, at every
  size, and as Icon Composer renders the other styles. It has not been seen
  on macOS 14 or 15, where the system shows pictures that Xcode made from
  the same source.
- The editor's tests for the views were written after the views. The
  document model was written test first.
- **Updates were rehearsed, and one was taken from the published feed, but
  none yet from one published version to the next.** `update-rehearsal.sh`
  passed on a build signed ad hoc and on the notarized 0.4.0 build: an old
  copy replaced itself with a new one, an updated copy was offered nothing,
  a zip and a feed altered after signing were each refused for that reason,
  the same feed 21 days on got nothing downloaded, and a copy with a
  library of its own did not look. After 0.4.0 was published, the three
  files were downloaded back and matched the local ones byte for byte, and
  the address installed copies read served the feed that was built. Then a
  copy of the release build, relabelled 0.3.9 with a bundle identifier and
  a library of its own and the real update key in it, read the published
  feed, found 0.4.0, downloaded the published zip and verified it. Once it
  had quit, the copy on disk was file for file the app in the published
  zip, its signature valid, its ticket stapled. Only the old copy's version
  was made up. For 0.5.0 the rehearsal passed again on the notarized build.
  Before it published, `macos/publish.sh` found the draft's three files the
  size and SHA-256 of the local ones, as GitHub reports them. Afterwards
  the address installed copies read served the feed that was built, byte
  for byte, and the zip that feed names came down from GitHub with the
  SHA-256 of the local one. The disk image was not downloaded back. For
  0.5.2 the rehearsal passed on the notarized build, and the draft's three
  files matched the local ones before it was published. Afterwards the
  feed, from the address installed copies read, the zip and the disk image
  all came down from GitHub byte for byte the local ones. The published
  0.5.0 app, unpacked from its zip, names that address as its feed and has
  the bundle identifier of 0.5.2, and the key in it verifies the 0.5.2 zip
  as GitHub serves it. For 0.5.3 all of that was done again and held: the
  rehearsal on the notarized build, the draft's three files against the
  local ones, the three files as GitHub serves them, byte for byte, and
  the key, the feed address and the bundle identifier of the published
  0.5.2 app against the 0.5.3 zip. For 0.5.4 it was all done once more and
  held, against the published 0.5.3 app, and for 0.6.0 against the
  published 0.5.4 app. Not checked by anything here: an
  update from one published version to the next. One may have happened.
  The copy in Applications on the Mac that makes releases was 0.4.0 on
  2026-12-02 and was 0.5.3 on 2026-12-11. Whether it took that from the
  feed or was replaced by hand was not said, and nothing here saw it. The
  feed now offers 0.6.0 alone. The rehearsal reads the two menu
  items as the menu draws them (greyed out in a trial run, available and
  ticked otherwise), but nobody has clicked Check for Updates… or seen the
  update window. Also not checked: an update of a copy in a folder its user
  cannot write to; an update on an Intel Mac, or on macOS 14 or 15; and
  what happens to text typed in the moment before an update installs. The
  install quits the app through its ordinary quit, which waits for every
  editor to save, but the rehearsal stops its copies with a signal and so
  never takes that path. The way back from a lost update key has not been
  tried either.
