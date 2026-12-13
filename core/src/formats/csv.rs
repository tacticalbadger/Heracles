//! CSV and TSV files.
//!
//! A file becomes one table, its first row a header row. That is a guess:
//! most such files begin with the names of their columns.
//!
//! Fields are split as RFC 4180 has it: one in double quotes may hold the
//! separator, line breaks, and a quote written twice. Reading is forgiving
//! beyond that. A quote that never closes reads to the end of the file, and
//! a row may be any length.

use crate::doc::table::{Cell, PAGE_CELLS, TableBudget, table_blocks};
use crate::doc::{Document, Node};

/// The separators a `.csv` file may use, in the order ties go.
const SEPARATORS: [char; 4] = [',', ';', '\t', '|'];

/// How many rows are looked at to find the separator.
const SNIFFED_ROWS: usize = 10;

/// The characters Windows-1252 has where Latin-1 has control codes, from
/// 0x80 to 0x9F. Excel on Windows writes this encoding.
const WINDOWS_1252: [char; 32] = [
    '€', '\u{81}', '‚', 'ƒ', '„', '…', '†', '‡', 'ˆ', '‰', 'Š', '‹', 'Œ', '\u{8d}', 'Ž', '\u{8f}', '\u{90}', '‘', '’', '“',
    '”', '•', '–', '—', '˜', '™', 'š', '›', 'œ', '\u{9d}', 'ž', 'Ÿ',
];

/// A file's bytes as text: UTF-8, with or without a mark at its start, or
/// UTF-16 when it starts with that mark. Bytes that are not UTF-8 are read
/// as Windows-1252.
pub fn decode_text(bytes: &[u8]) -> String {
    let utf16 = |rest: &[u8], read: fn([u8; 2]) -> u16| {
        let units: Vec<u16> = rest.chunks_exact(2).map(|pair| read([pair[0], pair[1]])).collect();
        String::from_utf16_lossy(&units)
    };
    match bytes {
        [0xEF, 0xBB, 0xBF, rest @ ..] => String::from_utf8_lossy(rest).into_owned(),
        [0xFF, 0xFE, rest @ ..] => utf16(rest, u16::from_le_bytes),
        [0xFE, 0xFF, rest @ ..] => utf16(rest, u16::from_be_bytes),
        _ => match std::str::from_utf8(bytes) {
            Ok(text) => text.to_string(),
            Err(_) => bytes
                .iter()
                .map(|&byte| match byte {
                    0x80..=0x9F => WINDOWS_1252[usize::from(byte - 0x80)],
                    _ => char::from(byte),
                })
                .collect(),
        },
    }
}

/// Split text into rows of fields. At most `keep` rows are kept. The
/// second answer is how many rows there are, kept or not, without the
/// empty lines at the end.
pub fn parse(text: &str, separator: char, keep: usize) -> (Vec<Vec<String>>, usize) {
    let mut rows: Vec<Vec<String>> = Vec::new();
    // Rows seen so far, and how many of them up to the last with anything in it.
    let mut seen = 0usize;
    let mut total = 0usize;
    let mut row: Vec<String> = Vec::new();
    let mut field = String::new();
    let mut end_row = |row: &mut Vec<String>, field: &mut String| {
        row.push(std::mem::take(field));
        let finished = std::mem::take(row);
        seen += 1;
        if finished.iter().any(|field| !field.is_empty()) {
            total = seen;
        }
        if rows.len() < keep {
            rows.push(finished);
        }
    };

    let mut chars = text.chars().peekable();
    // True from a field's opening quote to its closing one.
    let mut quoted = false;
    // True until a field has anything in it: only there does a quote open one.
    let mut at_start = true;
    while let Some(ch) = chars.next() {
        if quoted {
            match ch {
                '"' if chars.peek() == Some(&'"') => {
                    chars.next();
                    field.push('"');
                }
                '"' => quoted = false,
                '\r' => {
                    if chars.peek() == Some(&'\n') {
                        chars.next();
                    }
                    field.push('\n');
                }
                _ => field.push(ch),
            }
            continue;
        }
        match ch {
            '"' if at_start => {
                quoted = true;
                at_start = false;
            }
            _ if ch == separator => {
                row.push(std::mem::take(&mut field));
                at_start = true;
            }
            '\n' | '\r' => {
                if ch == '\r' && chars.peek() == Some(&'\n') {
                    chars.next();
                }
                end_row(&mut row, &mut field);
                at_start = true;
            }
            _ => {
                field.push(ch);
                at_start = false;
            }
        }
    }
    // A file that does not end in a line end still ends its last row.
    if !at_start || !row.is_empty() || !field.is_empty() {
        end_row(&mut row, &mut field);
    }
    rows.truncate(total);
    (rows, total)
}

/// Which separator a file uses: whichever splits its first rows into the
/// same number of fields, more than one, most often. A comma when none
/// does. What is inside quotes does not count, whichever separator the
/// quotes were written for.
pub fn sniff_separator(text: &str) -> char {
    // How many of each separator every row has, outside quotes.
    let mut rows: Vec<[usize; SEPARATORS.len()]> = Vec::new();
    let mut counts = [0usize; SEPARATORS.len()];
    let mut quoted = false;
    let mut has_any = false;
    let mut chars = text.chars().peekable();
    while let Some(ch) = chars.next() {
        match ch {
            '"' => quoted = !quoted,
            '\n' | '\r' if !quoted => {
                if ch == '\r' && chars.peek() == Some(&'\n') {
                    chars.next();
                }
                if has_any {
                    rows.push(std::mem::take(&mut counts));
                }
                has_any = false;
                if rows.len() == SNIFFED_ROWS {
                    break;
                }
                continue;
            }
            _ => {
                if let Some(index) = SEPARATORS.iter().position(|separator| *separator == ch).filter(|_| !quoted) {
                    counts[index] += 1;
                }
            }
        }
        has_any = true;
    }
    if has_any && rows.len() < SNIFFED_ROWS {
        rows.push(counts);
    }

    let mut best = (',', 0usize);
    for (index, separator) in SEPARATORS.iter().enumerate() {
        let found: Vec<usize> = rows.iter().map(|row| row[index]).filter(|count| *count > 0).collect();
        let agreeing =
            found.iter().map(|count| found.iter().filter(|other| *other == count).count()).max().unwrap_or(0);
        if agreeing > best.1 {
            best = (*separator, agreeing);
        }
    }
    best.0
}

/// A CSV or TSV file as a page holding one table. `extension` is the
/// file's, without the dot: `tsv` and `tab` are split at tabs whatever
/// they hold. Never fails: a file with nothing in it is an empty page.
pub fn csv_to_doc(bytes: &[u8], extension: &str) -> Document {
    let text = decode_text(bytes);
    let separator = match extension.to_ascii_lowercase().as_str() {
        "tsv" | "tab" => '\t',
        _ => sniff_separator(&text),
    };
    // A table of one column takes the most rows a page allows.
    let (rows, total) = parse(&text, separator, PAGE_CELLS);
    let rows = rows
        .into_iter()
        .enumerate()
        .map(|(index, row)| row.into_iter().map(|field| Cell { header: index == 0, ..Cell::text(field) }).collect())
        .collect();
    let blocks = table_blocks(rows, total, &mut TableBudget::page(), "file");
    if blocks.is_empty() {
        return Document::empty();
    }
    Document { root: Node::new("doc").with_content(blocks) }
}
