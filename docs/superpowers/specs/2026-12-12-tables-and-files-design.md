# Tables, and Word, Excel and CSV files

Asked for by the owner on 2026-12-12: "ability to import and work with
multiple formats in addition to markdown. html, docx, pdf and xlsx and
csv", and with it "a feature rich whiteboard capability that rivals
xtile".

That is three pieces, each about the size of a release, and the owner
agreed to them in this order: tables with Word, Excel and CSV; PDFs; the
whiteboard. This is the design of the first. The other two get designs of
their own.

The owner was asked one question, what "work with" should mean, and shown
the design in outline. They answered "proceed". So the approach is theirs,
and the calls below it are the designer's, for the owner to correct.

## Why

Heracles is meant to be where a person's working material lives. Material
arrives as files: a Word document from a colleague, a spreadsheet, a CSV
out of some other system. Today only Markdown and HTML come in, and a note
cannot hold a table at all: an HTML table is read as its cells one under
another. CSV and Excel are nothing but tables, and Word files often hold
them, so tables come first.

## Goals

- A note can hold a table, made and edited in the editor.
- A `.docx`, `.xlsx`, `.csv` or `.tsv` file becomes a page that is edited
  like any other.
- Tables in HTML and Markdown come in as tables: from a file, and from a
  paste out of a web page, Excel, Numbers or Word.
- Markdown export writes tables.
- The reading is in the core, so the Windows app can take it.
- A note with a table in it is not harmed by a version that does not know
  tables: 0.5.4 and the Windows app keep it as it is.

## Not goals

- Writing a Word, Excel or CSV file. Nothing is saved back in those forms.
- Keeping the file. It is read once and the page is what there is. (PDFs,
  the next piece, are kept.)
- A spreadsheet. No formulas, no sorting, no number formats to choose.
- `.doc` and `.xls`, the forms from before 2007, and `.odt`, `.ods`,
  `.rtf`, `.numbers` and `.pages`.
- Merged cells, a selection of some cells of a table, and anything in a
  cell but text. See [What a table is](#what-a-table-is).
- How a document looked: fonts, sizes, colours, page layout.

## What would make this a failure even if it works

- Something in a file that is silently gone. What is left out is a kind of
  thing, named in this design and in the app's notes, never an odd case.
  Where a file is cut short, the page says so.
- A page laid out with tables (a web page, a letterhead) coming in as
  grids inside grids, or with its pictures gone, or as a grid nobody can
  turn back into plain text.
- A spreadsheet that shows `0.075` where Excel showed `7.5%`, or `46003`
  where it showed a date.
- A Word or Excel file made to do harm (a zip that unpacks without end,
  XML that calls out) taking the app down, or reaching a file or a server.
- A large sheet making the note it lands in slow to type in.
- A table that an older version, or the Windows app, throws away.

## Approaches

**What "work with" means.** Put to the owner, who chose the first for
these files:

1. **Turn the file into a page.** **Chosen.** It is edited like any note,
   and the original is not kept.
2. Keep the file as it is and show it. Right for a PDF, which loses its
   layout as a page. That is the next piece.
3. Edit it and save it back as Word or Excel. Much the biggest, and it
   would make Heracles answer for files other programs must still open.

**How a table is held in the editor.**

1. **One block that keeps a grid of its own**, apart from the note's tree
   of blocks. Every edit to a cell's text (typing, marks, links, emoji,
   undo, paste) would need a second road beside the one blocks use.
2. **Blocks in the tree, with a text view to each cell**, the way columns
   are built. Everything about text works unchanged. But a sheet of 5,000
   cells is 5,000 text views, and the page lays out every one after every
   edit.
3. **Blocks in the tree, drawn by one view.** **Chosen.** A table is a
   block, its rows are blocks in it, and each cell is a block with its
   text on it, as a list item is. So typing, marks, links, emoji and undo
   are the ones every block has. The table's view draws the cells itself
   and keeps one text view, which it puts over the cell being typed in.

**How the files are read.**

1. The Mac's own readers (`NSAttributedString` reads `.docx`). They give
   text with fonts and no structure: no headings by name, no lists, no
   tables worth the name. The Mac has none for `.xlsx`. And the Windows
   app would get nothing.
2. A library for each format (`calamine` for Excel, one of the `docx`
   crates). `calamine` reads cells well but does not give the number
   format of a cell, which is the difference between `0.075` and `7.5%`.
   The Word crates are made for writing documents.
