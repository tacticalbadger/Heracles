//! Excel workbooks: `.xlsx` and `.xlsm`.
//!
//! Each sheet that is not hidden and not empty becomes a table of its cells,
//! from the first used cell to the last, its first row a header row. A cell
//! comes in as Excel showed it: a number through its format, a formula as
//! its last result, which Excel keeps in the file.
//!
//! Left out: formulas themselves, charts, pictures, comments, colours,
//! fonts, borders, column widths, and marks on part of a cell's text.

use super::numfmt::{builtin_format, format_value};
use super::xml::{self, Relationship};
use super::zip::Archive;
use super::{Pages, ReadError};
use crate::doc::html::{link_mark, url_scheme};
use crate::doc::table::{Align, Cell, MAX_COLUMNS, PAGE_CELLS, TableBudget, inline_text, table_blocks};
use crate::doc::{Document, Node};
use roxmltree::Node as Xml;
use std::collections::HashMap;

const KIND: ReadError = ReadError::NotThisKind("an Excel workbook");

/// The widest a sheet can be in Excel.
const SHEET_COLUMNS: usize = 16_384;

/// One sheet of a workbook, as rows of cells.
#[derive(Debug, Clone, PartialEq)]
pub struct Sheet {
    pub name: String,
    /// The rows that were kept: no more than a page could ever take.
    pub rows: Vec<Vec<Cell>>,
    /// How many rows the sheet has, from its first used cell to its last.
    pub total_rows: usize,
}

/// What a workbook says about how its numbers are shown.
#[derive(Default)]
struct Styles {
    /// The formats the workbook writes out, by id.
    written: HashMap<u32, String>,
    /// The format id of each cell style, which a cell names by its place.
    of_cells: Vec<u32>,
}

/// One cell as it was found, before the sheet's shape is known.
struct Found {
    row: usize,
    column: usize,
    cell: Cell,
}

/// The sheets of a workbook that are not hidden and not empty, in the
/// workbook's order.
pub fn read_workbook(bytes: &[u8]) -> Result<Vec<Sheet>, ReadError> {
    // A workbook with a password on it is not a zip at all.
    let archive = Archive::open(bytes).map_err(|_| KIND)?;
    let root = xml::relationships(&archive, "")?;
    let workbook_path = root
        .values()
        .find(|relation| relation.kind == "officeDocument" && !relation.external)
        .map_or("xl/workbook.xml".to_string(), |relation| relation.target.clone());
    let workbook_text = xml::text(&archive.read(&workbook_path)?.ok_or(KIND)?);
    let workbook = xml::parse(&workbook_text)?;
    if workbook.root_element().tag_name().name() != "workbook" {
        return Err(KIND);
    }
    let relations = xml::relationships(&archive, &workbook_path)?;
    let folder = workbook_path.rsplit_once('/').map_or("", |(folder, _)| folder);
    let part_of_kind = |kind: &str, usual: &str| {
        relations
            .values()
            .find(|relation| relation.kind == kind && !relation.external)
            .map_or_else(|| xml::resolve(folder, usual), |relation| relation.target.clone())
    };

    let date1904 = xml::child(workbook.root_element(), "workbookPr")
        .and_then(|settings| settings.attribute("date1904"))
        .is_some_and(|value| matches!(value, "1" | "true"));
    let strings = shared_strings(&archive, &part_of_kind("sharedStrings", "sharedStrings.xml"))?;
    let styles = styles(&archive, &part_of_kind("styles", "styles.xml"))?;

    let mut sheets = Vec::new();
    let listed = xml::child(workbook.root_element(), "sheets").into_iter().flat_map(|sheets| xml::children(sheets, "sheet"));
    for (index, listed) in listed.enumerate() {
        if listed.attribute("state").is_some_and(|state| state != "visible") {
            continue;
        }
        // A chart on a sheet of its own is listed among the sheets too.
        let Some(relation) = xml::attribute(listed, "id").and_then(|id| relations.get(id)) else { continue };
        if relation.kind != "worksheet" || relation.external {
            continue;
        }
        let Some(bytes) = archive.read(&relation.target)? else { continue };
        let links = links(&archive, &relation.target)?;
        let text = xml::text(&bytes);
        let found = cells(xml::parse(&text)?.root_element(), &strings, &styles, &links, date1904);
        let name = listed.attribute("name").map(str::trim).filter(|name| !name.is_empty());
        let name = name.map_or_else(|| format!("Sheet {}", index + 1), String::from);
        sheets.extend(sheet(name, found));
    }
    Ok(sheets)
}

