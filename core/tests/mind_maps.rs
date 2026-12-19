//! A mind map: a note whose document holds the topics of a map.
//!
//! The core knows one thing of a mind map here: which notes are one. What
//! is on the map is nodes it keeps without knowing them, and it saves,
//! searches and copies their document as it does a page's.

use heracles_core::{NewNote, Note, NoteKind, Store};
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