3. **Read the formats directly, in the core.** **Chosen.** A `.docx` and
   an `.xlsx` are zip files of XML. Two small crates do the heavy part:
   `miniz_oxide` inflates, and `roxmltree` reads XML into a tree, expands
   no entities from outside and refuses a document type by default. The
   zip container itself is read by the core: the `zip` crate was tried,
   and with everything optional turned off it still brings `nix`,
   `getrandom` and `zeroize` into a notes app to read a table of
   contents. What Word and Excel write is the plain kind: parts stored
   or deflated, found from the directory at the end of the file, with
   the 64-bit form of that directory read too. An encrypted file, or a
   part packed any other way, is refused with a reason. What Heracles
   takes from each format is a small part of it, written here. CSV is
   read by a parser of the core's own.

## What a table is

In the stored document, in the shape of ProseMirror's table and with its
names:

```json
{"type": "table", "attrs": {"blockId": "…"}, "content": [
  {"type": "tableRow", "content": [
    {"type": "tableHeader", "attrs": {"colwidth": [180]},
     "content": [{"type": "paragraph", "attrs": {"blockId": "…"}, "content": [{"type": "text", "text": "Item"}]}]},
    {"type": "tableHeader", "attrs": {"align": "right"},
     "content": [{"type": "paragraph", "attrs": {"blockId": "…"}}]}
  ]},
  {"type": "tableRow", "content": [{"type": "tableCell", "…": "…"}, {"type": "tableCell", "…": "…"}]}
]}
```

Calls made in it:

- **A cell holds one paragraph**: text with every mark, links, and line
  breaks. No lists, pictures or other blocks. It is the table people know
  from Notion, and it is what keeps a cell a thing that can be drawn
  without a view of its own.
- **Every row has the same number of cells, and no cell is merged.** A
  file's merged cell comes in with its content in the first of the cells
  it covered, and the others empty.
- **A cell's attributes are written only when they say something.** A
  note is saved whole, and a sheet is thousands of cells. `colspan` and
  `rowspan`, which would always be 1, are never written, and a reader
  takes a missing one as 1.
- **A header is a kind of cell** (`tableHeader`), as in ProseMirror. The
  editor has two switches, Header Row and Header Column, and writes the
  first row's cells, or each row's first cell, as headers. Reading, the
  row switch is on when every cell of the first row is a header, and the
  column switch when every row's first cell is.
- **A column's width is in points, on its cells** (`colwidth`, an array of
  one number, on every cell of the column). A column without one sizes
  itself.
- **`align` on a cell** is `left`, `center` or `right`, and left when it
  is not there. The editor sets it a column at a time.
- **The table carries a block id**, so that a link can point at it. `table`
  joins the core's list of kinds that do. A cell's paragraph carries one
  already, so a link can point at a cell.

The editor reads as a table only what has this shape. A cell with several
paragraphs is read as one, with line breaks between. A table with a merged
cell, or with anything else in a cell, which only some other program could
have written, is kept as an unknown block: shown as "needs a newer
version", never altered.

## The table in the editor

**The model** (`Editor/`, plain Swift, tested without views). Three new
kinds of block: `table`, `tableRow`, `tableCell`. A table holds rows, a
row holds cells, and a cell has text and holds nothing. The caret stops at
cells, in reading order. The edits every block has are taught the rules
that keep a table whole:

- A cell is never split, joined to its neighbour, indented, turned into
  another kind of block, moved, or removed by itself. Rows and cells are
  never selected as blocks: wherever a selection of whole blocks would
  hold part of a table, it holds the table.
- Backspace at the start of a cell does nothing, and Forward Delete at its
  end does nothing. From the block after a table, Backspace selects the
  table, as it does a picture, and a second removes it. The same from the
  block before, with Forward Delete.
- A paste into a cell puts in text only, with line breaks. A paste of
  several blocks, or of a table, gives their text.
- After any edit a table is made whole: rows padded to the longest, a
  table with no rows or no columns removed, a row or a cell found outside
  a table turned into paragraphs.

And edits of its own: make a table; add a row or a column at a place;
remove one (removing the last removes the table); move a row up or down
and a column left or right; turn the header row and header column on and
off; align a column; set and clear column widths; and turn a table into
text, which puts each cell that has any in a paragraph of its own, row by
row, where the table was.

**The view** (`TableBlockView`). One view for the table. Inside it a
scroll view that scrolls sideways only, and passes a scroll up or down to
the page. In that, a grid that draws every cell: its lines, the tint of a
header, and its text. One text view of the editor's own kind is kept, and
is put over the cell that has the caret. A click in a cell puts it there
and hands the click on, so placing the caret and dragging a selection
inside a cell are the text view's own. The page asks the table for the
text view of a cell wherever it would ask a block's view for its own.

