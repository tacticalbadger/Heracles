# PDFs, kept whole

The second of three pieces the owner asked for on 2026-12-12: "ability to
import and work with multiple formats in addition to markdown. html,
docx, pdf and xlsx and csv". The first, tables with Word, Excel and CSV,
is built (`2026-12-12-tables-and-files-design.md`). The third is the
whiteboard.

The owner was shown this piece in four lines and answered "proceed": a
PDF is kept whole in the library as a note of its own kind; it opens in a
pane as its real pages, in the system's own PDF view, with text that can
be selected and copied; search finds its text; and a command makes an
editable page from that text. So the approach is theirs, and the calls
below it are the designer's, for the owner to correct. They have said
more than once that they want things built and not walked through
questions first, so this was not put to them again before it was built.

## Why

A Word file or a sheet is worth more as a page: it can be edited. A PDF
is not. What a PDF is, is its layout: a form, a paper, a manual, an
invoice. Turned into a page of text it loses the thing it was kept for.
So a PDF is the one kind of file Heracles keeps as it is, beside the
notes about it, found by the same search.

## Goals

- A `.pdf` file is imported like any other file, from File ▸ Import… or
  by a drop on the sidebar, and becomes a note in the tree.
- The note shows the PDF itself: its pages as laid out, to scroll, zoom,
  select and copy from, and find a word in.
- Search finds a PDF by the words in it, as it finds a page.
- One command makes an ordinary page of the PDF's text, to edit.
- The file is in the library, so the library is still one folder to back
  up or move, and the PDF can be had back out exactly as it came in.
- Importing a large PDF does not hold the window still.
- The Windows app can take the core's half as it is.

## Not goals

- Writing on a PDF: highlights, notes, filling a form, signing.
- Reading the words of a scanned page. A PDF that is pictures of pages
  has no text to find, and is kept and shown all the same.
- Other files kept as they are. The store this adds would hold any file,
  and attachments, the last of the six pieces planned earlier, are meant
  to build on it. This piece shows PDFs only.
- Printing, and remembering between runs where in a PDF the reader was.
- Opening a PDF from a search at the place the words were found.

## What would make this a failure even if it works

- A PDF that cannot be got back out of the library as the file it was.
- A web view. The app has none, and gets none.
- A library that an older version opens and harms. An older version
  must refuse it, as it refuses the library the GitHub board changed.
- Search full of PDFs for every word, because something was written into
  their text that was not in them.
- A PDF made to do harm reaching the network or the disk when it is
  opened.
- The whole file read into memory to be copied in, so that a large one
  cannot be imported.
- A file of the library deleted that a note still shows.
- A page made from a PDF that is too big to type in.

## Approaches

**What a PDF is in the library.**

1. A page made from the PDF's text and pictures. What the owner chose
   against: the layout is the point.
2. **The file, kept, and a note that shows it.** **Chosen**, by the owner.
3. A link to the file where it lies on the disk. The library would no
   longer be the whole of itself: move the file, or the library to
   another Mac, and the note shows nothing.

**How the note is stored.**

1. A new kind in the `notes` table. Its `kind` column carries a `CHECK`
   that lists the kinds, and SQLite cannot change one: the table would be
   rebuilt, with the search index, the triggers and every table that
   points at it.
2. **A page underneath, told apart by a row in a table of its own.**
   **Chosen.** It is how the GitHub board is stored: a to-do list
   underneath, known by its row in `github_board`. The schema gains
   tables and alters none. The page's document is the PDF's text, so
   search finds it with nothing changed, and the command that makes an
   editable page is a copy of a document.

**What shows it.**

1. Quick Look (`QLPreviewView`). Shows any file, and gives no way to find
   a word, go to a page, or read the text.
2. **PDFKit (`PDFView`).** **Chosen.** The system's own PDF view, which
   is what Preview is made of: native, no web view, with selection, copy,
   zoom, search and thumbnails of its own. It is also what reads the
   text out of a PDF for the search.
3. A reader of the app's own. Years of work that Apple has done.

**When the file leaves the library.**