/// A workbook as pages: one page with a table for each sheet, or, when the
/// sheets together hold more cells than a page takes, an empty page with a
/// page for each sheet to go inside it.
pub fn xlsx_pages(bytes: &[u8]) -> Result<Pages, ReadError> {
    let sheets = read_workbook(bytes)?;
    let wanted: usize = sheets
        .iter()
        .map(|sheet| sheet.total_rows.saturating_mul(sheet.rows.first().map_or(0, Vec::len).min(MAX_COLUMNS)))
        .fold(0, usize::saturating_add);
    let document = |blocks: Vec<Node>| {
        if blocks.is_empty() { Document::empty() } else { Document { root: Node::new("doc").with_content(blocks) } }
    };

    if sheets.len() > 1 && wanted > PAGE_CELLS {
        let children = sheets
            .into_iter()
            .map(|sheet| {
                let blocks = table_blocks(sheet.rows, sheet.total_rows, &mut TableBudget::page(), "sheet");
                (sheet.name, document(blocks))
            })
            .collect();
        return Ok(Pages { document: Document::empty(), children });
    }

    let titled = sheets.len() > 1;
    let mut budget = TableBudget::page();
    let mut blocks = Vec::new();
    for sheet in sheets {
        if titled {
            let title = Node::text(sheet.name, Vec::new());
            blocks.push(Node::new("heading").with_attr("level", 2).with_content(vec![title]));
        }
        blocks.extend(table_blocks(sheet.rows, sheet.total_rows, &mut budget, "sheet"));
    }
    Ok(Pages { document: document(blocks), children: Vec::new() })
}

/// The strings cells share, which a cell of type `s` names by its place.
fn shared_strings(archive: &Archive, path: &str) -> Result<Vec<String>, ReadError> {
    let Some(bytes) = archive.read(path)? else { return Ok(Vec::new()) };
    let text = xml::text(&bytes);
    let document = xml::parse(&text)?;
    Ok(xml::children(document.root_element(), "si").map(string_item).collect())
}

/// The text of a string: its own, or that of its runs one after another.
/// What is written beside it to say how it is read aloud is not part of it.
fn string_item(item: Xml) -> String {
    let mut text = String::new();
    for part in item.children().filter(Xml::is_element) {
        match part.tag_name().name() {
            "t" => text.push_str(part.text().unwrap_or_default()),
            "r" => text.extend(xml::children(part, "t").filter_map(|run| run.text())),
            _ => {}
        }
    }
    text
}

fn styles(archive: &Archive, path: &str) -> Result<Styles, ReadError> {
    let Some(bytes) = archive.read(path)? else { return Ok(Styles::default()) };
    let text = xml::text(&bytes);
    let document = xml::parse(&text)?;
    let root = document.root_element();
    let number = |node: Xml, name: &str| node.attribute(name).and_then(|value| value.trim().parse::<u32>().ok());

    let mut styles = Styles::default();
    for format in xml::child(root, "numFmts").into_iter().flat_map(|formats| xml::children(formats, "numFmt")) {
        if let (Some(id), Some(code)) = (number(format, "numFmtId"), format.attribute("formatCode")) {
            styles.written.insert(id, code.to_string());
        }
    }
    let cells = xml::child(root, "cellXfs").into_iter().flat_map(|styles| xml::children(styles, "xf"));
    styles.of_cells = cells.map(|style| number(style, "numFmtId").unwrap_or(0)).collect();
    Ok(styles)
}

/// The links of a sheet's cells, by the cell they are on: only those that
/// lead to a web or a mail address.
fn links(archive: &Archive, sheet_path: &str) -> Result<HashMap<String, Relationship>, ReadError> {
    let mut links = xml::relationships(archive, sheet_path)?;
    links.retain(|_, relation| {
        relation.external
            && relation.kind == "hyperlink"
            && matches!(url_scheme(&relation.target).as_deref(), Some("http" | "https" | "mailto"))
    });
    Ok(links)
}

