# Tables, and Word, Excel and CSV Files Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A note can hold a table that is made and edited in the editor, and a `.docx`, `.xlsx`, `.csv` or `.tsv` file, or a table in HTML or Markdown, comes in as a page with tables in it.

**Architecture:** The core gains a table node (ProseMirror's shape), builds it from HTML, and reads CSV, Excel and Word files with readers of its own over a small zip reader, `miniz_oxide` and `roxmltree`. In the editor a table is three kinds of block in the note's tree (table, row, cell), so text editing is the one every block has; one view draws the whole table and keeps one text view, which it puts over the cell being typed in. The library's schema does not change.

**Tech Stack:** Rust 2024 (`core/`), `miniz_oxide`, `roxmltree`, UniFFI. Swift 6, AppKit, TextKit 2, Swift Testing (`macos/`).

**Spec:** `docs/superpowers/specs/2026-12-12-tables-and-files-design.md`

## Global Constraints

- Stored names: `table`, `tableRow`, `tableHeader`, `tableCell`. A cell holds exactly one `paragraph`. Cell attributes are written only when set: `colwidth` (`[points]`), `align` (`left`, `center`, `right`). `colspan` and `rowspan` are never written.
- `PAGE_CELLS = 10_000`, `MAX_COLUMNS = 50` (`core/src/doc/table.rs`). Task 18 may lower `PAGE_CELLS`; the sentence that names it is made from the constant.
- The left-out line, exactly: `Rows 1,001 to 24,318 of the sheet were left out. A page holds 10,000 cells of tables.` One row: `Row 1,001 of the sheet was left out. …`. Columns: `Columns 51 to 60 of the sheet were left out. A table holds 50 columns.` The noun is `sheet` for Excel, `file` for CSV, `table` for HTML and Word.
- A file over 256 MB, or a zip part that unpacks to more than 64 MB: `CoreError::Invalid("too large to import")`.
- The new readers open nothing outside the file and fetch nothing. Markdown and HTML import behave as before: every existing test in `core/tests/import_export.rs` passes unchanged.
- The library schema, `Store::import_file`'s signature, and every existing binding stay as they are. One binding is added: `import_extensions()`.
- No web view, no JavaScript, no new Swift package.
- A table is selected whole. No selection, removal or move ever names a row or a cell.
- Existing tests pass unchanged, except the three named in Tasks 2, 3 and 16.
- Swift commands need `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. After any change in `core/src`, run `macos/build-core.sh --host-only` before `swift test`.
- Commits end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`. Nothing is pushed.

## Review Focus

1. **A number that sits on a rounding edge.** Excel shows `1.005` as `1.01` and `2.5` as `3`; Rust's formatter gives `1.00` and `2`. Test in Task 6.
2. **Undo while the caret is in a cell the undo removes** (a row just added, a table just made). The one text view must not write into a cell that is gone, and the keyboard must land somewhere real. Test in Task 15.
3. **A zip whose directory lies**: an offset past the end, a stated size smaller than what unpacks, more entries than the file can hold. Refused with a reason, never a panic. Test in Task 4.
4. **A table inside a column, a toggle, a callout or a list item.** The page finds its cells' text view and frame at any depth, and a closed toggle hides it. Test in Task 14.
5. **A CSV whose quote never closes, or that ends mid-field, or uses a lone `\r` for its line ends.** It comes in as far as it can be read, and never hangs. Test in Task 5.

---

## File structure

```
core/src/doc/table.rs          Table nodes: cells, the page's allowance, the left-out line   (new)
core/src/doc/mod.rs            `table` carries a block id; a row is one line of plain text
core/src/doc/html.rs           <table> to a table, or to its contents
core/src/doc/markdown.rs       A table written as a pipe table
core/src/formats/mod.rs        ReadError, Pages, the size limits                             (new)
core/src/formats/zip.rs        The zip container                                             (new)
core/src/formats/csv.rs        CSV and TSV                                                   (new)
core/src/formats/numfmt.rs     Excel's number formats                                        (new)
core/src/formats/xlsx.rs       Excel workbooks                                               (new)
core/src/formats/docx.rs       Word documents                                                (new)
core/src/transfer.rs           import_file chooses a reader; import_extensions()
core/tests/support/office.rs   A zip writer, and the smallest .xlsx and .docx                (new)

macos/Sources/HeraclesApp/Editor/
  EditorBlock.swift              Kinds table, tableRow, tableCell; reading and writing them
  EditorDocument+Tables.swift    What a table is asked and what is done to one               (new)
  EditorDocument+Editing.swift   The rules that keep a table whole
  EditorDocument+Tree.swift      stops(inside:), in one walk
  TableGeometry.swift            Column widths, as arithmetic                                (new)
  CellTextLayout.swift           Measuring and drawing a cell's text with TextKit 2          (new)
  TableBlockView.swift           The table's view, its grid, its one text view               (new)
  BlockEditorView.swift          The page finds a cell's text view and frame; slash "Table"
  BlockEditorController.swift    Keys in a cell, table commands, menus
  EditorTheme.swift              A cell's font, alignment, and the table's measures
macos/Sources/HeraclesApp/
  Commands.swift, Workspace.swift, EditorCoordinator.swift    Format ▸ Table; import
  SidebarOutline.swift, SidebarRows.swift, SidebarView.swift  Files dropped on the sidebar
  Snapshot.swift, SelfTest.swift, WindowCheck.swift           A table in each
```

---

### Task 1: The table node

**Files:**
- Create: `core/src/doc/table.rs`
- Modify: `core/src/doc/mod.rs`
- Test: `core/tests/doc_table.rs` (new)

**Interfaces:**
- Produces, in `heracles_core::doc::table`:
  - `pub const PAGE_CELLS: usize = 10_000;` `pub const MAX_COLUMNS: usize = 50;`
  - `pub enum Align { Left, Center, Right }` with `as_str(self) -> &'static str` and `from_name(&str) -> Option<Align>` (trims, ignores case; anything else is `None`).
  - `pub struct Cell { pub content: Vec<Node>, pub header: bool, pub align: Option<Align> }` (`content` is inline nodes), `Cell::text(impl Into<String>) -> Cell`.
  - `pub struct CellBlocks { pub blocks: Vec<Node>, pub header: bool, pub align: Option<Align> }`.
  - `pub struct TableBudget`, with `page()`, `with(cells: usize)`, `left(&self) -> usize`.
  - `pub fn table_blocks(rows: Vec<Vec<Cell>>, total_rows: usize, budget: &mut TableBudget, source: &str) -> Vec<Node>`: the table node when a row fits, then one paragraph per left-out line. `total_rows` is the count in the source, at least `rows.len()`.
  - `pub fn table_or_contents(rows: Vec<Vec<CellBlocks>>, for_layout: bool, budget: &mut TableBudget, source: &str) -> Vec<Node>`: a table when `!for_layout`, there are at least 2 rows and 2 columns, and no cell's blocks hold an `image` or a `table` at any depth. Otherwise every cell's blocks, in order.
  - `pub fn inline_of_blocks(blocks: &[Node]) -> Vec<Node>`: blocks as one run. Blocks are joined by `hardBreak`; a `listItem` or `taskItem` line begins `• `, and in an `orderedList` its number and `. `; nested blocks follow their item; `codeMirrorBlock` gives its code; `image` and `horizontalRule` give nothing. No break at either end.
- `BLOCK_ID_TYPES` has 11 entries, the new one `"table"`.

- [ ] **Step 1: Write the failing tests** in `core/tests/doc_table.rs`:

```rust
fn json(nodes: Vec<Node>) -> Value { serde_json::to_value(nodes).unwrap() }
fn row(texts: &[&str]) -> Vec<Cell> { texts.iter().map(|t| Cell::text(*t)).collect() }

#[test] fn a_table_is_rows_of_cells_each_holding_one_paragraph() {
    let mut rows = vec![row(&["Item", "Qty"]), row(&["Tent", ""])];
    rows[0][0].header = true; rows[0][1].header = true; rows[0][1].align = Some(Align::Right);
    assert_eq!(json(table_blocks(rows, 2, &mut TableBudget::page(), "file")), json!([{"type": "table", "content": [
        {"type": "tableRow", "content": [
            {"type": "tableHeader", "content": [{"type": "paragraph", "content": [{"type": "text", "text": "Item"}]}]},
            {"type": "tableHeader", "attrs": {"align": "right"}, "content": [{"type": "paragraph", "content": [{"type": "text", "text": "Qty"}]}]}]},
        {"type": "tableRow", "content": [
            {"type": "tableCell", "content": [{"type": "paragraph", "content": [{"type": "text", "text": "Tent"}]}]},
            {"type": "tableCell", "content": [{"type": "paragraph"}]}]}]}]));
}
#[test] fn short_rows_are_padded_to_the_longest()          // [["a"], ["b","c"]] → both rows have 2 cells
#[test] fn a_table_is_cut_at_the_last_row_that_fits_and_says_so() {
    // 4 rows of 2, allowance 6: 3 rows, then the line. total_rows 4.
    // line == "Row 4 of the file was left out. A page holds 10,000 cells of tables."
    // budget.left() == 0 afterwards
}
#[test] fn the_line_counts_rows_the_reader_never_kept()    // 2 rows given, total_rows 24_318, allowance 4:
    // "Rows 3 to 24,318 of the sheet were left out. A page holds 10,000 cells of tables."
#[test] fn a_table_that_comes_when_nothing_is_left_is_the_line_alone()  // allowance 0, 2 rows: one paragraph, "Rows 1 to 2 of the table were left out. …"
#[test] fn columns_past_the_fiftieth_are_left_out_and_named()  // 1 row of 60: 50 cells, "Columns 51 to 60 of the sheet were left out. A table holds 50 columns."
#[test] fn a_table_carries_a_block_id_and_so_does_each_cells_paragraph()  // after Document::ensure_block_ids
#[test] fn plain_text_has_one_line_for_each_row()           // "Item\tQty\nTent"; an empty row gives no line
#[test] fn a_table_of_text_is_a_table_and_any_other_is_its_contents() {
    // table_or_contents: 2x2 of paragraphs → [table]; one cell holding an image → 4 cells' blocks in order, the image among them;
    // one cell holding a table node → contents; 1 row x 3 → contents; 3 rows x 1 → contents; for_layout → contents.
}
#[test] fn blocks_in_a_cell_become_lines()                  // paragraph "a", bulletList [b, c], orderedList start 3 [d] →
    // text "a", hardBreak, "• b", hardBreak, "• c", hardBreak, "3. d"; marks on the text survive
```

- [ ] **Step 2: Run** `cargo test --test doc_table`. Expected: does not compile, `doc::table` not found.
- [ ] **Step 3: Implement `core/src/doc/table.rs`** and, in `mod.rs`, `pub mod table;`, the eleventh id type, and a `"tableRow"` arm in `collect_plain_text` that joins its cells' text with `\t` (a cell's own lines with a space) and pushes the line if any cell has text. Rows are kept while `columns * (kept + 1) <= budget.left()`; the allowance goes down by `columns * kept`. Numbers in the lines are grouped in threes with commas.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass, `doc_table` among them.
- [ ] **Step 5: Commit** `feat(core): a table node, and how much table a page takes`.