1. A sweep at launch for files no note shows, as the core has for
   pictures (`collect_unused_images`). The app has never called that
   one: no code in it deletes a file of the library unasked, and this
   would be the first.
2. **With the last note that shows it.** **Chosen.** Deleting a note for
   good, and emptying the trash, are things the person does and cannot
   take back. A file that no note shows after one of them is deleted in
   the same action. Nothing is deleted at any other time.

## In the library

The schema's third version adds two tables and alters none.

```sql
-- Files kept whole, named by the SHA-256 of their bytes, as images are.
CREATE TABLE files (
    hash       TEXT PRIMARY KEY,
    mime       TEXT NOT NULL,
    byte_count INTEGER NOT NULL,
    created_at TEXT NOT NULL
) WITHOUT ROWID;

-- The file a note shows instead of its text. A note has at most one.
CREATE TABLE note_files (
    note_id  TEXT PRIMARY KEY REFERENCES notes(id) ON DELETE CASCADE,
    hash     TEXT NOT NULL REFERENCES files(hash),
    -- Whether the file lets its text be copied out of it.
    copyable INTEGER NOT NULL DEFAULT 1 CHECK (copyable IN (0, 1))
) WITHOUT ROWID;
CREATE INDEX note_files_by_hash ON note_files(hash);
```

- **The file is in `files/` in the library's folder**, two levels deep by
  the start of its hash, as `images/` is. The same file imported twice
  is stored once.
- **It is copied in a piece at a time**, hashed as it goes, into
  `files/incoming/` under a name of its own, and moved to its place when
  whole. A file is never held in memory, and a crash never leaves half a
  file under a name that promises all of it. What a crash leaves in
  `files/incoming/` is cleared when the library is next opened, once it
  is a day old.
- **A file over 256 MB is refused**, with the words the other imports
  use: "too large to import".
- **The core checks that it is a PDF**: it has `%PDF-` within its first
  1,024 bytes. Anything else named `.pdf` is refused: "not a PDF".
- **A note with a row in `note_files` is reported as a kind of its own**,
  `Pdf`, to the app. Underneath it is a `page`. Nothing is stored that
  says "pdf" in `notes`.
- **Its document is the PDF's text**: for each page that has any, its
  lines as one paragraph, a line of the page a line of the paragraph,
  and an empty line a new paragraph, with a divider before each page
  after the first. Nothing is added that a reader would see and that was
  not in the PDF, no "Page 3", so search finds only what the PDF says.
  The first block of each page carries the page's number in an attribute
  of its own, `pdfPage`, which nothing shows.
- **The text comes from the app.** The core has no reader of PDFs and
  gets none: a PDF is a large language, and the system has a reader.
  The app reads the pages' text and hands it over with the file.
- **No more than 16 MB of text is kept, and no more than 256 KB of one
  page.** The first is some thousands of pages. The second is twenty
  times the fullest page there is, and bounds what a PDF made to do harm
  can put on one. The file is kept whole whatever its text, and what is
  past either is shown and not searched.
- **A PDF note's document is not saved to.** `save_document` refuses it:
  the text is the PDF's, not the reader's.
- **Deleting the note for good deletes its row**, and the file with it
  when no other note shows the file. So does emptying the trash. The
  file's row goes in the same write as the note, and the file itself as
  soon as that write is committed, before any other write can begin: an
  import of the same file at the same moment either finds it and keeps
  it, or comes after and copies it in again.
- **Duplicating the note** makes a second note showing the same file.
- **A PDF note holds no notes**, as a to-do list holds none: what is
  dropped on it in the sidebar lands beside it.
- **A PDF that forbids copying** (its own setting, which Preview obeys)
  **is searched and not copied out.** Its text is read and kept for the
  search, as Spotlight does. The two ways the text could leave as text,
  the page made from it and the Markdown export, are refused: "this PDF
  does not allow its text to be copied".

Across the binding:

| Call | Does |
|---|---|
| `import_pdf(path, parent_id, text) -> Note` | Copies the file in and makes the note, named for the file. `text` is what the app read: the text of each page, in order, and whether the PDF lets its text be copied |
| `note_file(note_id) -> NoteFile?` | The file a note shows: its hash, type, size, whether its text may be copied, whether it has any, and where it is on the disk |
| `page_from_pdf(note_id) -> Note` | A new page, right after the PDF in the tree, named for it with " (text)" after, holding a copy of its text |
| `export_note_file(note_id, destination)` | Copies the file out, byte for byte |
| `import_extensions()` | Gains `pdf` |

`import_file` given a `.pdf` refuses it, and says to use `import_pdf`:
the core cannot read the text by itself, and a PDF imported without its
text would be one that search never finds.

**The page made from a PDF** holds no more than a page can be typed in.
The limits are set from a measure of the editor, as the limit on tables
was: 1 MB of text and 200 of the PDF's pages to begin with, and lower if
the measure says so. A PDF with more becomes a page with pages inside
it, each a run of the PDF's pages and named for them ("Pages 1 to 200"),
as a workbook too big for one page becomes a page for each sheet. A PDF
with no text is refused: "this PDF has no text to make a page of".

## In the app

**Importing.** File ▸ Import… and a drop on the sidebar take `.pdf` with
the rest. For a PDF the app opens it with PDFKit, reads each page's text,
and calls `import_pdf`.

- **It is done off to the side.** Reading the text of a thousand pages
  takes a second or more, and copying 256 MB as long again. The window
  stays in use meanwhile, and the foot of the sidebar says what is
  coming in: "Importing Ferry timetable.pdf…", or "Importing 3 PDFs…".
  The note appears, and opens, when it is whole. Other kinds of file
  dropped with it come in at once, as they do now, so the PDFs land
  after them.
- **A PDF with a password is kept.** It has no text to read until it is
  unlocked, so it is imported without any, and search does not find it
  by its words. The note shows PDFKit's own request for the password.
  Its text is not read once it is unlocked: text written into the
  library would be the PDF without its lock.
- **A file PDFKit cannot open** is refused, and named with the others
  that could not be imported.

**The note.** Where a page shows its editor, a PDF note shows:

```
┌──────────────────────────────────────────────────────────────────┐
│ 🧭  Ferry timetable                                              │
├──────────────────────────────────────────────────────────────────┤
│ ▤   3 of 48    −  ＋  ⤢        Make a Page of Its Text      🔍 Find │
├────────┬─────────────────────────────────────────────────────────┤
│ ▫ 1    │                                                         │
│ ▫ 2    │              the PDF's pages, as laid out               │
│ ▪ 3    │                                                         │
│ ▫ 4    │                                                         │
└────────┴─────────────────────────────────────────────────────────┘
```

- **The pages**, in PDFKit's `PDFView`: one under another, scrolled, as
  wide as the pane to begin with. Text is selected and copied as in
  Preview, which a PDF that forbids copying does not allow here either.
- **Links.** A link in the PDF to a web or a mail address is opened as a
  note's links are: `http`, `https` and `mailto`, and nothing else. A
  link to a page of the PDF goes there. A link that would open another
  file, or print, does nothing.
- **A bar above them**: a button that shows and hides thumbnails down the
  left; the page the reader is on, of how many, which can be typed in to
  go to one; zoom out, zoom in, and fit to the pane's width; Make a Page
  of Its Text; and a field that finds a word, with Return for the next
  and Shift-Return for the one before. The search goes round from the
  end to the start. A word that is nowhere in the PDF turns the field's
  text red.
- **As wide as its pane**, like a board, not held to a line's width.
- **A note in the trash** is shown, and its bar's command to make a page
  is greyed out.
- **A file that is gone from the library's folder** is said in the
  pane: "This PDF's file is missing from the library."

**Menus.**

- **Note ▸ Make a Page of Its Text**, enabled for a PDF that has text
  and lets it be copied. The new page opens in the pane.
- **File ▸ Export PDF…**, enabled for a PDF: a save panel named for the
  note. The button in the toolbar that exports a page as Markdown
  exports a PDF as the PDF. **Export as Markdown…** in the menu still
  works on a PDF that lets its text be copied, and writes its text.
