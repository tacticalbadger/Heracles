//! A PDF's text, as the library keeps it.
//!
//! The core does not read PDFs. A PDF is a large language, and each system
//! has a reader of its own: the app reads the text of each page and hands
//! it over with the file. What is here turns that text into the document
//! stored for the note, which is what search reads, and turns that
//! document into the page or pages a person can ask to have made of it.
//!
//! Nothing is put into the document that a reader would see and that the
//! PDF does not say. Which page each part came from is kept in an
//! attribute that nothing shows.

use crate::doc::table::grouped;
use crate::doc::{BLOCK_ID_ATTR, Document, Node};
use crate::formats::Pages;

/// The most text kept from one PDF. Some thousands of pages. The file is
/// kept whole whatever its text, and what is past this is not searched.
pub const MAX_PDF_TEXT: usize = 16 * 1024 * 1024;

/// The most text kept from one page: twenty times the fullest page there
/// is. It bounds what a PDF made to do harm can put on one.
pub const MAX_PDF_PAGE_TEXT: usize = 256 * 1024;

/// The most text in a page made from a PDF, and the most of the PDF's pages
/// in one. A note is saved whole, so a page past these is slow to type in.
/// Set from a measure of the editor: see `PDFTextLimitTests` in the Mac app.
pub const MADE_PAGE_TEXT: usize = 1024 * 1024;
pub const MADE_PAGE_PAGES: usize = 200;

/// On the first block of each page of the PDF: the page's number, from 1.
pub const PDF_PAGE_ATTR: &str = "pdfPage";

/// The document kept for a PDF whose pages have this text, in order. A
/// page's lines are one paragraph, an empty line starts another, and a
/// divider comes before each page after the first. `None` when no page has
/// any text.
pub fn pdf_text_document(pages: &[String]) -> Option<Document> {
    let mut blocks = Vec::new();
    let mut left = MAX_PDF_TEXT;
    for (index, page) in pages.iter().enumerate() {
        if left == 0 {
            break;
        }
        let (mut paragraphs, kept) = paragraphs(page, left.min(MAX_PDF_PAGE_TEXT));
        if paragraphs.is_empty() {
            continue;
        }
        left -= kept;
        if !blocks.is_empty() {
            blocks.push(Node::new("horizontalRule"));
        }
        paragraphs[0].attrs.insert(PDF_PAGE_ATTR.to_string(), ((index + 1) as u64).into());
        blocks.append(&mut paragraphs);
    }
    (!blocks.is_empty()).then(|| Document { root: Node::new("doc").with_content(blocks) })
}

/// One page's text as paragraphs, reading no more than `allowance` bytes of
/// it, and how many bytes of text they hold.
fn paragraphs(page: &str, allowance: usize) -> (Vec<Node>, usize) {
    // Cut first, so that what follows is never more work than the allowance.
    let mut end = allowance.min(page.len());
    while !page.is_char_boundary(end) {
        end -= 1;
    }
    let page = page[..end].replace("\r\n", "\n").replace('\r', "\n");

    let mut paragraphs = Vec::new();
    let mut kept = 0;
    let mut lines: Vec<Node> = Vec::new();
    for line in page.split('\n').chain([""]) {
        let line: String = line.chars().filter(|ch| !ch.is_control() || *ch == '\t').collect();
        let line = line.trim_end();
        if line.trim_start().is_empty() {
            if !lines.is_empty() {
                paragraphs.push(Node::new("paragraph").with_content(std::mem::take(&mut lines)));
            }
            continue;
        }
        if !lines.is_empty() {
            lines.push(Node::new("hardBreak"));
        }
        kept += line.len();
        lines.push(Node::text(line, Vec::new()));
    }
    (paragraphs, kept)
}

/// The page made from a PDF's document, or for a PDF with more text than a
/// page should hold, an empty page and the pages to go inside it.
pub fn made_pages(document: &Document) -> Pages {
    made_pages_within(document, MADE_PAGE_TEXT, MADE_PAGE_PAGES)
}

/// `made_pages`, with the most text and the most of the PDF's pages that
/// one made page may hold.
pub fn made_pages_within(document: &Document, text: usize, pages: usize) -> Pages {
    let mut runs: Vec<Run> = Vec::new();
    for page in pdf_pages(document) {
        let fits = runs.last().is_some_and(|run| run.pages < pages && run.bytes.saturating_add(page.bytes) <= text);
        if !fits {
            runs.push(Run { first: page.number, last: page.number, pages: 0, bytes: 0, blocks: Vec::new() });
        }
        let run = runs.last_mut().expect("a run was just made if there was none");
        if !run.blocks.is_empty() {
            run.blocks.push(Node::new("horizontalRule"));
        }
        run.last = page.number;
        run.pages += 1;
        run.bytes += page.bytes;
        run.blocks.extend(page.blocks);
    }

    let whole = |blocks: Vec<Node>| Document { root: Node::new("doc").with_content(blocks) };
    if runs.len() <= 1 {
        let document = runs.pop().map_or_else(Document::empty, |run| whole(run.blocks));
        return Pages { document, children: Vec::new() };
    }
    let children = runs
        .into_iter()
        .map(|run| {
            let name = if run.first == run.last {
                format!("Page {}", grouped(run.first))
            } else {
                format!("Pages {} to {}", grouped(run.first), grouped(run.last))
            };
            (name, whole(run.blocks))
        })
        .collect();
    Pages { document: Document::empty(), children }
}

/// One page of the PDF, as its blocks in the kept document.
struct PdfPage {
    number: usize,
    blocks: Vec<Node>,
    bytes: usize,
}

/// Some of the PDF's pages, one after another, to be one made page.
struct Run {
    first: usize,
    last: usize,
    pages: usize,
    bytes: usize,
    blocks: Vec<Node>,
}

/// The kept document cut back into the PDF's pages. The dividers between
/// them are left out, and so is what only the kept document needs: the page
/// numbers, and the block ids, which a made page gets for itself.
fn pdf_pages(document: &Document) -> Vec<PdfPage> {
    let mut pages: Vec<PdfPage> = Vec::new();
    for block in &document.root.content {
        let starts = block.attrs.get(PDF_PAGE_ATTR).and_then(|page| page.as_u64());
        if let Some(number) = starts {
            // The divider before a page belongs between pages, not to one.
            if let Some(before) = pages.last_mut()
                && before.blocks.last().is_some_and(|last| last.kind == "horizontalRule")
            {
                before.blocks.pop();
            }
            pages.push(PdfPage { number: number as usize, blocks: Vec::new(), bytes: 0 });
        } else if pages.is_empty() {
            if block.kind == "horizontalRule" {
                continue;
            }
            pages.push(PdfPage { number: 1, blocks: Vec::new(), bytes: 0 });
        }
        let page = pages.last_mut().expect("a page was just made if there was none");
        let mut block = block.clone();
        forget(&mut block);
        page.bytes += text_bytes(&block);
        page.blocks.push(block);
    }
    pages
}

fn forget(node: &mut Node) {
    node.attrs.remove(PDF_PAGE_ATTR);
    node.attrs.remove(BLOCK_ID_ATTR);
    node.content.iter_mut().for_each(forget);
}

fn text_bytes(node: &Node) -> usize {
    node.text.as_ref().map_or(0, String::len) + node.content.iter().map(text_bytes).sum::<usize>()
}