---

### Task 2: HTML tables

**Files:**
- Modify: `core/src/doc/html.rs`
- Test: `core/tests/doc_html.rs`

**Interfaces:**
- Consumes: Task 1's `table_or_contents`, `CellBlocks`, `Align`, `TableBudget`.
- Produces: `html_to_doc` unchanged in signature. One `TableBudget::page()` to a conversion.

- [ ] **Step 1: Write the failing tests** (a new section in `doc_html.rs`; `tables_flatten_to_one_paragraph_per_cell` is replaced by the first two):

```rust
#[test] fn a_table_of_text_becomes_a_table()
    // <table><thead><tr><th>h</th><th>k</th></tr></thead><tbody><tr><td>a</td><td><b>b</b></td></tr></tbody></table>
    // → one table: row 0 two tableHeader, row 1 two tableCell; "b" is bold
#[test] fn a_table_with_one_column_or_one_row_is_read_as_its_contents()   // the old test's input with one th → paragraphs h, a, b
#[test] fn a_table_holding_a_picture_is_read_as_its_contents_and_keeps_the_picture()
#[test] fn a_table_holding_a_table_is_read_as_its_contents_and_the_inner_one_is_a_table()
#[test] fn a_table_marked_for_layout_is_read_as_its_contents()            // role="presentation", role="NONE"
#[test] fn merged_cells_are_undone()
    // <tr><td colspan=2>a</td><td rowspan=2>b</td></tr><tr><td>c</td><td>d</td></tr> → rows [a,"",b], [c,d,""]
#[test] fn a_span_made_to_do_harm_is_clipped()                            // colspan="100000" rowspan="65534": no more than 50 columns, 2 rows, returns at once
#[test] fn a_cells_alignment_comes_from_align_or_text_align()             // align="RIGHT" → right; style="text-align: center" → center; justify → none
#[test] fn blocks_in_a_cell_become_lines_of_it()                          // <td><p>one</p><ul><li>two</li></ul></td> → "one", break, "• two"
#[test] fn a_caption_goes_before_the_table()
#[test] fn hostile_content_in_a_cell_is_still_filtered()                  // <td><a href="javascript:x">t</a><script>…</script></td> → text "t", no link
#[test] fn a_table_past_the_pages_allowance_is_cut_and_says_so()          // 5,001 rows of 2 → 5,000 rows and "Row 5,001 of the table was left out. …"
```

- [ ] **Step 2: Run** `cargo test --test doc_html`. Expected: the new tests fail (paragraphs where a table is expected).
- [ ] **Step 3: Implement.** `Converter` gains `budget: RefCell<TableBudget>`. In `convert_element`, a `"table"` arm before the containers: rows are the `tr` children of the table and of its `thead`, `tbody`, `tfoot`, in document order; cells are their `td` and `th` children; each cell's blocks are `container_blocks`. `for_layout` is true for a `role` of `presentation` or `none`, or when any descendant element of the table is a `table`. `colspan` is clipped to `MAX_COLUMNS`, `rowspan` to the rows that remain. A `caption` child's blocks are emitted first. The result goes out as `Item::Break`, the blocks, `Item::Break`.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): an HTML table of text comes in as a table`.

---

### Task 3: Markdown tables

**Files:**
- Modify: `core/src/doc/markdown.rs`
- Test: `core/tests/doc_markdown.rs`

- [ ] **Step 1: Write the failing tests** (`tables_keep_their_text` is replaced by the first):

```rust
#[test] fn a_markdown_table_comes_in_as_a_table_with_its_alignment()
    // "| a | b |\n|:--|--:|\n| c | d |\n" → table; row 0 tableHeader, align left and right; row 1 tableCell, same aligns
#[test] fn a_table_is_written_as_a_pipe_table() {
    // header row a,b (b right-aligned), body c,d →
    assert_eq!(markdown, "| a | b |\n| --- | ---: |\n| c | d |\n");
}
#[test] fn a_pipe_and_a_line_break_in_a_cell_are_written_so_they_come_back()
    // cell text "x|y", hardBreak, "z" → `x\|y<br>z`; converting the Markdown back gives the same cell
#[test] fn a_table_with_no_header_row_is_written_with_its_first_row_as_one()
#[test] fn marks_and_links_in_a_cell_are_written()         // **bold**, [t](https://e.com)
#[test] fn a_table_round_trips()                           // doc → Markdown → doc: same rows, kinds and aligns (first row header)
```

- [ ] **Step 2: Run** `cargo test --test doc_markdown`. Expected: the new tests fail.
- [ ] **Step 3: Implement** a `"table"` arm in `block()`: each row `| cell | cell |`; after the first row the alignment row, `---`, `:---`, `:---:` or `---:` from the first row's cells; a cell is `inline()` of its paragraph with `|` written `\|` and a line break `<br>`; an empty cell is one space.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): tables in Markdown, in and out`.

---

### Task 4: The zip container

**Files:**
- Create: `core/src/formats/mod.rs`, `core/src/formats/zip.rs`, `core/tests/support/office.rs`
- Modify: `core/Cargo.toml` (`miniz_oxide = { version = "0.9", default-features = false, features = ["with-alloc"] }`, `roxmltree = "0.21"`), `core/src/lib.rs` (`pub mod formats;`), `core/tests/support/mod.rs` (`pub mod office;`)
- Test: `core/tests/formats_zip.rs` (new)

**Interfaces:**
- Produces, in `heracles_core::formats`:
  - `pub const MAX_FILE_BYTES: u64 = 256 * 1024 * 1024;` `pub const MAX_PART_BYTES: usize = 64 * 1024 * 1024;`
  - `pub enum ReadError { TooLarge, NotThisKind(&'static str), Damaged(String) }` with `Display`: `too large to import`; `not {0}, or protected with a password` (the argument is `a Word document`, `an Excel workbook`); `the file is damaged: {0}`. `impl From<ReadError> for CoreError` gives `CoreError::Invalid(message)`.
  - `pub struct Pages { pub document: Document, pub children: Vec<(String, Document)> }`.
  - `zip::Archive<'a>`: `pub fn open(bytes: &'a [u8]) -> Result<Archive<'a>, ReadError>`; `pub fn names(&self) -> impl Iterator<Item = &str>`; `pub fn read(&self, name: &str) -> Result<Option<Vec<u8>>, ReadError>`, where a name is matched without regard to case, with `\` taken as `/` and a leading `/` dropped. `None` when there is no such part.
- In `support::office`: `pub fn zip(parts: &[(&str, &[u8])]) -> Vec<u8>` (stored) and `pub fn zip_deflated(parts: &[(&str, &[u8])]) -> Vec<u8>`.

- [ ] **Step 1: Write the failing tests** in `core/tests/formats_zip.rs`:

```rust
#[test] fn a_stored_part_and_a_deflated_part_are_read_back()
#[test] fn a_part_is_found_whatever_the_case_or_the_slash()     // "Word\\Document.xml" read as "word/document.xml"
#[test] fn a_part_that_is_not_there_is_none()
#[test] fn what_is_not_a_zip_is_refused()                       // b"hello", empty, an OLE header → Err(Damaged or NotThisKind), no panic
#[test] fn a_directory_that_lies_is_refused_not_trusted() {
    // Review Focus 3. From a good archive, patch one field at a time and expect Err, never a panic:
    // the directory's offset past the end; an entry's local offset past the end; its packed size past the end;
    // an entry count of 60,000 in a 200-byte file; a stated size of 10 for a part that unpacks to 1,000.
}
#[test] fn a_part_that_unpacks_past_the_limit_is_too_large()    // Archive::read_within(name, 1_000) on a 2,000-byte part → Err(TooLarge)
#[test] fn an_encrypted_part_or_an_unknown_packing_is_refused() // flag bit 0 set; method 9
#[test] fn the_64_bit_directory_is_read()                       // an archive written with a zip64 end record and locator
```

- [ ] **Step 2: Run** `cargo test --test formats_zip`. Expected: does not compile.
- [ ] **Step 3: Implement.** Find the end record by its signature in the last 65,557 bytes, and the zip64 locator before it when a count or offset is all ones. Read the directory entries (at most 65,536 of them, each bounds-checked with `get`). `read` takes sizes and method from the directory, skips the local header by its own name and extra lengths, and inflates with `miniz_oxide::inflate::decompress_to_vec_with_limit` against `MAX_PART_BYTES` (`read_within(name, limit)` is the same with a limit given, `pub`, for the test). The unpacked length must equal the stated one, and the CRC-32 must match. Methods 0 and 8 only.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): read the zip container Word and Excel files come in`.