- **Text is measured and drawn by the same engine the text view uses**
  (TextKit 2, one layout kept for the purpose), so a cell does not shift
  when it is clicked into. Measurements are kept until the text or the
  width changes.
- **Widths.** A column with a stored width has it. The others take what
  their longest cell needs on one line, no less than 80 points and no more
  than 320, and share out any room left in the text column in proportion.
  A table wider than the text column scrolls sideways. A new table is made
  with equal stored widths that fill the text column, so nothing moves
  while it is typed in. An imported one sizes itself until an edge is
  dragged, which stores every column's width as it then is.
- **A row is as tall as its tallest cell.**
- **Two buttons**, shown while the pointer is over the table or the caret
  is in it: one under the table adds a row, one at its right adds a
  column.
- **The edge between two columns is dragged** to set the width of the one
  before it.
- **The block handle** beside a table drags it, duplicates it, copies a
  link to it and deletes it, as for any block.

**Keys, in a cell.**

| Key | Does |
|---|---|
| Tab, Shift-Tab | The next cell, the one before, with its text selected. Tab in the last cell adds a row |
| Return | A new line in the cell |
| ↑ ↓ | From a cell's first or last line: the cell above or below, in the same column. From the top or bottom row: out of the table |
| ← → | At the end of a cell's text: the cell before or after, in reading order |
| Shift with an arrow, out of a cell | Selects the table |
| Escape | Selects the table |
| `/` | Types a slash. The slash menu is a menu of blocks, and a cell holds none |

Markdown typed at the start of a cell (`# `, `- `) stays as typed. Marks
typed around words (`**bold**`) work as everywhere.

**Menus.**

- The slash menu gains **Table** ("Rows and columns"; found also by
  `grid`, `rows`, `columns`, `spreadsheet`). It makes three columns and
  three rows, the first a header, and puts the caret in the first cell.
  On an empty line the table takes the line's place. On a line with text
  it goes below.
- **Format ▸ Table** in the menu bar, and the same items in the menu a
  right-click brings up in a cell: Insert Table (menu bar only), Insert
  Row Above, Insert Row Below, Insert Column Left, Insert Column Right,
  Move Row Up, Move Row Down, Move Column Left, Move Column Right, Delete
  Row, Delete Column, Header Row and Header Column (ticked when on),
  Align Column ▸ Left, Centre, Right, Reset Column Widths, Convert to
  Text, Delete Table.
  They act on the cell with the caret, and are greyed out when it is not
  in a table.

**Copy.** A table copied goes to the clipboard in the editor's own form
and as plain text. The plain text is tab-separated lines when the table is
all that was copied, which is what a spreadsheet pastes as cells, and a
Markdown table when other blocks were copied with it.

**Search** finds a table's text: the core's plain text of a note has one
line for each row.

## Reading files

All in the core. `Store::import_file` keeps its shape: a path and a parent
in, a page out. It chooses by the file's extension. A new call across the
binding, `import_extensions()`, gives the list, so that each app's open
panel offers what the core reads.

**How much table a page takes.** A note is saved whole, a third of a
second after typing stops, on the thread that draws. So a page's tables
are limited by what that save costs. Measured on this Mac, in a release
build of the core, a save of a note holding one table takes 16 ms at
10,000 cells, 32 ms at 20,000 and 81 ms at 50,000. The editor's own
writing of the note comes on top and is not measured yet.

- **A page takes 10,000 cells of tables in all, and a table at most 50
  columns.** That is 1,000 rows of ten columns.
- **And 1 MB of text in those cells.** Added after the review of what was
  built: cells alone do not say how big a note is. One long string shared
  by every cell of a sheet is a file of a few kilobytes and a page of
  hundreds of megabytes. A table is cut at the last row whose text fits,
  and its line says so: "Rows 12 to 400 of the sheet were left out. A
  page's tables hold 1 MB of text."
- **A table that would pass the limit is cut** at the last whole row that
  fits what is left, and a line under it says what is missing, in words:
  "Rows 1,001 to 24,318 of the sheet were left out. A page holds 10,000
  cells of tables." A table that comes when nothing is left is that line
  alone. Columns past the fiftieth are left out the same way and named
  in the line.
- **The limit is the builder's to lower.** The aim is that at the limit
  the whole save, the editor's part and the core's, takes under 50 ms on
  this Mac, and that a key pressed in a cell is answered without a wait
  anyone would notice. The builder measures both with a test and lowers
  the number if they are not met. How a note is saved is not reworked in
  this piece.
