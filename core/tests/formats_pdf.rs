//! A PDF's text as the document the library keeps, and the pages a person
//! can ask to have made from it.

use heracles_core::doc::{Document, Node};
use heracles_core::formats::pdf::{
    MAX_PDF_PAGE_TEXT, MAX_PDF_TEXT, PDF_PAGE_ATTR, made_pages, made_pages_within, pdf_text_document,
};

fn pages(texts: &[&str]) -> Vec<String> {
    texts.iter().map(|text| text.to_string()).collect()
}

fn document(texts: &[&str]) -> Document {
    pdf_text_document(&pages(texts)).expect("the pages have text")
}

/// The top-level blocks, each as its kind and, for a paragraph, its lines.
fn shape(document: &Document) -> Vec<String> {
    document.root.content.iter().map(block).collect()
}

fn block(node: &Node) -> String {
    if node.kind != "paragraph" {
        return node.kind.clone();
    }
    let mut lines = vec![String::new()];
    for inline in &node.content {
        match &inline.text {
            Some(text) => lines.last_mut().unwrap().push_str(text),
            None => lines.push(String::new()),
        }
    }
    lines.join("|")
}

fn page_number(node: &Node) -> Option<u64> {
    node.attrs.get(PDF_PAGE_ATTR).and_then(|page| page.as_u64())
}

fn page_numbers(document: &Document) -> Vec<Option<u64>> {
    document.root.content.iter().map(page_number).collect()
}

fn text_bytes(document: &Document) -> usize {
    fn count(node: &Node) -> usize {
        node.text.as_ref().map_or(0, String::len) + node.content.iter().map(count).sum::<usize>()
    }
    count(&document.root)
}

#[test]
fn a_pages_lines_are_one_paragraph() {
    let document = document(&["Ferry times\nMorning 07:40\nMidday 12:15"]);
    assert_eq!(shape(&document), ["Ferry times|Morning 07:40|Midday 12:15"]);
    let kinds: Vec<&str> = document.root.content[0].content.iter().map(|node| node.kind.as_str()).collect();
    assert_eq!(kinds, ["text", "hardBreak", "text", "hardBreak", "text"]);
    assert_eq!(page_numbers(&document), [Some(1)]);
}

#[test]
fn an_empty_line_starts_a_new_paragraph() {
    let document = document(&["a\n\n\nb"]);
    assert_eq!(shape(&document), ["a", "b"]);
    assert_eq!(page_numbers(&document), [Some(1), None]);
}

#[test]
fn a_divider_comes_before_each_page_after_the_first() {
    let document = document(&["one", "", "three"]);
    assert_eq!(shape(&document), ["one", "horizontalRule", "three"]);
    // A page without text adds nothing, and the page after it keeps its number.
    assert_eq!(page_numbers(&document), [Some(1), None, Some(3)]);
}

#[test]
fn nothing_is_added_that_the_pdf_does_not_say() {
    let text = document(&["one", "two"]).plain_text();
    let words: Vec<&str> = text.split_whitespace().collect();
    assert_eq!(words, ["one", "two"]);
}

#[test]
fn a_pdf_with_no_text_has_no_document() {
    assert_eq!(pdf_text_document(&[]), None);
    assert_eq!(pdf_text_document(&pages(&["", " \n\t", "\u{c}"])), None);
}

#[test]
fn line_ends_and_control_characters_are_cleaned() {
    let document = document(&["a  \r\nb\rc\u{0}d\u{c}e\u{7f}"]);
    assert_eq!(shape(&document), ["a|b|cde"]);
}

#[test]
fn one_page_keeps_no_more_than_its_allowance() {
    // Two bytes a letter, so that a cut by bytes would fall inside one.
    let line = "é".repeat(499);
    let page = vec![line.as_str(); 2_100].join("\n");
    assert!(page.len() > 2 * 1024 * 1024);
    let document = document(&[&page, "after"]);
    let first = &document.root.content[0];
    let kept: usize = first.content.iter().filter_map(|node| node.text.as_ref()).map(String::len).sum();
    assert!(kept <= MAX_PDF_PAGE_TEXT, "{kept}");
    assert!(kept > MAX_PDF_PAGE_TEXT - 1_000, "{kept}");
    // The page after it is still read.
    assert_eq!(shape(&document).last().map(String::as_str), Some("after"));
}

#[test]
fn the_whole_keeps_no_more_than_its_allowance() {
    let page = vec!["x".repeat(99); 2_000].join("\n");
    assert!(page.len() >= 200_000 - 1);
    let texts = vec![page.as_str(); 100];
    let document = document(&texts);
    assert!(text_bytes(&document) <= MAX_PDF_TEXT, "{}", text_bytes(&document));
    let last = page_numbers(&document).into_iter().flatten().max().unwrap();
    assert!(last < 100, "pages past the allowance are not there, and the last kept was {last}");
    assert!(last >= 80, "{last}");
}

#[test]
fn a_small_pdf_makes_one_page() {
    let made = made_pages(&document(&["one\nuno", "two", "three"]));
    assert!(made.children.is_empty());
    assert_eq!(shape(&made.document), ["one|uno", "horizontalRule", "two", "horizontalRule", "three"]);
    assert!(page_numbers(&made.document).iter().all(Option::is_none), "the page numbers stay with the PDF");
}

#[test]
fn a_pdf_past_the_limit_makes_a_page_for_each_run_of_pages() {
    let made = made_pages_within(&document(&["1", "2", "", "4", "5", "6"]), usize::MAX, 2);
    assert_eq!(made.document, Document::empty());
    let names: Vec<&str> = made.children.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(names, ["Pages 1 to 2", "Pages 4 to 5", "Page 6"]);
    let shapes: Vec<Vec<String>> = made.children.iter().map(|(_, document)| shape(document)).collect();
    assert_eq!(shapes[0], ["1", "horizontalRule", "2"]);
    assert_eq!(shapes[1], ["4", "horizontalRule", "5"], "no page begins with a divider");
    assert_eq!(shapes[2], ["6"]);
    for (_, document) in &made.children {
        assert!(page_numbers(document).iter().all(Option::is_none));
    }
}

#[test]
fn a_run_is_cut_by_text_as_well_as_by_count() {
    let page = "y".repeat(400);
    let made = made_pages_within(&document(&[&page, &page, &page, &page]), 1_000, 200);
    let names: Vec<&str> = made.children.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(names, ["Pages 1 to 2", "Pages 3 to 4"]);
}

#[test]
fn a_page_with_more_text_than_a_run_holds_is_a_run_by_itself() {
    let big = "z".repeat(5_000);
    let made = made_pages_within(&document(&["a", &big, "c"]), 1_000, 200);
    let names: Vec<&str> = made.children.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(names, ["Page 1", "Page 2", "Page 3"]);
}

#[test]
fn a_page_number_past_a_thousand_has_its_comma() {
    let mut texts = vec![""; 1_000];
    texts.extend(["a", "b"]);
    let made = made_pages_within(&document(&texts), usize::MAX, 1);
    let names: Vec<&str> = made.children.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(names, ["Page 1,001", "Page 1,002"]);
    let made = made_pages_within(&document(&[&texts[..], &["c"]].concat()), usize::MAX, 2);
    assert_eq!(made.children[0].0, "Pages 1,001 to 1,002");
}
