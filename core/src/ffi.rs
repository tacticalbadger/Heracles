//! The parts of the Swift interface that need a shape of their own.
//!
//! Most of the store is exported as it is. What lives here is the
//! constructor, the few methods whose Rust signatures borrow optional
//! strings (exported under the same names with owned arguments), and
//! constants Swift would otherwise have to copy.

use crate::error::Result;
use crate::model::{IMAGE_URL_SCHEME, Note, PdfText, StoredDocument, Task};
use crate::store::Store;
use std::sync::Arc;

#[uniffi::export]
impl Store {
    /// Open the library in `data_dir`, creating it on first use.
    #[uniffi::constructor]
    pub fn new(data_dir: String) -> Result<Arc<Store>> {
        Ok(Arc::new(Store::open(data_dir)?))
    }

    /// Set a note's icon, or clear it with `nil`.
    #[uniffi::method(name = "set_note_icon")]
    pub fn ffi_set_note_icon(&self, id: &str, icon: Option<String>) -> Result<Note> {
        self.set_note_icon(id, icon.as_deref())
    }

    /// Put a note under `parent_id`, before the sibling `before_id` or at the
    /// end. Moving a note into itself or its own subtree changes nothing.
    #[uniffi::method(name = "move_note")]
    pub fn ffi_move_note(&self, id: &str, parent_id: Option<String>, before_id: Option<String>) -> Result<Note> {
        self.move_note(id, parent_id.as_deref(), before_id.as_deref())
    }

    /// Save a note's content. Returns once the write is committed. `origin`
    /// comes back in the change feed, so an editor can tell its own save
    /// from someone else's.
    #[uniffi::method(name = "save_document")]
    pub fn ffi_save_document(&self, note_id: &str, content: &str, origin: Option<String>) -> Result<StoredDocument> {
        self.save_document(note_id, content, origin.as_deref())
    }

    /// Save a note's content from an editor that began from the document at
    /// revision `based_on`. A version from the folder stored since is kept
    /// first as a copy beside the note, and the copy is announced too.
    #[uniffi::method(name = "save_document_from")]
    pub fn ffi_save_document_from(
        &self,
        note_id: &str,
        content: &str,
        origin: Option<String>,
        based_on: i64,
    ) -> Result<StoredDocument> {
        self.save_document_from(note_id, content, origin.as_deref(), based_on)
    }

    /// Create a page from a file: Markdown, HTML, a Word document, an Excel
    /// workbook, or CSV; or a mind map from an OPML or FreeMind file.
    /// `import_extensions()` lists what is read, and a PDF, which goes to
    /// `import_pdf`. The note is named for the file, and a page's pictures
    /// are brought into the image store. With no parent it goes in the
    /// first notebook.
    #[uniffi::method(name = "import_file")]
    pub fn ffi_import_file(&self, path: &str, parent_id: Option<String>) -> Result<Note> {
        self.import_file(path, parent_id.as_deref())
    }

    /// Keep a PDF whole in the library and make the note that shows it.
    /// The core reads no PDF: `text` is what the app read from this one,
    /// the text of each page in order and whether the PDF lets its text be
    /// copied. With no parent the note goes in the first notebook.
    #[uniffi::method(name = "import_pdf")]
    pub fn ffi_import_pdf(&self, path: &str, parent_id: Option<String>, text: PdfText) -> Result<Note> {
        self.import_pdf(path, parent_id.as_deref(), text)
    }

    /// Write a note's content to `destination` as Markdown. Its images are
    /// copied into a folder beside the file and linked from there.
    #[uniffi::method(name = "export_markdown")]
    pub fn ffi_export_markdown(&self, note_id: &str, destination: &str) -> Result<()> {
        self.export_markdown(note_id, destination)
    }

    /// Write a mind map to `destination` as OPML: every topic, with its
    /// note as text and its link.
    #[uniffi::method(name = "export_opml")]
    pub fn ffi_export_opml(&self, note_id: &str, destination: &str) -> Result<()> {
        self.export_opml(note_id, destination)
    }

    /// Every kind of move: reorder within a column or parent, change column,
    /// promote a subtask to a card, or put a task under another. Give a
    /// parent for a subtask, otherwise a column. `before_id` is the sibling
    /// to land in front of, or `nil` for the end.
    #[uniffi::method(name = "move_task")]
    pub fn ffi_move_task(
        &self,
        id: &str,
        column_id: Option<String>,
        parent_task_id: Option<String>,
        before_id: Option<String>,
    ) -> Result<Task> {
        self.move_task(id, column_id.as_deref(), parent_task_id.as_deref(), before_id.as_deref())
    }
}

/// The URL scheme of images in the image store, for the handler that serves
/// them to the editor.
#[uniffi::export]
pub fn image_url_scheme() -> String {
    IMAGE_URL_SCHEME.to_string()
}
