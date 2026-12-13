//! Files kept whole: a PDF imported as a note that shows it.
//!
//! The core never reads a PDF, so the files here are a PDF's first bytes
//! and filler, and the text is what an app would have read from one.

use heracles_core::{CoreError, NewNote, Note, NoteKind, PdfText, Store};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use tempfile::TempDir;

struct Setup {
    /// Where the files to import are written. Not the library's folder.
    outside: TempDir,
    library: TempDir,
    store: Store,
}

fn setup() -> Setup {
    let library = tempfile::tempdir().unwrap();
    let store = Store::open(library.path()).unwrap();
    Setup { outside: tempfile::tempdir().unwrap(), library, store }
}

impl Setup {
    /// A file with a PDF's first bytes and `filler` after them.
    fn pdf(&self, name: &str, filler: &str) -> String {
        self.file(name, format!("%PDF-1.4\n{filler}").as_bytes())
    }

    fn file(&self, name: &str, bytes: &[u8]) -> String {
        let path = self.outside.path().join(name);
        std::fs::write(&path, bytes).unwrap();
        path.to_string_lossy().into_owned()
    }

    fn import(&self, name: &str, filler: &str, pages: &[&str]) -> Note {
        self.store.import_pdf(&self.pdf(name, filler), None, text(pages)).unwrap()
    }

    /// Every file under the library's `files` folder, by its path from there.
    fn kept_files(&self) -> Vec<String> {
        fn walk(folder: &Path, root: &Path, found: &mut Vec<String>) {
            let Ok(entries) = std::fs::read_dir(folder) else { return };
            for entry in entries.flatten() {
                let path = entry.path();
                if path.is_dir() {
                    walk(&path, root, found);
                } else {
                    found.push(path.strip_prefix(root).unwrap().to_string_lossy().into_owned());
                }
            }
        }
        let root = self.library.path().join("files");
        let mut found = Vec::new();
        walk(&root, &root, &mut found);
        found.sort();
        found
    }

    fn count(&self, table: &str) -> i64 {
        let connection = rusqlite::Connection::open(self.library.path().join("heracles.db")).unwrap();
        connection.query_row(&format!("SELECT COUNT(*) FROM {table}"), [], |row| row.get(0)).unwrap()
    }

    fn notebook(&self) -> Note {
        let mut notebooks: Vec<Note> =
            self.store.list_notes().unwrap().into_iter().filter(|note| note.kind == NoteKind::Notebook).collect();
        notebooks.sort_by_key(|note| note.position);
        notebooks.remove(0)
    }
}

fn text(pages: &[&str]) -> PdfText {
    PdfText { pages: pages.iter().map(|page| page.to_string()).collect(), copyable: true }
}

fn sha256(bytes: &[u8]) -> String {
    Sha256::digest(bytes).iter().map(|byte| format!("{byte:02x}")).collect()
}

fn refusal<T: std::fmt::Debug>(result: Result<T, CoreError>) -> String {
    match result {
        Err(CoreError::Invalid(why)) => why,
        other => panic!("expected a refusal, got {other:?}"),
    }
}

#[test]
fn a_pdf_is_kept_whole_and_named_by_its_hash() {
    let setup = setup();
    let source = setup.pdf("Ferry timetable.pdf", "the pages");
    let bytes = std::fs::read(&source).unwrap();
    let note = setup.store.import_pdf(&source, None, text(&["Ferry times"])).unwrap();

    assert_eq!(note.kind, NoteKind::Pdf);
    assert_eq!(note.title, "Ferry timetable");
    assert_eq!(note.parent_id.as_deref(), Some(setup.notebook().id.as_str()));

    let file = setup.store.note_file(&note.id).unwrap().expect("a PDF note has a file");
    let hash = sha256(&bytes);
    assert_eq!(file.note_id, note.id);
    assert_eq!(file.hash, hash);
    assert_eq!(file.mime, "application/pdf");
    assert_eq!(file.byte_count, bytes.len() as i64);
    assert!(file.copyable && file.has_text);
    let expected: PathBuf = setup.library.path().join("files").join(&hash[..2]).join(&hash);
    assert_eq!(file.path.as_deref().map(Path::new), Some(expected.as_path()));
    assert_eq!(std::fs::read(expected).unwrap(), bytes);
    assert_eq!(setup.kept_files(), [format!("{}/{hash}", &hash[..2])], "and nothing is left of the copying");
}