---

### Task 5: CSV

**Files:**
- Create: `core/src/formats/csv.rs`
- Test: `core/tests/formats_csv.rs` (new)

**Interfaces:**
- Consumes: Task 1.
- Produces: `pub fn decode_text(bytes: &[u8]) -> String`; `pub fn sniff_separator(text: &str) -> char`; `pub fn parse(text: &str, separator: char, keep: usize) -> (Vec<Vec<String>>, usize)` (the rows kept, and how many rows there are); `pub fn csv_to_doc(bytes: &[u8], extension: &str) -> Document`.

- [ ] **Step 1: Write the failing tests:**

```rust
#[test] fn fields_rows_and_quotes()            // a,"b,c","d ""e"""\r\nf,,g → [["a","b,c","d \"e\""],["f","","g"]]
#[test] fn a_line_break_in_a_quoted_field_stays_in_the_cell()   // and becomes a hardBreak in the document
#[test] fn every_kind_of_line_end()            // \n, \r\n and a lone \r each end a row; empty lines at the end are dropped
#[test] fn a_quote_that_never_closes_reads_to_the_end_and_stops()  // Review Focus 5: "a,\"b\nc" → [["a","b\nc"]], returns
#[test] fn a_file_that_ends_mid_field_keeps_the_field()
#[test] fn the_separator_is_found_from_the_first_lines()        // ; and \t and | files; a file with none of them → ','
#[test] fn a_comma_inside_quotes_does_not_vote()                // "a,b";"c,d" → ';'
#[test] fn tsv_and_tab_are_tabs_whatever_they_hold()            // csv_to_doc(b"a,b\tc", "tsv") → cells "a,b" and "c"
#[test] fn the_text_is_utf8_utf16_or_windows_1252()             // BOM dropped; FF FE …; b"caf\xe9" → "café"; b"\x80" → "€"
#[test] fn the_page_holds_one_table_whose_first_row_is_a_header()
#[test] fn rows_past_the_allowance_are_counted_but_not_kept()   // 6,000 rows of 2 → 5,000 rows, "Rows 5,001 to 6,000 of the file were left out. …"
#[test] fn an_empty_file_is_an_empty_page()
```

- [ ] **Step 2: Run** `cargo test --test formats_csv`. Expected: does not compile.
- [ ] **Step 3: Implement.** `sniff_separator` reads the first ten rows with each of `,` `;` `\t` `|` and takes the one whose most common field count, above one, covers the most rows; ties go to the earlier in that order. `csv_to_doc` keeps at most `PAGE_CELLS` rows. Bytes that are not UTF-8 are mapped one for one as Windows-1252.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): read CSV and TSV`.

---

### Task 6: Excel's number formats

**Files:**
- Create: `core/src/formats/numfmt.rs`
- Test: `core/tests/formats_numfmt.rs` (new)

**Interfaces:**
- Produces: `pub fn builtin_format(id: u32) -> Option<&'static str>`; `pub fn is_date_format(code: &str) -> bool`; `pub fn format_value(value: f64, code: &str, date1904: bool) -> String`.

- [ ] **Step 1: Write the failing tests.** One table-driven test per group, each row `(value, code, expected)`:

```rust
// numbers
(0.075, "0.0%", "7.5%"), (1234.5, "#,##0.00", "1,234.50"), (1234.5, "\"$\"#,##0.00", "$1,234.50"),
(-1234.5, "#,##0.00;(#,##0.00)", "(1,234.50)"), (-5.0, "0.00", "-5.00"), (0.0, "0;-0;\"zero\"", "zero"),
(1234567.0, "0.0,,", "1.2"), (12345.0, "0.00E+00", "1.23E+04"), (1.5, "[Red]0.00", "1.50"),
(1234.5, "[$€-407]#,##0.00", "€1,234.50"), (5.0, "_(* #,##0.00_)", "5.00"), (7.0, "000", "007"), (0.5, "#.##", ".5"),
// Review Focus 1: the rounding edge
(0.5, "0", "1"), (2.5, "0", "3"), (-2.5, "0", "-3"), (1.005, "0.00", "1.01"), (0.285, "0.00", "0.29"),
// General
(3.0, "General", "3"), (0.1 + 0.2, "General", "0.3"), (1e21, "General", "1E+21"), (-0.5, "General", "-0.5"),
// what cannot be followed gives the plain number
(0.5, "# ?/?", "0.5"), (5.0, "[>100]0;0.0", "5"),
// dates and times (46368 is 2026-12-12)
(46368.0, "yyyy-mm-dd", "2026-12-12"), (46368.75, "d mmm yy h:mm AM/PM", "12 Dec 26 6:00 PM"),
(46368.0, "dddd, mmmm d, yyyy", "Saturday, December 12, 2026"), (0.5, "h:mm", "12:00"), (1.5, "[h]:mm:ss", "36:00:00"),
(46368.5, "mm/dd/yy hh:mm", "12/12/26 12:00"), (0.000011574, "mm:ss", "00:01"),
(59.0, "yyyy-mm-dd", "1900-02-28"), (60.0, "yyyy-mm-dd", "1900-02-29"), (61.0, "yyyy-mm-dd", "1900-03-01"),
// built in
builtin_format(14) == Some("m/d/yyyy") and format_value(46368.0, "m/d/yyyy", false) == "12/12/2026"
builtin_format(9) == Some("0%"), (22) == Some("m/d/yyyy h:mm"), (49) == Some("@"), (0) == Some("General"), (200) == None
format_value(0.0, "yyyy-mm-dd", true) == "1904-01-01"
is_date_format("yyyy-mm-dd"), is_date_format("[h]:mm"), !is_date_format("0.00"), !is_date_format("\"day\" 0"), !is_date_format("General")
```

- [ ] **Step 2: Run** `cargo test --test formats_numfmt`. Expected: does not compile.
- [ ] **Step 3: Implement.** Split the code into sections at `;` outside quotes and brackets: one section is for everything; two are for zero-and-above and below; three add zero; a section for a negative is given the number without its sign. Strip `[Colour]`; keep the text of `[$text-locale]`; a `[` condition gives General. A section with `y`, `d`, `h`, `s`, or `m` outside quotes is a date. `m` and `mm` are minutes when the letter group before them is `h` or the one after is `s`. Hours are of twelve when the section has `AM/PM` or `A/P`. Month and day names are English. Rounding is half away from zero on `value * 10^places * (1.0 + 4.0 * f64::EPSILON)`. Serial 60 is shown as `1900-02-29`; from 61 a serial is days since 1899-12-30; below 60, since 1899-12-31. The result is trimmed. Built-in ids: 0 to 4, 9 to 22, 37 to 40, 45 to 49, and 5 to 8 and 41 to 44 as Excel's United States forms.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): show a number as Excel's format says`.

---

### Task 7: Excel workbooks

**Files:**
- Create: `core/src/formats/xlsx.rs`
- Modify: `core/tests/support/office.rs`
- Test: `core/tests/formats_xlsx.rs` (new)

**Interfaces:**
- Consumes: Tasks 1, 4, 6.
- Produces: `pub struct Sheet { pub name: String, pub rows: Vec<Vec<Cell>>, pub total_rows: usize }`; `pub fn read_workbook(bytes: &[u8]) -> Result<Vec<Sheet>, ReadError>` (sheets that are not hidden and not empty, in the workbook's order); `pub fn xlsx_pages(bytes: &[u8]) -> Result<Pages, ReadError>`.
- In `support::office`: `pub struct Xlsx` built with `Xlsx::new()`, `.sheet(name, sheet_data_xml)`, `.hidden_sheet(name, xml)`, `.shared(&[&str])`, `.formats(&[(u32, &str)], cell_xfs: &[u32])`, `.date1904()`, `.part(name, bytes)`, `.build() -> Vec<u8>`. It writes `[Content_Types].xml`, `xl/workbook.xml`, its rels, `xl/sharedStrings.xml`, `xl/styles.xml` and `xl/worksheets/sheetN.xml`.

- [ ] **Step 1: Write the failing tests:**

```rust
#[test] fn cells_come_in_by_their_references()        // <c r="B2"> lands in column 2 of row 2; the table starts at the first used cell
#[test] fn shared_inline_and_formula_strings()        // t="s", t="inlineStr", t="str"
#[test] fn a_number_is_shown_as_its_format_says()     // s → cellXfs → numFmtId 10 → "7.50%"; a custom id 164 "yyyy-mm-dd" → "2026-12-12"
#[test] fn a_formula_comes_in_as_its_last_result()    // <c><f>SUM(A1:A2)</f><v>3</v></c> → "3"; <f> with no <v> → empty
#[test] fn numbers_are_right_booleans_centred_text_left()  // align Some(Right) / Some(Center) / None; t="b" → "TRUE"; t="e" → "#DIV/0!"
#[test] fn the_first_row_is_a_header_row()
#[test] fn a_merged_cell_keeps_its_value_in_the_first_cell()
#[test] fn hidden_and_empty_sheets_are_left_out_and_hidden_rows_come_in()
#[test] fn a_cells_link_is_a_link_on_its_text()       // <hyperlink ref="A1" r:id="rId1"/> with an External https target; a javascript: target is no link
#[test] fn a_workbook_with_one_sheet_gets_no_heading_and_one_with_two_gets_one_each()   // heading level 2, the sheet's name
#[test] fn sheets_past_a_pages_allowance_become_pages_of_their_own()
    // two sheets of 3,000 rows x 2: Pages.document is an empty page, children are [("First", …), ("Second", …)], each a whole table