- **Edit ▸ Find in PDF…**, Command-F, enabled for a PDF: the keyboard
  goes to the bar's field.
- **Duplicate**, favorites, archive, trash and links work as for any
  note. A `heracles://` link to a PDF note opens it.
- The sidebar shows a PDF with a symbol of its own, and its menu has no
  "New Page Inside".

**Where the reader was** is kept while the app runs, a place for each
note in each window: the page and the zoom. It is not kept between runs.

## The Windows app, and older versions

- **A library opened by this version cannot be opened by an older one**,
  as when the GitHub board came: the schema has a third version, and an
  older build refuses a schema it does not know. Nothing that was in the
  library is altered.
- The core's half depends on nothing of this app. The Windows app, when
  it takes it, needs a reader of its own for the text and a view of its
  own for the pages. Until then its core is at an older schema and it
  cannot open a library this one has opened: the two apps are already in
  that state since the GitHub board.

## Asked by a second reader, and settled

A reader who had not seen this written read it as its builder would and
asked four things. Each was settled here and not put to the owner.

1. **Is the sweep at launch to be added, and does it take pictures
   too?** Neither. The first draft said a file goes "in the sweep that
   runs at launch, as an unused image does". No such sweep runs: the
   core has one for pictures and the app has never called it. The file
   now goes with the last note that shows it (Approaches, above).
   Pictures are left as they are: whether to start sweeping them, in
   libraries that never were, is not this piece's to decide.
2. **Is the text read of a PDF that opens without a password and
   forbids copying?** Yes, for the search, and it is not copied out
   (In the library, above). Tried: PDFKit gives the text of such a PDF.
3. **Is the page made from the text limited?** Yes: split into pages
   inside it, at limits set from a measure of the editor.
4. **May importing a large PDF hold the window still?** No. Tried: a
   thousand pages of plain text take PDFKit 1.2 seconds to read. A PDF
   is imported off to the side.

## What a reading of the whole found, after it was built

The limits above were first counted in letters. A reviewer who read the
finished work found that they did not bound what they were set to
bound: a line costs about 48 bytes to keep beyond its letters, and a
paragraph about 112, so a PDF of 98 KB made of line ends became a note
of 655 MB. The limits are now counted as what the text costs to keep:
its letters, and those two charges for every line and paragraph. A page
of a PDF keeps no more than a hundred paragraphs, and a made page no
more than 400 blocks. It also found that looking for a word must not
hold the window still any more than importing may: a word is looked for
off to the side. `docs/status.md` has the measures.

## What was tried before this was built

A program made for the purpose, and thrown away, tried PDFKit on PDFs
it drew itself.

- A page's text comes as its lines, one to a line, with no empty line
  where the page has a gap. So a page is nearly always one paragraph.
- A PDF with a password opens locked, with no text, and `PDFView` asks
  for the password itself.
- A picture of a window that is not on the screen leaves the pages
  blank: `PDFView` draws them in tiles the picture does not reach. The
  view the pages sit in, asked to draw as it would to print, draws them.
  `--snapshot` lays that over where the view sits.
- A file that is not a PDF is not opened by PDFKit.

## What cannot be checked here

- PDFs the tests make themselves, drawn with Core Graphics, are all that
  is read: pages of plain text, one with a password, one that forbids
  copying. Not a scanned one, not a form, not one from a printer driver,
  not one whose words break across lines. The owner's own files are not
  read to test with.
- The view is PDFKit's. That it scrolls, zooms and selects under a mouse
  and a trackpad is taken from its being the system's, and is not tried.
- A form in a PDF can be typed in, in the view, and what is typed is not
  kept. Nothing stops it.
- `--snapshot` draws the note, and it is looked at.

## Left to the builder

- Names of functions and files, and the order of the work.
- The look of the bar: it should sit with the bar a board has.
- Whether the thumbnails start shown or hidden. Hidden, unless the
  picture says otherwise.