#[test]
fn its_text_is_what_search_finds() {
    let setup = setup();
    let note = setup.import("Ferry timetable.pdf", "x", &["Ferry times\nMorning 07:40", "Winter sailings"]);
    for word in ["morn", "winter", "timetable"] {
        let hits = setup.store.search_notes(word, 10).unwrap();
        assert_eq!(hits.len(), 1, "{word}");
        assert_eq!(hits[0].note.id, note.id);
        assert_eq!(hits[0].note.kind, NoteKind::Pdf, "a hit says it is a PDF");
    }
    assert!(setup.store.search_notes("page", 10).unwrap().is_empty(), "nothing was written in that the PDF does not say");
}

#[test]
fn the_note_is_stored_as_a_page() {
    let setup = setup();
    let note = setup.import("a.pdf", "x", &["words"]);
    let connection = rusqlite::Connection::open(setup.library.path().join("heracles.db")).unwrap();
    let stored: String = connection.query_row("SELECT kind FROM notes WHERE id = ?1", [&note.id], |row| row.get(0)).unwrap();
    assert_eq!(stored, "page");
    assert_eq!(setup.store.get_note(&note.id).unwrap().unwrap().kind, NoteKind::Pdf);
    let listed = setup.store.list_notes().unwrap().into_iter().find(|listed| listed.id == note.id).unwrap();
    assert_eq!(listed.kind, NoteKind::Pdf);
}

#[test]
fn the_same_file_twice_is_stored_once() {
    let setup = setup();
    let first = setup.import("a.pdf", "same bytes", &["one"]);
    let second = setup.import("b.pdf", "same bytes", &["one"]);
    assert_ne!(first.id, second.id);
    let hash = |note: &Note| setup.store.note_file(&note.id).unwrap().unwrap().hash;
    assert_eq!(hash(&first), hash(&second));
    assert_eq!(setup.count("files"), 1);
    assert_eq!(setup.count("note_files"), 2);
    assert_eq!(setup.kept_files().len(), 1);
}

#[test]
fn a_pdf_without_text_has_no_document_and_says_so() {
    let setup = setup();
    let note = setup.import("scan.pdf", "pictures of pages", &["", "  "]);
    assert!(!setup.store.note_file(&note.id).unwrap().unwrap().has_text);
    let document = setup.store.get_document(&note.id).unwrap().unwrap();
    assert_eq!(document.revision, 0);
    assert_eq!(setup.count("documents"), 0);
}

#[test]
fn what_the_file_says_about_copying_is_kept() {
    let setup = setup();
    let source = setup.pdf("statement.pdf", "x");
    let mut read = text(&["Account 1234"]);
    read.copyable = false;
    let note = setup.store.import_pdf(&source, None, read).unwrap();
    let file = setup.store.note_file(&note.id).unwrap().unwrap();
    assert!(!file.copyable);
    assert!(file.has_text);
}

#[test]
fn it_goes_where_it_is_told() {
    let setup = setup();
    let section = setup
        .store
        .create_note(NewNote { kind: Some(NoteKind::Section), title: Some("Papers".into()), ..NewNote::default() })
        .unwrap();
    let note = setup.store.import_pdf(&setup.pdf("a.pdf", "x"), Some(&section.id), text(&["one"])).unwrap();
    assert_eq!(note.parent_id.as_deref(), Some(section.id.as_str()));
    // A name that is all extension is no name.
    let unnamed = setup.store.import_pdf(&setup.pdf(".pdf", "y"), None, text(&[])).unwrap();
    assert_eq!(unnamed.title, "PDF");
}