#[test] fn one_sheet_past_the_allowance_is_cut_and_says_so()   // "… of the sheet were left out. …"
#[test] fn an_index_that_points_nowhere_is_an_empty_cell()    // t="s" with <v>99</v>; s="99"; no sharedStrings part at all
#[test] fn what_is_not_a_workbook_is_refused()         // a zip without xl/workbook.xml → NotThisKind("an Excel workbook"); not a zip → the same
#[test] fn a_date_in_the_1904_system()
#[test] fn xml_with_a_document_type_is_refused()       // <!DOCTYPE …> in a sheet → Err(Damaged), nothing expanded
```

- [ ] **Step 2: Run** `cargo test --test formats_xlsx`. Expected: does not compile.
- [ ] **Step 3: Implement.** Sheets come from `xl/workbook.xml` (`name`, `r:id`, `state`) through `xl/_rels/workbook.xml.rels`; a target is under `xl/` unless it starts with `/`. A cell without `r` follows the one before. A row is kept only while `rows.len() < PAGE_CELLS`; the rest are counted. `xlsx_pages`: when the sheets' cells together are at most `PAGE_CELLS`, one document (a heading and `table_blocks(…, "sheet")` for each, one budget); otherwise a child for each sheet, named for it (`Sheet N` when the name is blank), each with a budget of its own. XML is parsed with `roxmltree::Document::parse`, which refuses a DTD.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): read Excel workbooks`.

---

### Task 8: Word documents

**Files:**
- Create: `core/src/formats/docx.rs`
- Modify: `core/tests/support/office.rs`
- Test: `core/tests/formats_docx.rs` (new)

**Interfaces:**
- Consumes: Tasks 1, 4.
- Produces: `pub fn docx_to_doc(bytes: &[u8], store_image: &mut dyn FnMut(&[u8], &str) -> Option<String>) -> Result<Document, ReadError>`. The closure is given a picture's bytes and MIME type and answers the address to store, or `None` to leave the picture out.
- In `support::office`: `pub struct Docx` with `Docx::new(body_xml)`, `.styles(xml)`, `.numbering(xml)`, `.footnotes(xml)`, `.endnotes(xml)`, `.rel(id, target, external: bool)`, `.part(name, bytes)`, `.build()`. `body_xml` goes inside `<w:body>`, with the `w`, `r`, `a`, `wp`, `v`, `mc` prefixes declared.

- [ ] **Step 1: Write the failing tests:**

```rust
#[test] fn paragraphs_and_headings_by_style_name()     // styles named "Title", "heading 1", "heading 6" → levels 1, 1, 4; "Normal" → paragraph
#[test] fn marks_from_the_run_and_from_its_style()     // <w:b/>, <w:i w:val="0"/>, <w:u w:val="single"/>, <w:u w:val="none"/>, <w:strike/>, a character style that is bold
#[test] fn a_heading_takes_no_bold_from_its_style()
#[test] fn a_link_to_the_web_is_a_link_and_one_into_the_document_keeps_its_text()   // r:id External https; w:anchor; a javascript: target
#[test] fn a_field_that_is_a_link()                    // fldSimple and begin/instrText/separate/end with HYPERLINK "https://e.com"
#[test] fn a_field_shows_what_it_last_showed()         // instrText is not text
#[test] fn lists_by_the_numbering_definitions()        // numFmt bullet → bulletList; decimal → orderedList with its start; ilvl 1 nests in the item before
#[test] fn a_list_from_the_paragraphs_style()          // numPr in the style, none on the paragraph
#[test] fn a_table_of_text_is_a_table()                // tblHeader on the first row → header cells; gridSpan 2 → the cell and an empty one; vMerge continue → empty
#[test] fn a_table_holding_a_picture_or_a_table_is_read_as_its_contents()
#[test] fn a_picture_comes_into_the_image_store()      // a:blip r:embed → the closure gets the part's bytes and "image/png"; alt from wp:docPr descr
#[test] fn a_picture_in_the_middle_of_a_paragraph_splits_it()
#[test] fn a_picture_the_file_only_points_to_is_left_out()   // r:link, or an External target: the closure is never called and no image node is made
#[test] fn a_picture_the_app_cannot_show_is_left_out() // media/image1.emf
#[test] fn line_breaks_tabs_and_page_breaks()          // w:br → hardBreak; w:tab → "\t"; w:br w:type="page" → nothing
#[test] fn a_text_box_comes_after_its_paragraph_once() // mc:AlternateContent with Choice and Fallback holding the same box: its text appears once
#[test] fn footnotes_and_endnotes_are_numbered_and_listed_at_the_end()   // "[1]" in the text; then horizontalRule and an orderedList
#[test] fn tracked_changes_as_if_accepted()            // w:ins kept, w:del left out
#[test] fn several_empty_paragraphs_in_a_row_are_one()
#[test] fn what_is_not_a_word_document_is_refused()    // NotThisKind("a Word document")
#[test] fn a_document_nested_past_all_reason_is_read_without_a_crash()   // 5,000 w:sdt inside each other: Ok
```

- [ ] **Step 2: Run** `cargo test --test formats_docx`. Expected: does not compile.
- [ ] **Step 3: Implement.** The main part is the `officeDocument` relationship of `_rels/.rels`, `word/document.xml` when there is none. A style's properties follow `basedOn`, at most twenty deep. A heading is a style named `title` or `heading N`, or an `outlineLvl`. Inside `mc:AlternateContent` take `mc:Fallback` when there is one, otherwise the first `mc:Choice`. A table is `table_or_contents(…, for_layout: a cell holds a w:tbl, …, "table")`. Picture types are the core's `IMAGE_TYPES`, by the part's extension. Elements are followed at most 200 deep; deeper, only the text is taken. One `TableBudget::page()` to a document, and `limit_depth()` at the end.
- [ ] **Step 4: Run** `cargo test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): read Word documents`.

---

### Task 9: import_file reads them

**Files:**
- Modify: `core/src/transfer.rs`, `core/src/ffi.rs` (the comment on `import_file`), `core/src/lib.rs`
- Test: `core/tests/import_export.rs`, `macos/Tests/HeraclesCoreTests/BindingTests.swift`

**Interfaces:**
- Consumes: Tasks 5, 7, 8.
- Produces: `#[uniffi::export] pub fn import_extensions() -> Vec<String>`, in this order: `md, markdown, mdown, mkd, mkdn, txt, html, htm, docx, xlsx, xlsm, csv, tsv, tab`. In Swift: `importExtensions() -> [String]`.

- [ ] **Step 1: Write the failing tests** in `import_export.rs`:

```rust
#[test] fn a_csv_file_becomes_a_page_with_a_table()            // title from the file's name; blocks[0].type == "table"; search finds a cell's word
#[test] fn an_excel_file_becomes_a_page()                       // .XLSX in capitals too
#[test] fn a_workbook_too_big_for_a_page_becomes_a_page_with_a_page_for_each_sheet()
    // the note returned is named for the file; list_notes shows two pages under it, named for the sheets, in order
#[test] fn a_word_file_becomes_a_page_and_its_picture_is_in_the_image_store()   // the image block's src starts "heracles-image://"; get_image finds it
#[test] fn a_file_that_is_not_what_its_name_says_is_refused_with_a_reason()     // "notes.docx" holding text → CoreError::Invalid, message "not a Word document, or protected with a password"; no note is made
#[test] fn the_extensions_the_core_reads()                      // import_extensions() == the list above
#[test] fn any_other_extension_is_still_read_as_markdown()
```