- **The editor itself has no limit.** Nobody types 10,000 cells. What it
  does today that grows with the square of a note's blocks (finding the
  caret's stops inside a selection) is made to grow in step with them
  instead, as part of this.

**What the new readers will not do.** These are about Word, Excel and CSV
files. Markdown and HTML import keep what they do today, which is tested
and which an export depends on to come back whole: a picture beside the
file, or at a `file:` address on this Mac, is brought in, and a picture
on the web is fetched when the note is opened.

- **A file over 256 MB is refused**, and so is a zip whose one part
  unpacks to more than 64 MB, with a reason the import can show: "too
  large to import". Parts are unpacked against a counter, never trusted
  for the size they state.
- **Nothing outside the file is opened and nothing is fetched.** A
  picture is taken only from inside the file: one a Word file merely
  points to, on a disk or on the web, is left out, and no image block is
  made that would be fetched later. A link's address is kept only if its
  scheme is one the HTML converter keeps.
- **XML is read with no document type and no entities from outside.**
- **Nothing a file says makes the reader do more work, or keep more, than
  the file is long.** Added after the review, which found three small
  files that did: a list nested twenty thousand deep, a table whose cells
  each claimed fifty columns and every row below, and a workbook whose
  every cell named one enormous string. A list is as deep as Word's nine
  levels and no deeper. A cell is not placed past a table's last column.
  A cell holds no more than the 32,767 characters Excel lets it, and a
  number format no more than its 255. A sheet's shape is learnt before
  any of it is kept, and a CSV row keeps fifty fields and counts the rest.

### HTML and Markdown

A `<table>` becomes a table when all of this is true of it. Any other is
read as before, its contents one after another:

- it has at least two rows and at least two columns;
- no cell holds a picture, so that one is never dropped;
- no cell holds another table, and it is not inside one that became a
  table;
- it does not say it is for layout (`role="presentation"` or
  `role="none"`).

So a page laid out with tables in tables comes in whole, as text. But a
layout table of plain text in rows and columns, the last table inside an
HTML mail or a two-column letterhead in Word, does come in as a grid.
Nothing in such a table tells it from a table of data: one pasted from
Excel carries no header cells and no borders either. Of the two mistakes
this is the one that can be put right, with **Convert to Text**. A real
table read as loose lines cannot be.

- A cell's text keeps its marks and links. Paragraphs, list items and
  headings inside a cell become lines, a list item's with "• " before it.
- `th` is a header cell. `colspan` and `rowspan` are undone as above.
- `align`, or a `text-align` style, on a cell is its `align`.
- A `<caption>` becomes a paragraph before the table.
- Markdown is still rendered to HTML and read by these rules, so a
  Markdown table and its `:--:` row arrive the same way.

Writing Markdown: a table is a pipe table, with its alignment row. A `|`
in a cell is written `\|` and a line break `<br>`. Markdown has no table
without a header, so a table with no header row is written with its first
row as one, and comes back with the switch on. A header column is written
as plain cells.

### CSV

`.csv`, `.tsv` and `.tab`. The page is named for the file and holds one
table, its first row a header row. That is a guess: most files begin with
their columns' names, and one click turns it off.

- **The separator** is a tab for `.tsv` and `.tab`. For `.csv` it is
  whichever of comma, semicolon, tab and `|` splits the first ten lines
  into the same number of fields, more than one, most often, and a comma
  when none does. When two do it equally, a tab wins, then a semicolon,
  then a comma: a file of numbers written `1,5`, with no header, is split
  alike by its commas and its semicolons, and it is the semicolons that
  are meant.
- **Quotes** as RFC 4180 has them: a field in double quotes may hold the
  separator, line breaks, and a quote written twice. A line break in a
  field is a line break in the cell.
- **The text** is UTF-8, with or without a mark at its start, or UTF-16
  when it starts with that mark. Bytes that are not UTF-8 are read as
  Windows-1252, which is what Excel writes on Windows.
- Short rows are padded. Empty lines at the end are dropped. Every cell is
  text, aligned left.

### Excel

`.xlsx` and `.xlsm`. One page, named for the file. For each sheet that is
not hidden and not empty, in the workbook's order: a level 2 heading with
the sheet's name, then a table of the sheet from its first used cell to
its last. A workbook with one sheet gets no heading. The first row is a
header row, by the same guess as for CSV.