/// Every cell of a sheet that has anything in it.
fn cells(
    worksheet: Xml,
    strings: &[String],
    styles: &Styles,
    links: &HashMap<String, Relationship>,
    date1904: bool,
) -> Vec<Found> {
    // Which cell each link is on. One on several cells is on the first.
    let mut linked: HashMap<(usize, usize), &str> = HashMap::new();
    for link in xml::child(worksheet, "hyperlinks").into_iter().flat_map(|links| xml::children(links, "hyperlink")) {
        let place = link.attribute("ref").and_then(|cells| cells.split(':').next()).and_then(reference);
        let target = xml::attribute(link, "id").and_then(|id| links.get(id));
        if let (Some(place), Some(target)) = (place, target) {
            linked.insert(place, &target.target);
        }
    }

    let mut found = Vec::new();
    let mut row_number = 0usize;
    for row in xml::child(worksheet, "sheetData").into_iter().flat_map(|data| xml::children(data, "row")) {
        // A row or a cell that does not say where it is follows the one before.
        row_number = row.attribute("r").and_then(|r| r.trim().parse().ok()).unwrap_or(row_number + 1);
        let mut column_number = 0usize;
        for cell in xml::children(row, "c") {
            let place = cell.attribute("r").and_then(reference);
            column_number = place.map_or(column_number + 1, |(_, column)| column);
            let (text, align) = shown(cell, strings, styles, date1904);
            if text.is_empty() {
                continue;
            }
            let marks: Vec<_> = linked.get(&(row_number, column_number)).and_then(|href| link_mark(href)).into_iter().collect();
            let cell = Cell { content: inline_text(&text, &marks), header: false, align };
            found.push(Found { row: row_number, column: column_number, cell });
        }
    }
    found
}

/// What a cell shows, and where its kind of content sits when nobody has
/// said otherwise: numbers and dates right, true and false and errors in
/// the middle, text left.
fn shown(cell: Xml, strings: &[String], styles: &Styles, date1904: bool) -> (String, Option<Align>) {
    let value = xml::child(cell, "v").and_then(|value| value.text()).unwrap_or_default();
    match cell.attribute("t").unwrap_or("n") {
        "s" => {
            let string = value.trim().parse::<usize>().ok().and_then(|index| strings.get(index));
            (string.cloned().unwrap_or_default(), None)
        }
        "inlineStr" => (xml::child(cell, "is").map(string_item).unwrap_or_default(), None),
        "str" => (value.to_string(), None),
        "b" if value.trim().is_empty() => (String::new(), None),
        "b" => (if value.trim() == "1" { "TRUE" } else { "FALSE" }.to_string(), Some(Align::Center)),
        "e" => (value.to_string(), Some(Align::Center)),
        "d" => (value.to_string(), Some(Align::Right)),
        _ => {
            let Ok(number) = value.trim().parse::<f64>() else { return (value.trim().to_string(), None) };
            let format = cell
                .attribute("s")
                .and_then(|style| style.trim().parse::<usize>().ok())
                .and_then(|style| styles.of_cells.get(style));
            let code = format
                .and_then(|id| styles.written.get(id).map(String::as_str).or_else(|| builtin_format(*id)))
                .unwrap_or("General");
            (format_value(number, code, date1904), Some(Align::Right))
        }
    }
}

/// A cell's place from its name: `BC12` is row 12, column 55. Both count
/// from one.
fn reference(name: &str) -> Option<(usize, usize)> {
    let name = name.trim().replace('$', "");
    let letters = name.chars().take_while(char::is_ascii_alphabetic).count();
    if letters == 0 || letters > 3 {
        return None;
    }
    let column = name[..letters].chars().fold(0usize, |column, letter| column * 26 + (letter.to_ascii_uppercase() as usize - 'A' as usize + 1));
    let row = name[letters..].parse::<usize>().ok().filter(|row| *row > 0)?;
    Some((row, column))
}

/// A sheet's cells as rows, from the first used cell to the last. `None`
/// for a sheet with nothing in it.
fn sheet(name: String, found: Vec<Found>) -> Option<Sheet> {
    let first_row = found.iter().map(|cell| cell.row).min()?;
    let last_row = found.iter().map(|cell| cell.row).max()?;
    let first_column = found.iter().map(|cell| cell.column).min()?;
    let last_column = found.iter().map(|cell| cell.column).max()?;
    let total_rows = last_row - first_row + 1;
    let columns = (last_column - first_column + 1).min(SHEET_COLUMNS);

    // No more is laid out than a page could take: a cell in the far corner
    // of a sheet must not make a million rows of sixteen thousand.
    let kept_columns = columns.min(MAX_COLUMNS);
    let kept_rows = total_rows.min(PAGE_CELLS / kept_columns);
    let mut rows = vec![vec![Cell::default(); kept_columns]; kept_rows];
    for Found { row, column, cell } in found {
        if let Some(place) = rows.get_mut(row - first_row).and_then(|row| row.get_mut(column - first_column)) {
            *place = cell;
        }
    }
    if let Some(first) = rows.first_mut() {
        for cell in first.iter_mut() {
            cell.header = true;
        }
        // The first row alone is as wide as the sheet, so that the table
        // can say which columns it left out.
        first.resize(columns, Cell::default());
    }
    Some(Sheet { name, rows, total_rows })
}