and in `BindingTests.swift`: `@Test func theExtensionsACorImportsCross()`, expecting `importExtensions().contains("xlsx")` and `.first == "md"`.

- [ ] **Step 2: Run** `cargo test --test import_export`. Expected: the new tests fail.
- [ ] **Step 3: Implement.** For `docx`, `xlsx`, `xlsm`, `csv`, `tsv`, `tab` the file's length is checked against `MAX_FILE_BYTES` before it is read. The Word reader's closure is `|bytes, mime| self.store_image(bytes, mime).ok().map(|image| image.url)`. `Pages` with children: the parent page is made first, then each child under it, and the parent is what is returned. Every document gets `ensure_block_ids()`.
- [ ] **Step 4: Run** `cargo test`, then `macos/build-core.sh --host-only`, then `DEVELOPER_DIR=… swift test --package-path macos --filter BindingTests`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(core): import Word, Excel and CSV files`.

---

### Task 10: Table blocks in the editor's model

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/EditorBlock.swift`, `macos/Tests/HeraclesAppTests/EditorTestSupport.swift`
- Test: `macos/Tests/HeraclesAppTests/EditorBlockTests.swift`

**Interfaces:**
- Produces:
  - `Block.Kind` gains `table`, `tableRow`, `tableCell`. `isContainer` is true for `table` and `tableRow`; `hasText` for `tableCell`.
  - `public struct TableSettings: Equatable, Sendable { public var headerRow = false; public var headerColumn = false; public var widths: [Double?] = [] }` and `public var table: TableSettings?` on `Block`, set only on a table.
  - `public enum CellAlign: String, Sendable { case left, center, right }`, `public var align: CellAlign?` on `Block` (the `align` attribute), and `public var isHeader: Bool` on `Block`, which is not stored: `refreshTables()` sets it on every cell from its table's switches.
  - `mutating func refreshTables()` on `EditorDocument`: sets `isHeader`, and makes `widths` as long as the table is wide.
  - Test support: `func table(_ id: String, header: Bool = false, _ rows: [[String]]) -> Block` (row ids `<id>r0`…, cell ids `<id>r0c0`…), and `outline` prints `table#t`, `row#tr0`, `cell#tr0c0 Text` (`head#…` for a header cell).

- [ ] **Step 1: Write the failing tests** in `EditorBlockTests.swift`:

```swift
@Test func aStoredTableIsReadAsRowsOfCells()
    // the spec's example → "table#t\n  row#n1\n    head#a Item\n    head#b\n  row#n2\n    cell#c Tent\n    cell#d 1"
    // table.table == TableSettings(headerRow: true, headerColumn: false, widths: [180, nil]); the second column's cells have align .right
@Test func aTableIsWrittenBackAsItWasStored()             // sameJSON(read(stored).json, stored), for the spec's example
@Test func aCellsAttributesAreWrittenOnlyWhenSet()         // a plain cell has no "attrs"; colspan and rowspan never appear
@Test func severalParagraphsInACellAreOneTextWithLineBreaks()
@Test func shortRowsArePaddedWhenRead()
@Test func theHeaderColumnSwitchIsReadFromEveryRowsFirstCell()
@Test func aTableWithAMergedCellOrABlockInACellIsKeptAsStored()   // colspan 2; a bulletList in a cell → "unknown#…", and written back unchanged
@Test func theTableWithARowOfNoCellsIsStillUnknown()       // the existing test's input: unchanged behaviour
@Test func anAttributeThisEditorDoesNotKnowSurvivesOnATableARowAndACell()
```

- [ ] **Step 2: Run** `swift test --filter EditorBlockTests`. Expected: does not compile (`table` helper, `.table`).
- [ ] **Step 3: Implement.** Reading: a `table` node is a table when it has rows, every row is a `tableRow` with cells, every cell is a `tableCell` or `tableHeader` whose `colspan` and `rowspan` are absent or 1 and whose content is paragraphs only. The cell's id is its first paragraph's `blockId`. `headerRow` is on when every cell of row 0 is a header; `headerColumn` when the table has more than one row and every row's first cell is one. Widths come from row 0's `colwidth`. Writing: the cell's type comes from the two switches and its place, `colwidth` from `widths`. `BlockView.viewClass` maps the three kinds to `UnknownBlockView` for now, so the app still builds.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): the editor's model reads and writes tables`.

---

### Task 11: The rules that keep a table whole

**Files:**
- Create: `macos/Sources/HeraclesApp/Editor/EditorDocument+Tables.swift`
- Modify: `EditorDocument+Editing.swift`, `EditorDocument+Tree.swift`, `BlockEditorController.swift` (`stops(in:)` only)
- Test: `macos/Tests/HeraclesAppTests/EditorTableModelTests.swift` (new)

**Interfaces:**
- Produces, on `EditorDocument`:
  - `public struct CellPlace: Equatable, Sendable { public var table: String; public var row: Int; public var column: Int }`
  - `public func cellPlace(of id: String) -> CellPlace?`
  - `public func tableID(holding id: String) -> String?` (for a table, a row or a cell)
  - `public func whole(_ ids: [String]) -> [String]`: rows and cells become their tables; order kept; no id twice.
  - `public func stops(inside ids: [String]) -> [String]`: the caret's stops in or under those blocks, in order, in one walk of the tree.
  - `public static func tabSeparated(_ table: Block) -> String`
  - `BlockTarget` gains `.table`.

- [ ] **Step 1: Write the failing tests** (`T` is `table("t", header: true, [["A","B"],["C","D"]])` between paragraphs `p#a Above` and `p#z Below`):

```swift
// what an edit must not do to a cell
@Test func returnDoesNotSplitACell()                    // split("tr0c0", …) → .none, outline unchanged
@Test func backspaceAtTheStartOfACellDoesNothing()      // deleteBackward(atStartOf: "tr1c0") == nil
@Test func forwardDeleteAtTheEndOfACellDoesNothing()
@Test func backspaceFromTheBlockAfterATableSelectsTheTable()      // deleteBackward(atStartOf: "z") → "[t]", text untouched
@Test func backspaceFromAnEmptyBlockAfterATableRemovesTheBlockAndSelectsTheTable()
@Test func forwardDeleteFromTheBlockBeforeATableSelectsTheTable()
@Test func aCellIsNotTurnedIntoAnotherKindOfBlock()     // turn("tr0c0", into: .heading(1)) changes nothing
@Test func aCellIsNotIndented()
// whole tables only
@Test func rowsAndCellsStandForTheirTable()             // whole(["a", "tr0c0", "tr1", "t"]) == ["a", "t"]
@Test func aSelectionThatReachesIntoATableTakesAllOfIt()   // blocks(from: "a", to: "tr0c1") == ["a", "t"]; (from: "tr0c0", to: "tr1c1") == ["t"]; (from: "tr1c0", to: "z") == ["t", "z"]
@Test func removingACellRemovesItsTable()               // remove(["tr0c0"]) → "p#a Above\np#z Below"
@Test func aRowOrACellIsNeverMovedAndADropOnOneLandsByTheTable()   // move(["tr0"], …) == false; move(["a"], to: .after("tr0c0")) puts a after the table
@Test func aTableMovesAndDuplicatesWhole()              // duplicate("t"): new ids throughout, same text
// paste
@Test func aPasteIntoACellIsItsText()                   // paste([p "x", bullet "y"], at tr0c0|1) → cell text "Ax⏎yB"... caret after; a pasted table gives its cells, tab between, line break between rows
@Test func aPasteOverASelectedTableTakesItsPlace()
// keeping it whole
@Test func aTableIsMadeWholeAfterAnEdit()               // normalize: a short row is padded with new cells; a table with no rows goes; a row outside a table and a cell outside a row become paragraphs of their text
@Test func theHeaderSwitchesReachTheCells()             // refreshTables via normalize: isHeader on row 0 only
// the caret
@Test func theCaretStopsAtCellsInReadingOrder()         // stops ids == ["a","tr0c0","tr0c1","tr1c0","tr1c1","z"]
@Test func aTableInAClosedToggleIsNotAStop()
@Test func stopsInsideAnswersAsBeforeAndInOneWalk()     // equal to the old filter on four sample documents; 20,000 paragraphs in under a second
// text
@Test func aTableAsPlainText()                          // lines: "| A | B |", "| --- | --- |", "| C | D |"; tabSeparated: "A\tB\nC\tD"
@Test func slashTableOnAnEmptyLineTakesItsPlace()       // turn("e", into: .table): 3 rows of 3, headerRow on, selection "n?|0" in the first cell; on a line with text the table goes below
```

