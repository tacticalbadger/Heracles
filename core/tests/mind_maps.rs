//! A mind map: a note whose document holds the topics of a map.
//!
//! The core knows one thing of a mind map here: which notes are one. What
//! is on the map is nodes it keeps without knowing them, and it saves,
//! searches and copies their document as it does a page's.

use heracles_core::doc::Document;
use heracles_core::doc::mindmap::{MindMap, Topic};
use heracles_core::{CoreError, NewNote, Note, NoteKind, Store};
use serde_json::{Value, json};
use tempfile::TempDir;

fn open() -> (TempDir, Store) {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    (dir, store)
}

fn mind_map(store: &Store, title: &str) -> Note {
    store
        .create_note(NewNote { kind: Some(NoteKind::MindMap), title: Some(title.into()), ..NewNote::default() })
        .unwrap()
}

fn count(dir: &TempDir, table: &str) -> i64 {
    let connection = rusqlite::Connection::open(dir.path().join("heracles.db")).unwrap();
    connection.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |row| row.get(0)).unwrap()
}

fn title(text: &str) -> Value {
    json!({"type": "mindTitle", "content": [{"type": "text", "text": text}]})
}

/// A centre, a main topic with a label and a note, and a relationship: what
/// the app writes.
fn map() -> Value {
    json!({"type": "doc", "attrs": {"theme": "soft"}, "content": [
        {"type": "mindTopic", "attrs": {"id": "t1", "structure": "right"}, "content": [title("Trip")]},
        {"type": "mindTopic", "attrs": {"id": "t2", "parent": "t1", "side": "right", "check": "todo", "markers": ["flag"]},
         "content": [
            title("Friday"),
            {"type": "mindLabel", "content": [{"type": "text", "text": "booked"}]},
            {"type": "mindNote", "content": [
                {"type": "paragraph", "attrs": {"blockId": "p1"}, "content": [{"type": "text", "text": "Ferry at 07:40"}]}]}]},
        {"type": "mindRelation", "attrs": {"id": "r1", "from": "t2", "to": "t1"}, "content": [
            {"type": "text", "text": "depends on"}]},
    ]})
}

#[test]
fn a_mind_map_is_made_like_a_note_and_stored_as_a_page() {
    let (dir, store) = open();
    let note = mind_map(&store, "Trip map");
    assert_eq!(note.kind, NoteKind::MindMap);
    assert_eq!(store.get_note(&note.id).unwrap().unwrap().kind, NoteKind::MindMap);
    let listed = store.list_notes().unwrap().into_iter().find(|listed| listed.id == note.id).unwrap();
    assert_eq!(listed.kind, NoteKind::MindMap);

    let connection = rusqlite::Connection::open(dir.path().join("heracles.db")).unwrap();
    let stored: String = connection.query_row("SELECT kind FROM notes WHERE id = ?1", [&note.id], |row| row.get(0)).unwrap();
    assert_eq!(stored, "page");
    assert_eq!(count(&dir, "mind_maps"), 1);

    let document = store.get_document(&note.id).unwrap().unwrap();
    let document: Value = serde_json::from_str(&document.content).unwrap();
    let content = document["content"].as_array().unwrap();
    assert_eq!(content.len(), 1);
    assert_eq!(content[0]["type"], "mindTopic");
    assert!(!content[0]["attrs"]["id"].as_str().unwrap().is_empty());
    assert_eq!(store.get_document(&note.id).unwrap().unwrap().revision, 1);

    let unnamed = store.create_note(NewNote { kind: Some(NoteKind::MindMap), ..NewNote::default() }).unwrap();
    assert_eq!(unnamed.title, "New mind map");
}

#[test]
fn its_topics_labels_notes_and_relationships_are_found_by_search() {
    let (_dir, store) = open();
    let note = mind_map(&store, "Journey");
    store.save_document(&note.id, &map().to_string(), None).unwrap();
    for word in ["trip", "friday", "booked", "ferry", "depends"] {
        let hits = store.search_notes(word, 10).unwrap();
        assert_eq!(hits.len(), 1, "{word}");
        assert_eq!(hits[0].note.kind, NoteKind::MindMap);
    }
    assert!(store.search_notes("mindTopic", 10).unwrap().is_empty(), "what a thing is made of is not its text");
}

#[test]
fn what_the_core_does_not_know_is_kept_as_it_was() {
    let (_dir, store) = open();
    let note = mind_map(&store, "Journey");
    store.save_document(&note.id, &map().to_string(), None).unwrap();
    let kept: Value = serde_json::from_str(&store.get_document(&note.id).unwrap().unwrap().content).unwrap();
    assert_eq!(kept, map());
}

