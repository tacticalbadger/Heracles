//! CSV and TSV files: how their text is found, split and made a table.

use heracles_core::formats::csv::{csv_to_doc, decode_text, parse, sniff_separator};
use serde_json::{Value, json};

fn rows(text: &str) -> Vec<Vec<String>> {
    parse(text, ',', usize::MAX).0
}

fn stored(bytes: &[u8], extension: &str) -> Value {
    let document: Value = serde_json::from_str(&csv_to_doc(bytes, extension).to_json()).unwrap();
    document["content"].clone()
}

/// The text of each cell of a table, row by row, a line break shown as ⏎.
fn cells(table: &Value) -> Vec<Vec<String>> {
    assert_eq!(table["type"], json!("table"), "{table}");
    let said = |cell: &Value| {
        let inline = cell["content"][0]["content"].as_array().cloned().unwrap_or_default();
        inline.iter().map(|node| node["text"].as_str().unwrap_or("⏎")).collect::<String>()
    };
    table["content"]
        .as_array()
        .unwrap()
        .iter()
        .map(|row| row["content"].as_array().unwrap().iter().map(said).collect())
        .collect()
}

#[test]
fn fields_rows_and_quotes() {
    assert_eq!(rows("a,\"b,c\",\"d \"\"e\"\"\"\r\nf,,g\r\n"), [vec!["a", "b,c", "d \"e\""], vec!["f", "", "g"]]);
}

#[test]
fn a_line_break_in_a_quoted_field_stays_in_the_cell() {
    assert_eq!(rows("a,\"one\r\ntwo\"\nb,c\n"), [vec!["a", "one\ntwo"], vec!["b", "c"]]);
    let blocks = stored(b"h,k\na,\"one\ntwo\"\n", "csv");
    assert_eq!(
        blocks[0]["content"][1]["content"][1]["content"][0]["content"],
        json!([{"type": "text", "text": "one"}, {"type": "hardBreak"}, {"type": "text", "text": "two"}])
    );
}

#[test]
fn every_kind_of_line_end() {
    assert_eq!(rows("a,b\nc,d\r\ne,f\rg,h"), [["a", "b"], ["c", "d"], ["e", "f"], ["g", "h"]]);
    assert_eq!(rows("a,b\n\n\r\n"), [["a", "b"]], "empty lines at the end are dropped");
    assert_eq!(rows("a\n\nb\n"), [vec!["a"], vec![""], vec!["b"]], "one in the middle is an empty row");
}

#[test]
fn a_quote_that_never_closes_reads_to_the_end_and_stops() {
    assert_eq!(rows("a,\"b\nc"), [vec!["a", "b\nc"]]);
    // Nothing but a quote is a row with nothing in it, which is no row.
    assert!(rows("\"").is_empty());
    assert_eq!(rows("\"a"), [["a"]]);
}

#[test]
fn a_file_that_ends_mid_field_keeps_the_field() {
    assert_eq!(rows("a,b\nc,d"), [["a", "b"], ["c", "d"]]);
    assert_eq!(rows("a,b\nc,"), [["a", "b"], ["c", ""]]);
}

#[test]
fn text_after_a_closing_quote_is_kept() {
    assert_eq!(rows("\"a\"b,c"), [["ab", "c"]]);
}

#[test]
fn rows_past_what_is_kept_are_counted() {
    let text = "a,b\n".repeat(25);
    let (kept, total) = parse(&text, ',', 10);
    assert_eq!(kept.len(), 10);
    assert_eq!(total, 25);
}

#[test]
fn the_separator_is_found_from_the_first_lines() {
    assert_eq!(sniff_separator("a;b;c\n1;2;3\n"), ';');
    assert_eq!(sniff_separator("a\tb\n1\t2\n"), '\t');
    assert_eq!(sniff_separator("a|b\n1|2\n"), '|');
    assert_eq!(sniff_separator("a,b\n1,2\n"), ',');
    assert_eq!(sniff_separator("just words\nand more\n"), ',');
    assert_eq!(sniff_separator(""), ',');
    // German numbers: semicolons split every row alike, commas do not.
    assert_eq!(sniff_separator("Name;Preis\nZelt;12,50\nLampe;8\n"), ';');
}

#[test]
fn a_comma_inside_quotes_does_not_vote() {
    assert_eq!(sniff_separator("\"a,b\";\"c,d\"\n\"e,f\";\"g,h\"\n"), ';');
}

#[test]
fn tsv_and_tab_are_tabs_whatever_they_hold() {
    for extension in ["tsv", "TAB"] {
        let blocks = stored(b"a,b\tc\n1,2\t3\n", extension);
        assert_eq!(cells(&blocks[0]), [["a,b", "c"], ["1,2", "3"]], "{extension}");
    }
}

#[test]
fn the_text_is_utf8_utf16_or_windows_1252() {
    assert_eq!(decode_text(b"\xEF\xBB\xBFa,b"), "a,b");
    assert_eq!(decode_text("zażółć".as_bytes()), "zażółć");
    assert_eq!(decode_text(b"\xFF\xFEa\x00,\x00\xE9\x00"), "a,é");
    assert_eq!(decode_text(b"\xFE\xFF\x00a\x00,\x00\xE9"), "a,é");
    assert_eq!(decode_text(b"caf\xE9"), "café");
    assert_eq!(decode_text(b"\x80 5 \x96 10"), "€ 5 – 10");
    assert_eq!(decode_text(b""), "");
}

#[test]
fn the_page_holds_one_table_whose_first_row_is_a_header() {
    let blocks = stored(b"Item,Qty\nTent,1\nLamp\n", "csv");
    assert_eq!(blocks.as_array().unwrap().len(), 1);
    assert_eq!(cells(&blocks[0]), [["Item", "Qty"], ["Tent", "1"], ["Lamp", ""]]);
    let kind = |row: usize, column: usize| blocks[0]["content"][row]["content"][column]["type"].clone();
    assert_eq!(kind(0, 0), json!("tableHeader"));
    assert_eq!(kind(0, 1), json!("tableHeader"));
    assert_eq!(kind(1, 0), json!("tableCell"));
    assert!(blocks[0]["content"][1]["content"][1].get("attrs").is_none(), "every cell is text, aligned left");
}

#[test]
fn a_file_of_one_column_is_still_a_table() {
    let blocks = stored(b"Name\nTent\nLamp\n", "csv");
    assert_eq!(cells(&blocks[0]), [["Name"], ["Tent"], ["Lamp"]]);
}

#[test]
fn rows_past_the_allowance_are_counted_but_not_kept() {
    let text = "a,b\n".repeat(6_000);
    let blocks = stored(text.as_bytes(), "csv");
    assert_eq!(blocks[0]["content"].as_array().unwrap().len(), 5_000);
    assert_eq!(
        blocks[1]["content"][0]["text"],
        json!("Rows 5,001 to 6,000 of the file were left out. A page holds 10,000 cells of tables.")
    );
}

#[test]
fn an_empty_file_is_an_empty_page() {
    for bytes in [&b""[..], &b"\n\n"[..], &b"\xEF\xBB\xBF"[..]] {
        assert_eq!(stored(bytes, "csv"), json!([{"type": "paragraph"}]));
    }
}