- [ ] **Step 2: Run** `swift test --filter EditorTableModelTests`. Expected: does not compile.
- [ ] **Step 3: Implement.** In `tidy()`: a table keeps its rows that have cells, and goes when none do; a cell's children are dropped; a row outside a table gives its cells, and a cell outside a row is a paragraph with its text. `normalize(ids:)` pads rows after `tidy()` and calls `refreshTables()`. `remove`, `move`, `duplicate` and the `.blocks` case of `paste` take `whole(…)` first; `move` refuses a row or a cell and retargets a drop on one to its table. `blocks(from:to:)` selects a table when any of its cells is in the range and never looks inside. `turn(_, into: .table)` follows the rule the divider has. The controller's `stops(in:)` becomes `document.stops(inside:)`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass, the existing editor tests unchanged.
- [ ] **Step 5: Commit** `feat(macos): edits keep a table whole`.

---

### Task 12: What is done to a table

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/EditorDocument+Tables.swift`
- Test: `macos/Tests/HeraclesAppTests/EditorTableModelTests.swift`

**Interfaces:**
- Produces, on `EditorDocument`:
  - `public static func newTable(rows: Int, columns: Int, ids: inout BlockIDs) -> Block` (header row on, no widths)
  - `public func tableSize(_ table: String) -> (rows: Int, columns: Int)?`
  - `public func cell(in table: String, row: Int, column: Int) -> Block?`
  - `public enum CellStep: Sendable { case next, previous, up, down }` and `public func cell(from id: String, _ step: CellStep) -> Block?` (`nil` at the table's edge)
  - `@discardableResult public mutating func insertRow(in table: String, at index: Int, ids: inout BlockIDs) -> Bool`, and the same shape for `insertColumn`, `removeRow`, `removeColumn`
  - `@discardableResult public mutating func moveRow(in table: String, from: Int, to: Int) -> Bool`, `moveColumn` likewise
  - `public mutating func setHeaderRow(_ on: Bool, in table: String)`, `setHeaderColumn`
  - `public mutating func alignColumn(_ column: Int, _ align: CellAlign?, in table: String)`
  - `public mutating func setColumnWidths(_ widths: [Double?], in table: String)`
  - `public mutating func convertToText(_ table: String, ids: inout BlockIDs) -> EditorSelection?`

- [ ] **Step 1: Write the failing tests:**

```swift
@Test func aRowIsAddedAtAPlaceAndTakesItsColumnsAlignment()
@Test func aColumnIsAddedAtAPlaceAndTakesAWidthWhenItsNeighbourHasOne()   // widths [100, 200] + column at 1 → [100, 100, 200]; [nil, nil] → [nil, nil, nil]
@Test func removingARowOrAColumn()                      // and its width goes with a column
@Test func removingTheLastRowOrColumnRemovesTheTable()
@Test func rowsAndColumnsMove()                         // moveRow(from: 0, to: 1): the header switch stays with the place, not the row
@Test func aMoveToWhereItIsOrOffTheTableChangesNothing()   // returns false
@Test func theHeaderSwitches()                          // setHeaderRow(false): no cell isHeader; setHeaderColumn(true): column 0 is
@Test func aColumnIsAligned()                           // every cell of it; nil clears the attribute
@Test func widthsAreSetAndCleared()
@Test func aTableBecomesText()                          // [["A",""],["C","D"]] → "p#tr0c0 A\np#tr1c0 C\np#tr1c1 D", selection "tr0c0|0"; marks kept; all empty → one empty paragraph
@Test func fromCellToCell()                             // .next from the last cell of a row is the first of the next; from the last cell nil; .up from row 0 nil; .down keeps the column
@Test func outOfRangePlacesAreClampedForAddingAndRefusedForTheRest()
```

- [ ] **Step 2: Run** `swift test --filter EditorTableModelTests`. Expected: does not compile.
- [ ] **Step 3: Implement.** Each ends with `normalize(ids:)` or `refreshTables()`, so headers and widths follow.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): rows, columns, headers and widths of a table`.

---

### Task 13: Widths and a cell's text

**Files:**
- Create: `macos/Sources/HeraclesApp/Editor/TableGeometry.swift`, `macos/Sources/HeraclesApp/Editor/CellTextLayout.swift`
- Modify: `macos/Sources/HeraclesApp/Editor/EditorTheme.swift`
- Test: `macos/Tests/HeraclesAppTests/TableGeometryTests.swift` (new)

