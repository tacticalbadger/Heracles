//! What the library-folder tests share: a Mac is a working copy in a
//! throwaway folder, with the device it says it is.
//!
//! The Macs are invented: `Study MacBook`, `Kitchen MacBook`, `Loft iMac`.

use heracles_core::doc::Document;
use heracles_core::store::DATABASE_FILE;
use heracles_core::{Device, NewNote, Note, Store};
use serde_json::json;
use std::path::PathBuf;
use tempfile::TempDir;

pub const STUDY: &str = "Study MacBook";
pub const KITCHEN: &str = "Kitchen MacBook";
pub const LOFT: &str = "Loft iMac";

pub struct Mac {
    pub dir: TempDir,
    pub store: Store,
    pub device: Device,
}

/// A Mac whose hardware and name are both `name`. Its library has no id.
pub fn mac(name: &str) -> Mac {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    Mac { dir, store, device: Device { hardware: name.to_string(), name: name.to_string() } }
}

/// A page whose document is one paragraph of `text`.
pub fn page(store: &Store, title: &str, text: &str) -> Note {
    let content = json!({"type": "doc", "content": [
        {"type": "paragraph", "content": [{"type": "text", "text": text}]}
    ]})
    .to_string();
    store
        .create_note(NewNote { title: Some(title.to_string()), content: Some(content), ..NewNote::default() })
        .unwrap()
}

/// The document's plain text.
pub fn text_of(store: &Store, id: &str) -> String {
    let stored = store.get_document(id).unwrap().expect("the note has a document");
    Document::from_json(&stored.content).unwrap().plain_text()
}

/// A second connection to the working database, for looking.
pub fn raw(mac: &Mac) -> rusqlite::Connection {
    rusqlite::Connection::open(mac.dir.path().join(DATABASE_FILE)).unwrap()
}

/// A library file made from the Mac's library, at a new path in its folder.
/// The library is given its id first if it has none.
pub fn file_of(mac: &Mac) -> PathBuf {
    if mac.store.folder_library_id().unwrap().is_none() {
        mac.store.folder_begin(mac.device.clone()).unwrap();
    }
    let path = mac.dir.path().join(format!("made-{}.heracles", uuid::Uuid::new_v4()));
    mac.store.folder_write_file(path.to_string_lossy().into_owned(), mac.device.clone()).unwrap();
    path
}