#[test]
fn a_picture_in_a_topic_is_recorded_as_used() {
    let (_dir, store) = open();
    let note = mind_map(&store, "Pictures");
    let pixel = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==";
    let document = json!({"type": "doc", "content": [
        {"type": "mindTopic", "attrs": {"id": "t1"}, "content": [
            title("Pixel"),
            {"type": "image", "attrs": {"blockId": "i1", "src": pixel, "alt": "A pixel", "title": null}}]}]});
    store.save_document(&note.id, &document.to_string(), None).unwrap();

    let kept: Value = serde_json::from_str(&store.get_document(&note.id).unwrap().unwrap().content).unwrap();
    let src = kept["content"][0]["content"][1]["attrs"]["src"].as_str().unwrap().to_string();
    assert!(src.starts_with("heracles-image://local/"), "{src}");
    assert!(store.get_image(&src).unwrap().is_some());
    assert!(store.collect_unused_images(0).unwrap().is_empty(), "a picture on a map is in use");
}

#[test]
fn a_duplicate_is_a_mind_map_with_the_same_topics() {
    let (dir, store) = open();
    let note = mind_map(&store, "Trip map");
    store.save_document(&note.id, &map().to_string(), None).unwrap();
    let copy = store.duplicate_note(&note.id).unwrap();
    assert_eq!(copy.kind, NoteKind::MindMap);
    assert_eq!(copy.title, "Trip map (copy)");
    let copied: Value = serde_json::from_str(&store.get_document(&copy.id).unwrap().unwrap().content).unwrap();
    assert_eq!(copied, map());
    assert_eq!(count(&dir, "mind_maps"), 2);
    assert_eq!(store.search_notes("ferry", 10).unwrap().len(), 2);
}

#[test]
fn deleting_it_leaves_no_row_behind() {
    let (dir, store) = open();
    let note = mind_map(&store, "Trip map");
    store.trash_note(&note.id).unwrap();
    assert_eq!(store.get_note(&note.id).unwrap().unwrap().kind, NoteKind::MindMap, "in the trash it is still one");
    store.delete_note(&note.id).unwrap();
    assert_eq!(count(&dir, "mind_maps"), 0);
}

#[test]
fn a_mind_map_is_not_a_whiteboard_and_not_a_pdf() {
    let (_dir, store) = open();
    let page = store.create_note(NewNote::default()).unwrap();
    assert_eq!(page.kind, NoteKind::Page);
    let board = store.create_note(NewNote { kind: Some(NoteKind::Whiteboard), ..NewNote::default() }).unwrap();
    let note = mind_map(&store, "Trip map");
    assert_ne!(note.kind, board.kind);
    assert_eq!(store.note_file(&note.id).unwrap(), None);
}

// A page into a map and a map into a page, beside the note they are made of.

fn page(store: &Store, title: &str, content: Option<Value>) -> Note {
    let content = content.map(|content| content.to_string());
    store.create_note(NewNote { title: Some(title.into()), content, ..NewNote::default() }).unwrap()
}

/// The titles of the notes under `parent`, in their order.
fn children(store: &Store, parent: &str) -> Vec<String> {
    let mut notes: Vec<Note> =
        store.list_notes().unwrap().into_iter().filter(|note| note.parent_id.as_deref() == Some(parent)).collect();
    notes.sort_by_key(|note| note.position);
    notes.into_iter().map(|note| note.title).collect()
}

fn refusal<T: std::fmt::Debug>(result: Result<T, CoreError>) -> String {
    match result {
        Err(CoreError::Invalid(why)) => why,
        other => panic!("expected a refusal, got {other:?}"),
    }
}

fn stored_map(store: &Store, note: &Note) -> MindMap {
    MindMap::from_document(&Document::from_json(&store.get_document(&note.id).unwrap().unwrap().content).unwrap())
}

fn stored_text(store: &Store, note: &Note) -> String {
    Document::from_json(&store.get_document(&note.id).unwrap().unwrap().content).unwrap().plain_text()
}

fn save_map(store: &Store, note: &Note, map: &MindMap) {
    store.save_document(&note.id, &map.to_document().to_json(), None).unwrap();
}

fn weekend() -> Value {
    json!({"type": "doc", "content": [
        {"type": "heading", "attrs": {"level": 1}, "content": [{"type": "text", "text": "Friday"}]},
        {"type": "bulletList", "content": [{"type": "listItem", "content": [
            {"type": "paragraph", "content": [{"type": "text", "text": "Ferry"}]}]}]}]})
}