**Interfaces:**
- Produces:
  - `enum TableGeometry { static let minimum: CGFloat = 80; static let maximum: CGFloat = 320; static let leastStored: CGFloat = 40; static func columnWidths(stored: [Double?], natural: [CGFloat], available: CGFloat) -> [CGFloat] }`
  - `@MainActor final class CellTextLayout { func height(of text: NSAttributedString, width: CGFloat) -> CGFloat; func naturalWidth(of text: NSAttributedString) -> CGFloat; func draw(_ text: NSAttributedString, in rect: NSRect) }` (draws into the current graphics context, flipped, from the rect's top left)
  - In `EditorTheme`: `static let cellPadding = NSSize(width: 9, height: 6)`, `static var headerColor: NSColor` (`panelColor`), `static let tableControl: CGFloat = 18`. `baseFont(for:)` gives a header cell the body size at `.semibold`. `paragraphStyle(for:)` gives a cell its `align`.

- [ ] **Step 1: Write the failing tests:**

```swift
struct TableGeometryTests {
    @Test func columnsThatSizeThemselvesShareTheRoom()        // stored [nil,nil,nil], natural [10,10,10], available 600 → [200,200,200]
    @Test func aLongColumnTakesMoreInProportion()             // natural [100,300], available 800 → [200,600]
    @Test func naturalWidthsAreHeldBetween80And320()          // natural [10,1000], available 400 → [80,320]
    @Test func aTableTooWideForTheRoomKeepsItsWidths()        // ten columns natural 200, available 600 → each 200
    @Test func storedWidthsAreKeptAndTheRestShareWhatIsLeft() // stored [150,nil,nil], natural [0,50,50], available 600 → [150,225,225]
    @Test func whenEveryWidthIsStoredNothingIsShared()        // [100,100], available 600 → [100,100]
    @Test func aStoredWidthIsNeverUnder40()
    @Test func theWidthsAreWholePointsThatAddUpToTheRoomWhenShared()   // available 601, three columns → sum 601
}
@MainActor struct CellTextLayoutTests {
    @Test func aCellIsMeasuredAsTheTextViewWouldLayItOut()
        // for "Tent", a sentence that wraps at 120, "one\ntwo", bold with an emoji, and "" :
        // layout.height(of: EditorTheme.attributedString(for: cell), width: 120) == the fittingHeight() of a BlockTextView 120 wide holding the same string
    @Test func theNaturalWidthIsTheLongestLineUnwrapped()     // "one\ntwo three" is as wide as "two three" alone, within a point
}
```

- [ ] **Step 2: Run** `swift test --filter "TableGeometryTests|CellTextLayoutTests"`. Expected: does not compile.
- [ ] **Step 3: Implement.** `CellTextLayout` keeps one `NSTextContentStorage`, `NSTextLayoutManager` and `NSTextContainer` with `lineFragmentPadding` 0, sets the string and the container's width, and reads `usageBoundsForTextContainer`; an empty string is one line of the body font. `draw` draws each layout fragment at its frame's origin. When shared, the last self-sizing column takes the rounding.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a table's column widths, and its cells' text measured as it is typed`.

---

### Task 14: The table's view

**Files:**
- Create: `macos/Sources/HeraclesApp/Editor/TableBlockView.swift`
- Modify: `BlockViews.swift` (`viewClass`), `BlockEditorView.swift`, `BlockEditorController.swift` (`syncText`, `select`, `blockUnderDrag`, `reveal`)
- Test: `macos/Tests/HeraclesAppTests/EditorTableViewTests.swift` (new)

**Interfaces:**
- Consumes: Tasks 10 to 13.
- Produces:
  - `final class TableBlockView: BlockView` with `func textView(forCell id: String) -> BlockTextView?` (puts the one text view over that cell and returns it), `func frame(ofCell id: String) -> NSRect?` (in the table view's coordinates), `func cellID(at point: NSPoint) -> String?` (the nearest cell to a point in its coordinates), `func column(nearestTo x: CGFloat) -> Int`, `func noteShown(_ cell: Block)`, `func reveal(_ cell: String)`, `var columnWidths: [CGFloat]`, `var rowHeights: [CGFloat]`, `func activateCell(at point: NSPoint) -> BlockTextView?`.
  - On `BlockEditorView`: `textView(for:)` and `frame(of:)` answer for a cell's id; `func stop(at point: NSPoint, nearest: Bool) -> String?` (the cell under the point where the block there is a table); `func noteShown(_ block: Block)`; `func tableView(holding id: String) -> TableBlockView?`.

- [ ] **Step 1: Write the failing tests** (through `EditorHarness`; `T` as in Task 11):

```swift
@MainActor struct EditorTableViewTests {
    @Test func aTableIsOneViewAndItsCellsHaveNone()           // blockView(for: "t") is TableBlockView; blockView(for: "tr0c0") == nil; the page has one BlockTextView per paragraph and none for the table until a cell is chosen
    @Test func theCaretGoesIntoACellAndTypingReachesTheDocument()
        // caret("tr1c0", 1); type("x") → cell text "Cx"; focused === text("tr1c0"); host.changes == 1; the text view's frame is inside frame(of: "tr1c0")
    @Test func oneTextViewServesEveryCell()                   // text("tr0c0") === text("tr1c1"), and its blockID follows
    @Test func aCellsFrameIsOnThePageAndRowsAreAsTallAsTheirTallestCell()   // a cell holding "one\ntwo" makes its row taller than the other
    @Test func theColumnsFillTheTextColumnWhenTheySizeThemselves()         // widths sum to the text column less EditorTheme.tableControl
    @Test func aBoldMarkAndALinkWorkInACell()                 // select a range, toggle(.bold) → the model has it and undo takes it back
    @Test func undoPutsBackACellsText()
    @Test func aTableInAColumnAToggleACalloutAndAListItemIsFoundAtAnyDepth()   // Review Focus 4: for each nesting, textView(for: cell) != nil and frame(of: cell) lies inside the container's frame
    @Test func aTableInAClosedToggleIsHidden()                // its view isHidden; opening shows it
    @Test func aNoteThatCannotBeEditedShowsItsTableAndTypesNothing()   // isEditable = false: text(cell).isEditable == false
    @Test func aPointOverACellNamesTheCell()                  // page.stop(at: centre of frame(of: "tr1c1"), nearest: true) == "tr1c1"; activateCell there returns the text view with that blockID
    @Test func aDragFromOutsideOverACellWouldSelectTheTable() // document.blocks(from: "a", to: page.stop(at: …)!) == ["a", "t"]
    @Test func aClickBesideATableSelectsIt()                  // page.mouseDown in the gutter at the table's height → selection "[t]"
    @Test func aLinkToACellRevealsIt()                        // editor.reveal("tr1c1") == true
    @Test func aTableWiderThanThePageScrollsSidewaysOnly()    // 12 columns stored at 200: the table view is no wider than the text column; its scroll view's document is 2,400 wide and has no vertical scroller
    @Test func typingInACellDoesNotLayOutTheWholeTable()      // 2,000 cells: after one typed letter, CellTextLayout was asked for one cell's height, not 2,000 (a counter on the table view)
}
```

- [ ] **Step 2: Run** `swift test --filter EditorTableViewTests`. Expected: fail (the table is an unknown block's view).
- [ ] **Step 3: Implement.** `TableBlockView` holds a `SidewaysScrollView` (no vertical scroller; a scroll more down than across goes to `nextResponder`) whose document is a `TableGridView`. The grid keeps, for each cell id, its attributed text and measurements, rebuilt only for a cell whose text, alignment or header state changed, and its heights only when the text or its column's width changed. It draws the rows that cross the dirty rect: a header's tint, the lines (`EditorTheme.ruleColor`), and each cell's text, except the cell the text view is over. `layout(width:)` gives the grid `width - EditorTheme.tableControl`. `reconcile` does not build views for a table's children; it records each cell's id against its table's view. `BlockEditorController.syncText` calls `page.noteShown(block)`; `select(.blocks(…))` takes `document.whole(…)` first; `blockUnderDrag` uses `page.stop(at:nearest:)`; `reveal` asks the table to scroll the cell into sight. A click on the grid calls `activateCell(at:)`, makes the text view first responder, and hands it the event. The grid tells accessibility it is a table (`setAccessibilityRole(.table)`) and labels itself with its size, "Table, 3 rows, 2 columns"; a cell is reached as the text view over it.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): a table is drawn by one view, with one text view for the cell being typed in`.

---

### Task 15: Keys in a cell

**Files:**
- Modify: `macos/Sources/HeraclesApp/Editor/BlockEditorController.swift`
- Test: `macos/Tests/HeraclesAppTests/EditorTableKeyTests.swift` (new)

**Interfaces:**
- Consumes: Tasks 11, 12, 14.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct EditorTableKeyTests {
    @Test func tabGoesToTheNextCellWithItsTextSelected()      // from tr0c0: selection "tr0c1|0-1"
    @Test func shiftTabGoesBackAndStopsAtTheFirstCell()
    @Test func tabInTheLastCellAddsARow()                     // 3 rows, caret in the new row's first cell, one step to undo
    @Test func returnIsANewLineInTheCell()                    // cell text "A⏎", still one cell
    @Test func upAndDownKeepTheColumn()                       // from tr0c1 down → tr1c1; from tr1c1 down → "z"; from tr0c1 up → "a"
    @Test func downIntoATableLandsInTheColumnUnderTheCaret()  // from the end of a long line above → the last column of row 0
    @Test func leftAndRightAtTheEdgesGoByReadingOrder()       // right at the end of tr0c1 → tr1c0|0; left at the start of tr0c0 → a|5
    @Test func backspaceAtTheStartOfACellDoesNothing()        // outline and selection unchanged, and it is not a step to undo
    @Test func backspaceAfterATableSelectsItAndAgainRemovesIt()
    @Test func escapeSelectsTheTable()
    @Test func shiftDownOutOfACellSelectsTheTable()
    @Test func aSlashInACellIsASlash()                        // type("/") → slashCommands.isEmpty, cell text ends "/"
    @Test func markdownAtTheStartOfACellStaysAsTyped()        // "# " and "- " stay; "**b**" becomes bold
    @Test func theFormatMenusBlocksDoNothingInACell()         // apply(.block(.heading(1))): outline unchanged, the caret still in the cell
    @Test func aPasteIntoACellIsText()                        // two paragraphs on the editor's pasteboard type → "one⏎two" in the cell
    @Test func aTablePastedFromASpreadsheetArrivesAsATable()  // host.converted is a document holding a table, the pasteboard holds HTML: pasted on an empty line, the outline has a table with new ids
    @Test func aTableCopiedAloneIsTabSeparatedText()          // select [t], copy: .string == "A\tB\nC\tD"; with a paragraph too it is the Markdown table
    @Test func undoWhileTheCaretIsInACellThatGoes()           // Review Focus 2: Tab in the last cell, type "x", undo twice → 2 rows; the selection names a block that exists; typing then changes a real block and nothing is written to the row that went
    @Test func redoBringsTheRowAndTheCaretBack()
}
```

- [ ] **Step 2: Run** `swift test --filter EditorTableKeyTests`. Expected: fail.
- [ ] **Step 3: Implement.** In `textView(_:doCommandBy:)`, after the slash menu's keys, a cell's keys are answered first: `insertNewline` types `\n`; `insertTab` and `insertBacktab` use `cell(from:_:)`, and Tab in the last cell is `insertRow` at the end in one `edit`; `moveUp` and `moveDown`, on the first and last line, use `.up` and `.down`, and at the table's edge go to the stop before its first cell or after its last. `moveCaret` into a table from outside picks the column with `tableView(holding:)?.column(nearestTo:)`. The slash menu does not open in a cell, and `turnCurrentBlock` does nothing there. The text view is told the cell is gone when `configure` finds its cell missing: it is hidden, its `blockID` emptied, and typing into it is refused by `shouldChangeTextIn`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): Tab, Return and the arrow keys in a table`.

---

### Task 16: Making a table, and its menus

**Files:**
- Modify: `BlockEditorView.swift` (`SlashCommand.all`), `BlockEditorController.swift`, `TableBlockView.swift`, `Commands.swift`, `EditorCoordinator.swift`, `Workspace.swift`, `NoteDetailView.swift`
- Test: `macos/Tests/HeraclesAppTests/EditorTableMenuTests.swift` (new), `SlashMenuTests.swift`

**Interfaces:**
- Produces:
  - `enum TableCommand: Hashable, Sendable { case insertTable, rowAbove, rowBelow, columnLeft, columnRight, moveRowUp, moveRowDown, moveColumnLeft, moveColumnRight, deleteRow, deleteColumn, headerRow, headerColumn, align(CellAlign), resetWidths, convertToText, deleteTable }`
  - `static let tableMenu: [(title: String, command: TableCommand?)]` on `BlockEditorController`, a `nil` command being a separator, in the spec's order with its titles (`Centre` for `.align(.center)`).
  - `func perform(_ command: TableCommand)`, `func canPerform(_ command: TableCommand) -> Bool`, `func isOn(_ command: TableCommand) -> Bool`.
  - `EditorFormat` gains `.table(TableCommand)`.
  - `public struct TableContext: Equatable, Sendable { var headerRow: Bool; var headerColumn: Bool; var align: CellAlign? }`, `var tableContext: TableContext?` on `BlockEditorController` (`nil` when the caret is not in a table), `func editor(_ editor: BlockEditorController, tableContextChanged context: TableContext?)` on `BlockEditorHost`, and `var tableContext: TableContext?` on `Workspace`, which the focused pane's editor sets.
  - On `TableBlockView`: `let addRow: NSButton`, `let addColumn: NSButton`, `func resizeColumn(_ index: Int, by distance: CGFloat, from start: [CGFloat])`, `func columnEdge(at point: NSPoint) -> Int?`.

- [ ] **Step 1: Write the failing tests:**

```swift
@MainActor struct EditorTableMenuTests {
    @Test func slashTableMakesThreeByThreeWithAHeaderAndEqualStoredWidths()
        // type "/table", Return → a table of 3 rows of 3 where the line was; the caret in its first cell;
        // table.table!.widths are three equal numbers that sum to the text column less EditorTheme.tableControl, within 3 points
    @Test func theSlashMenuFindsATableByItsOtherNames()        // "grid", "rows", "columns", "spreadsheet"
    @Test func everyCommandDoesWhatItSays()                    // for each case, from the caret in tr1c0 of T: the outline, and where the caret is, afterwards
    @Test func theCaretStaysInItsRowAndColumnWhereItCan()      // after columnLeft the caret is in the same cell; after deleteRow, in the row that took its place
    @Test func commandsAreOnlyForACell()                       // caret in "a": canPerform(.rowBelow) == false, canPerform(.insertTable) == true; in a cell the other way round
    @Test func theHeaderItemsSayWhetherTheyAreOn()
    @Test func aRightClickInACellOffersTheTableMenu()          // editor.textView(text(cell), menu: NSMenu(), for: event, at: 0): an item "Table" whose submenu's titles are tableMenu's without Insert Table
    @Test func theTableContextFollowsTheCaret()                // host records nil → TableContext(headerRow: true, …) → nil as the caret goes in and out; not sent again while it is the same
    @Test func theTwoButtonsAddARowAndAColumn()                // addRow.performClick(nil) → 3 rows; addColumn → 3 columns; both hidden when the note cannot be edited
    @Test func draggingAnEdgeStoresEveryColumnsWidth()         // resizeColumn(0, by: 40, from: columnWidths) → widths all non-nil, the first 40 wider, the rest as they were; one step to undo with beginUndoGroup
    @Test func anEdgeIsFoundWithinThreePointsOfIt()
    @Test func resetColumnWidthsClearsThem()
    @Test func theBlockHandleBesideATableIsForTheTable()       // showHandle at a point in the table → handleBlock == "t"
}
```

and in `SlashMenuTests.swift` the list of titles gains `"Table"` after `"Toggle heading 3"`, and the two counts that follow from the list's length go up by one.

- [ ] **Step 2: Run** `swift test --filter "EditorTableMenuTests|SlashMenuTests"`. Expected: fail.
- [ ] **Step 3: Implement.** `SlashCommand(title: "Table", detail: "Rows and columns", symbol: "tablecells", target: .table, otherNames: ["grid", "rows", "columns", "spreadsheet"])`. Making a table, from the slash menu or the menu bar, is `turn(_, into: .table)` and then `setColumnWidths` with a third of the replaced block's width less `tableControl`, in one `edit`. `perform` works from `cellPlace(of:)` of the caret's block and leaves the caret in `cell(in:row:column:)` at the same place, clamped. `Commands.swift` gets `Menu("Table")` inside Format, after Divider: Insert Table, then `tableMenu`'s other entries, each `format(.table(…))`, disabled when `workspace?.tableContext == nil` (Insert Table is always enabled), with a tick from the context for the two header items and the three alignments. `EditorCoordinator` passes the context to `onTableContext`, which `NoteDetailView` sets to store it on the workspace when its pane is the focused one. The two buttons show when the pointer is over the table or its text view has the keyboard, and the note can be edited. A mouse down within three points of a column's right edge runs the same loop `ColumnGrip` runs, calling `resizeColumn`.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): make a table from the slash menu, and change it from its menus`.

---

### Task 17: Getting files in

**Files:**
- Modify: `Workspace.swift`, `SidebarOutline.swift`, `SidebarRows.swift`, `SidebarView.swift`
- Test: `WorkspaceTests.swift`, `SidebarOutlineTests.swift`, `SidebarRowsTests.swift`

**Interfaces:**
- Consumes: Task 9's `importExtensions()`.
- Produces:
  - `Workspace.importFiles(_ files: [URL], into parentID: String? = nil, before siblingID: String? = nil) -> [Note]` (with no parent given, where new notes go today).
  - `static func SidebarDrop.landing(ofNewNotesIn target: SidebarRow?, at index: Int?, rows: [SidebarRow], library: Library) -> SidebarLanding?`
  - `var importFiles: @MainActor (_ files: [URL], _ parentID: String?, _ beforeID: String?) -> Void` on `SidebarOutlineController` and `SidebarOutline`.

- [ ] **Step 1: Write the failing tests:**

```swift
// WorkspaceTests
@Test func theOpenPanelOffersWhatTheCoreReads()            // Workspace.importExtensions == importExtensions()
@Test func aCSVFileIsImportedAsAPageWithATable()
@Test func filesImportedBeforeANoteLandThereInOrder()      // importFiles([one, two], into: section.id, before: beta.id) → Alpha, One, Two, Beta, Gamma
// SidebarRowsTests
@Test func newNotesLandWhereANoteWould()                   // on a section: inside it; between two rows: at the line; on a to-do list: after it; between notebooks: the end of the one above; on a heading that is no note: nil
// SidebarOutlineTests (a DragStandIn whose pasteboard holds file URLs)
@Test func aFileHeldOverTheSidebarIsACopyAndTheLineShowsWhereItLands()   // validateDrop == .copy
@Test func aFileLetGoOnASectionIsImportedIntoIt()          // the closure gets the URL, the section's id and nil
@Test func filesTheCoreDoesNotReadAndFoldersAreNotTaken()  // a .zip and a folder: validateDrop == []
@Test func aDragOfFilesAndADragOfANoteDoNotMeet()          // a note's drag still moves; a file's never calls move
```

- [ ] **Step 2: Run** `swift test --filter "WorkspaceTests|SidebarRowsTests|SidebarOutlineTests"`. Expected: fail.
- [ ] **Step 3: Implement.** The outline view registers `.fileURL` beside `.sidebarNote`. A drag whose pasteboard has no `.sidebarNote` is read for file URLs whose lowercased extension is in `importExtensions()` and that are not folders. `landing(ofNewNotesIn:…)` is the existing rule without the checks that need a dragged note. `SidebarView` passes `workspace.importFiles`. Each imported note is moved before `siblingID` when one is given.
- [ ] **Step 4: Run** `swift test`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(macos): import Word, Excel and CSV files, also by dropping them on the sidebar`.