#[test]
fn a_file_that_is_not_a_pdf_is_refused() {
    let setup = setup();
    assert_eq!(refusal(setup.store.import_pdf(&setup.file("x.pdf", b"hello"), None, text(&[]))), "not a PDF");
    assert_eq!(refusal(setup.store.import_pdf(&setup.file("empty.pdf", b""), None, text(&[]))), "not a PDF");
    // Some PDFs have a few bytes before their first line. Past 1,024 it is not one.
    let near = [vec![b' '; 1_019], b"%PDF-1.7\n".to_vec()].concat();
    assert!(setup.store.import_pdf(&setup.file("near.pdf", &near), None, text(&[])).is_ok());
    let far = [vec![b' '; 1_020], b"%PDF-1.7\n".to_vec()].concat();
    assert_eq!(refusal(setup.store.import_pdf(&setup.file("far.pdf", &far), None, text(&[]))), "not a PDF");
}

#[test]
fn nothing_is_left_behind_by_an_import_that_fails() {
    let setup = setup();
    let before = setup.store.list_notes().unwrap().len();
    assert!(setup.store.import_pdf(&setup.file("x.pdf", b"hello"), None, text(&["a"])).is_err());
    let no_parent = setup.store.import_pdf(&setup.pdf("a.pdf", "x"), Some("no such note"), text(&["a"]));
    assert!(matches!(no_parent, Err(CoreError::NotFound { .. })), "{no_parent:?}");
    assert!(setup.store.import_pdf(&setup.outside.path().join("missing.pdf").to_string_lossy(), None, text(&[])).is_err());

    assert_eq!(setup.kept_files(), Vec::<String>::new());
    assert_eq!(setup.count("files"), 0);
    assert_eq!(setup.count("note_files"), 0);
    assert_eq!(setup.store.list_notes().unwrap().len(), before);
}

#[test]
fn a_pdf_notes_text_cannot_be_changed() {
    let setup = setup();
    let note = setup.import("a.pdf", "x", &["what the PDF says"]);
    let before = setup.store.get_document(&note.id).unwrap().unwrap();
    let other = r#"{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"mine"}]}]}"#;
    assert_eq!(refusal(setup.store.save_document(&note.id, other, None)), "a PDF's text cannot be changed");
    assert_eq!(setup.store.get_document(&note.id).unwrap().unwrap(), before);
}

#[test]
fn import_file_sends_a_pdf_to_its_own_door() {
    let setup = setup();
    let before = setup.store.list_notes().unwrap().len();
    let refused = refusal(setup.store.import_file(&setup.pdf("a.PDF", "x"), None));
    assert_eq!(refused, "a PDF is imported with its text: use import_pdf");
    assert_eq!(setup.store.list_notes().unwrap().len(), before);
    assert!(heracles_core::import_extensions().contains(&"pdf".to_string()));
}

#[test]
fn the_file_comes_back_out_byte_for_byte() {
    let setup = setup();
    let source = setup.pdf("a.pdf", "every byte \u{0} of it");
    let note = setup.store.import_pdf(&source, None, text(&["a"])).unwrap();
    let out = setup.outside.path().join("out").join("copy.pdf");
    std::fs::create_dir_all(out.parent().unwrap()).unwrap();
    setup.store.export_note_file(&note.id, &out.to_string_lossy()).unwrap();
    assert_eq!(std::fs::read(&out).unwrap(), std::fs::read(&source).unwrap());

    let page = setup.store.create_note(NewNote::default()).unwrap();
    assert_eq!(refusal(setup.store.export_note_file(&page.id, &out.to_string_lossy())), "this note is not a PDF");
    assert_eq!(setup.store.note_file(&page.id).unwrap(), None);
    assert_eq!(setup.store.note_file("no such note").unwrap(), None);
}

#[test]
fn a_file_gone_from_the_folder_has_no_path() {
    let setup = setup();
    let note = setup.import("a.pdf", "x", &["a"]);
    let file = setup.store.note_file(&note.id).unwrap().unwrap();
    std::fs::remove_file(file.path.unwrap()).unwrap();
    let file = setup.store.note_file(&note.id).unwrap().unwrap();
    assert_eq!(file.path, None);
    let out = setup.outside.path().join("copy.pdf");
    assert!(setup.store.export_note_file(&note.id, &out.to_string_lossy()).is_err());
}