#[test]
fn a_map_is_made_of_a_page_beside_it() {
    let (_dir, store) = open();
    let source = page(&store, "Weekend", Some(weekend()));
    page(&store, "After", None);
    let before = store.get_document(&source.id).unwrap();

    let made = store.mind_map_from_page(&source.id).unwrap();
    assert_eq!(made.kind, NoteKind::MindMap);
    assert_eq!(made.title, "Weekend");
    assert_eq!(made.parent_id, source.parent_id);
    let parent = source.parent_id.clone().unwrap();
    assert_eq!(children(&store, &parent), ["Weekend", "Weekend", "After"]);
    assert_eq!(store.get_document(&source.id).unwrap(), before, "the page is as it was");

    let map = stored_map(&store, &made);
    assert_eq!(map.centre.plain_title(), "Weekend");
    assert_eq!(map.centre.children[0].plain_title(), "Friday");
    assert_eq!(map.centre.children[0].children[0].plain_title(), "Ferry");

    let board = store.create_note(NewNote { kind: Some(NoteKind::Whiteboard), ..NewNote::default() }).unwrap();
    assert_eq!(refusal(store.mind_map_from_page(&board.id)), "this note is not a page");
    assert_eq!(refusal(store.mind_map_from_page(&made.id)), "this note is not a page");
    store.trash_note(&source.id).unwrap();
    assert_eq!(refusal(store.mind_map_from_page(&source.id)), "this page is in the trash");
}

#[test]
fn a_page_is_made_of_a_map_beside_it() {
    let (_dir, store) = open();
    let note = mind_map(&store, "Trip map");
    store.save_document(&note.id, &map().to_string(), None).unwrap();
    page(&store, "After", None);
    let before = store.get_document(&note.id).unwrap();

    let made = store.page_from_mind_map(&note.id).unwrap();
    assert_eq!(made.kind, NoteKind::Page);
    assert_eq!(made.title, "Trip map");
    assert_eq!(made.parent_id, note.parent_id);
    assert_eq!(children(&store, note.parent_id.as_deref().unwrap()), ["Trip map", "Trip map", "After"]);
    assert_eq!(store.get_document(&note.id).unwrap(), before, "the map is as it was");

    let content: Value = serde_json::from_str(&store.get_document(&made.id).unwrap().unwrap().content).unwrap();
    let blocks = content["content"].as_array().unwrap();
    assert_eq!(blocks[0]["type"], "heading");
    assert!(blocks[0]["attrs"]["blockId"].is_string(), "its blocks have ids: {content}");
    assert_eq!(stored_text(&store, &made), "☐ flag Friday  booked\nFerry at 07:40\nFriday → Trip");

    let other = page(&store, "Plain", None);
    assert_eq!(refusal(store.page_from_mind_map(&other.id)), "this note is not a mind map");
    store.trash_note(&note.id).unwrap();
    assert_eq!(refusal(store.page_from_mind_map(&note.id)), "this mind map is in the trash");
}

#[test]
fn markdown_export_writes_headings_and_lists() {
    let (dir, store) = open();
    let mut boat = Topic::titled("Boat");
    boat.children.push(Topic::titled("Ferry"));
    let mut morning = Topic::titled("Morning");
    morning.children.push(boat);
    let mut friday = Topic::titled("Friday");
    friday.children.push(morning);
    let mut centre = Topic::titled("Trip");
    centre.children.push(friday);
    let note = mind_map(&store, "Trip");
    save_map(&store, &note, &MindMap { centre, ..MindMap::default() });

    let out = dir.path().join("out").join("Trip.md");
    store.export_markdown(&note.id, &out.to_string_lossy()).unwrap();
    let written = std::fs::read_to_string(&out).unwrap();
    assert_eq!(written, "# Friday\n\n## Morning\n\n### Boat\n\n- Ferry\n");
}

#[test]
fn a_topic_that_stands_for_a_note_is_written_with_the_notes_name() {
    let (dir, store) = open();
    let target = page(&store, "Ferry times", None);
    let standing = |href: String| Topic { href: Some(href), ..Topic::default() };
    let mut centre = Topic::titled("Trip");
    centre.children = vec![
        standing(format!("heracles://note/{}", target.id)),
        standing(format!("heracles://note/{}#block=b1", target.id)),
        standing("heracles://note/gone".into()),
        Topic { href: Some(format!("heracles://note/{}", target.id)), ..Topic::titled("Own words") },
    ];
    let note = mind_map(&store, "Trip");
    save_map(&store, &note, &MindMap { centre, ..MindMap::default() });

    let made = store.page_from_mind_map(&note.id).unwrap();
    assert_eq!(stored_text(&store, &made), "Ferry times\nFerry times\nMissing note\nOwn words");

    let out = dir.path().join("Trip.md");
    store.export_markdown(&note.id, &out.to_string_lossy()).unwrap();
    let written = std::fs::read_to_string(&out).unwrap();
    assert!(written.starts_with(&format!("# [Ferry times](heracles://note/{})\n", target.id)), "{written}");
    assert!(written.contains("# [Missing note](heracles://note/gone)"), "{written}");
    assert!(stored_map(&store, &note).centre.children[0].title.is_empty(), "the map itself is not changed");
}
