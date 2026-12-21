//! A different library: the folder holds another library than this one,
//! and this Mac's notes are added to it.

use super::super::Store;
use super::file::inspect;
use super::identity::{library_id, meta, set_meta};
use super::join;
use crate::error::{CoreError, Result};
use crate::folder::{Device, JoinReport, LibraryFileState};
use rusqlite::Connection;

/// The ids this library had before the one it has, in the order it had
/// them, each once.
pub(super) fn former_ids(connection: &Connection) -> Result<Vec<String>> {
    match meta(connection, "former")? {
        None => Ok(Vec::new()),
        Some(text) => serde_json::from_str(&text)
            .map_err(|error| CoreError::invalid(format!("the library's former ids are not a list: {error}"))),
    }
}

/// True if a file with the library id `id` belongs to this library: it is
/// the id this library has, or one it had before.
pub(super) fn is_ours(connection: &Connection, id: Option<&str>) -> Result<bool> {
    if library_id(connection)?.as_deref() == id {
        return Ok(true);
    }
    let Some(id) = id else { return Ok(false) };
    Ok(former_ids(connection)?.iter().any(|had| had == id))
}

/// "Add This Mac's Notes to It": the file's library id becomes this
/// library's, the one it had is remembered, and the file is joined.
///
/// The join makes its own write, so the id is changed in a write before it.
/// If the join then fails, the id and the ids remembered are put back as
/// they were, and the library is what it was. A file that is not good is
/// refused before anything is changed.
pub(super) fn add_to(store: &Store, path: &str, device: &Device, now: &str) -> Result<JoinReport> {
    let looked = inspect(path);
    let Some(theirs) = looked.library_id.filter(|_| looked.state == LibraryFileState::Good) else {
        return Err(CoreError::invalid("the file is not a library file this version of Heracles can take in"));
    };

    let was = store.write(|tx, _| {
        let was = (library_id(tx)?, meta(tx, "former")?);
        if let Some(ours) = &was.0
            && *ours != theirs
        {
            let mut former = former_ids(tx)?;
            if !former.contains(ours) {
                former.push(ours.clone());
            }
            let former = serde_json::to_string(&former).map_err(|error| CoreError::invalid(error.to_string()))?;
            set_meta(tx, "former", &former)?;
        }
        set_meta(tx, "library", &theirs)?;
        Ok(was)
    })?;

    let joined = join::join(store, path, device, now, None);
    if joined.is_err() {
        let (library, former) = was;
        store.write(|tx, _| {
            put_back(tx, "library", library.as_deref())?;
            put_back(tx, "former", former.as_deref())
        })?;
    }
    joined
}

/// Set a key of `folder_meta` to what it was, or remove it if it was not
/// there.
fn put_back(tx: &Connection, key: &str, value: Option<&str>) -> Result<()> {
    match value {
        Some(value) => set_meta(tx, key, value),
        None => {
            tx.execute("DELETE FROM folder_meta WHERE key = ?1", [key])?;
            Ok(())
        }
    }
}