---

### Task 18: The limit measured, the app checked, the record brought up to date

**Files:**
- Modify: `core/src/doc/table.rs` (only if the limit is lowered), `Snapshot.swift`, `SelfTest.swift`, `WindowCheck.swift`, `macos/window-check.sh` (its comment), `README.md`, `docs/status.md`, `CHANGELOG.md`, `BUILDING.md`
- Test: `macos/Tests/HeraclesAppTests/EditorTableLimitTests.swift` (new)

- [ ] **Step 1: Write the measuring test:**

```swift
@MainActor struct EditorTableLimitTests {
    /// A page at the limit: one table of 1,000 rows of ten columns.
    @Test func aPageAtTheLimitSavesAndAnswersInTime() throws {
        // Build the note through the real core in a throwaway folder, open it in an EditorHarness-like window.
        // Measure, best of five each: (1) editor.json; (2) store.saveDocument of it; (3) one typed letter in a cell
        // (insertText through layout); (4) Tab to the next cell; (5) select(.blocks([table])).
        // Print the five numbers. Expect (1) + (2) < 0.05 s when built for release, < 0.25 s otherwise;
        // (3), (4), (5) each < 0.1 s otherwise-built.
    }
}
```

- [ ] **Step 2: Run** `swift test --filter EditorTableLimitTests` and `swift test -c release --filter EditorTableLimitTests`. Expected: pass, printing the numbers. If the release numbers miss, lower `PAGE_CELLS` to the largest thousand that meets them, change the row count in this test and the tests in Tasks 2, 5 and 7 that are written against the limit, and run everything again.
- [ ] **Step 3: The app.** `Snapshot.sampleDocument` gains a table (a header row, a right-aligned column, a cell of two lines), and `drawEditor` writes `table` and `table-dark` with the caret in a cell. `SelfTest`'s document gains a table, and checks that typing in a cell reaches the core and that the cell's word is found by search. `WindowCheck` checks that Format has Table with its sixteen commands, that a CSV file imported through `workspace.importFiles` opens as a page whose first block is a table, and that a file URL put to the sidebar's outline view as a drop is imported where it lands.
- [ ] **Step 4: Run everything.** `cargo test`; `macos/build-app.sh --host-only`; `swift test --package-path macos`; `build/Heracles.app/Contents/MacOS/Heracles --self-test`; `build/Heracles.app/Contents/MacOS/Heracles --snapshot <scratch folder>` and look at `table.png` and `table-dark.png`; `macos/window-check.sh`. Expected: all pass, and the pictures show a table that sits with the code block and the callout.
- [ ] **Step 5: The record.** `README.md`: Features gains tables and the import line names Word, Excel and CSV; the project structure names `core/src/formats/`. `docs/status.md`: what is built, the calls made (from the spec), what is not built (merged cells, a selection of cells, blocks in a cell, `.doc` and `.xls`, writing these formats, EMF pictures), and under Not verified exactly what was and was not tried, with the measured numbers. `CHANGELOG.md`: an `[Unreleased]` section. `BUILDING.md`: the tests paragraph and the window check's paragraph.
- [ ] **Step 6: Commit** `test(macos): the table limit measured, and a table in the self-test, the snapshot and the window check`, then `docs: record tables and the new imports`.
