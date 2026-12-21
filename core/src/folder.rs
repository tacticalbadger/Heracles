//! A library kept in a folder: what crosses to the app.
//!
//! What is here touches no database. The work is in `store/folder`.

/// The Mac the app runs on, as it tells the core. `hardware` is what stays
/// the same for as long as it is the same Mac, and `name` is what the
/// person calls it.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Device {
    pub hardware: String,
    pub name: String,
}

/// What a library file was found to be.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum LibraryFileState {
    /// A whole library, of a schema this build knows.
    Good,
    /// Made by a newer version of Heracles. Nothing in it is taken.
    Newer,
    /// Not there, not a database, damaged, or not a library.
    Unreadable,
}

/// A library file, as looked at.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct LibraryFile {
    pub state: LibraryFileState,
    /// The library's id. `Some` only when the file is good, and so are the
    /// two after it.
    pub library_id: Option<String>,
    /// The file's own id, new each time a file is made.
    pub file_id: Option<String>,
    /// The name of the working copy that made it.
    pub written_by: Option<String>,
    /// True if the library holds nothing but the notebook it was born with.
    pub never_used: bool,
}

/// What joining a library file did to this library.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct JoinReport {
    /// How many things were stored from the file, whole or in part.
    pub taken: u32,
    /// How many things the join deleted.
    pub deleted: u32,
    /// The ids of the copies made of versions that were kept twice.
    pub kept_twice: Vec<String>,
    /// How many things of the file's were left for the next file, because
    /// the file does not account for them or they could not be stored here.
    pub left: u32,
    /// True if this library now holds something the file lacks: a thing the
    /// file has never heard of, or a change the file has not seen. A file
    /// made from it would then tell the folder something new. A thing the
    /// file has more of, and that could not be taken, does not make it true.
    pub ahead: bool,
}