When the sheets together hold more cells than a page takes, each sheet
becomes a page of its own, named for the sheet, inside a page named for
the file. Each then has a page's whole allowance.

- **A cell shows what Excel showed.** Its number format is applied: the
  number of decimals, the thousands separator, a percent sign, a currency
  sign or other text written into the format, a negative in brackets, and
  dates and times by the format's own letters (`yyyy-mm-dd`, `d mmm yy`,
  `h:mm AM/PM`). Month and day names are English. The built-in formats
  that follow the system's region in Excel are read as the United States
  ones, which is what the file says they are. A format this cannot follow
  (fractions, conditions) gives the plain number.
- **A formula comes in as its last result**, which Excel keeps in the
  file. One with no kept result is empty.
- Numbers and dates are aligned right, true and false centred, text left,
  as Excel aligns them when nobody has said otherwise.
- A cell's link becomes a link on its text, if it is to a web or mail
  address.
- Rows and columns that are hidden come in: they are data.
- Left out: formulas themselves, charts, pictures, comments, colours,
  fonts, borders, column widths, and marks on part of a cell's text.

### Word

`.docx`. One page, named for the file.

| In the file | In the page |
|---|---|
| Paragraph styles Title and Heading 1 to 9 | Headings. Title and Heading 1 are level 1. Deeper than 4 is 4, as for HTML |
| Bold, italic, underline, strikethrough, from the text or its style | The marks |
| A link to a web or mail address | A link. A link to a place in the document keeps its text |
| A list, bulleted or numbered, at any depth | Bullet and numbered lists, nested. Which it is comes from the file's numbering definitions |
| A table | A table by the rule for HTML: two rows and two columns or more, of text. Its first row is a header row when Word marks it as one. One that holds a picture or a table is read as its contents |
| A picture | An image block, brought into the image store. One in the middle of a paragraph splits it, as in HTML |
| A line break, a tab | A line break, a tab |
| A text box | Its paragraphs, after the paragraph it is anchored to |
| Footnotes and endnotes | Their number in square brackets where the mark was, and at the end of the page a divider and a numbered list of them |
| Tracked changes | As if all were accepted: insertions kept, deletions left out |
| A field (a date, a page reference) | The text it last showed |

Left out: comments, headers and footers, page and section breaks, fonts,
sizes, colours, alignment, equations other than their text, charts,
SmartArt and other embedded things.

## Getting files in

- **File ▸ Import…** offers every extension the core reads.
- **A file dropped on the sidebar** is imported where it lands: inside the
  notebook, section or page it is let go on, or at the line between two
  rows. On a to-do list it lands beside it, as a note does. Between two
  notebooks it goes to the end of the one above. Several files land in the
  order the drag gives them, and the last is opened.
- A file that cannot be read does not stop the others, and each is named
  with its reason at the end, as now.
- The editor still takes only pictures dropped on a page.

## The Windows app, and older versions

- The library's schema does not change. 0.5.4 opens a library this version
  has written to, and shows a table as a block it does not know.
- Everything in `core/src/doc/` and `core/src/transfer.rs`, and the new
  readers beside them, depends on nothing of this app. `miniz_oxide` and
  `roxmltree` are plain Rust. That repository can take the files as
  they are, with `import_extensions()` across its binding. Until its
  editor knows tables it keeps one as a block it does not know.

## What cannot be checked here

Nothing that builds this can move a mouse or open Word or Excel. So:

- The readers are tested against files the tests make themselves, built to
  the formats' specifications. Not against a file each from Word, Pages,
  Google Docs, LibreOffice, Excel and Numbers, which differ in what they
  write. The owner's own files are not read to test with unless they say
  so.
- The table's view is tested by putting real key and mouse events to it in
  a window nobody sees, and drawn by `--snapshot` in light and dark. Not
  tried: dragging a column's edge with a mouse, the two buttons appearing
  under a real pointer, a trackpad scrolling a wide table sideways and the
  page up and down, VoiceOver.
- A file dropped on the sidebar is tested by the calls AppKit makes during
  a drag, as the sidebar's own drags are.

## Left to the builder

- The names of functions and files, and the order of the work.
- The number of cells a page takes, downwards from 10,000, by the
  measurement described under [Reading files](#reading-files).
- Which of the built-in Excel number formats to write out by hand, beyond
  those named here, and how much of the format language to follow before
  falling back to the plain number.
- The exact look of the table: line weights, the header's tint, padding.
  It should sit with the editor's code blocks and callouts.
- How the table's view exposes its cells to accessibility. At the least
  the text view over the cell being typed in is a text view like any
  other.
