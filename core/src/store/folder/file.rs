//! The library file: a whole copy of the database in one file, with no log
//! beside it, carrying the stamp of exactly what is in it. And the look at
//! such a file that says whether it may be taken in.

use super::super::{Store, lock, new_id, query_optional, schema};
use super::identity::{copy_id, library_id, meta, never_used, set_meta};
use super::stamp::stamp;
use crate::error::{CoreError, Result};
use crate::folder::{Device, LibraryFile, LibraryFileState};
use rusqlite::{Connection, OpenFlags, TransactionBehavior};

/// Make the library file at `path` and return its id.
///
/// The store is held from the stamp to the last byte of the copy, so a
/// change cannot slip in between and travel with no count. Nothing is
/// announced: nothing the windows show has changed.
pub(super) fn write(store: &Store, path: &str, device: &Device, now: &str) -> Result<String> {
    let id = {
        let mut connection = lock(&store.connection);
        let tx = connection.transaction_with_behavior(TransactionBehavior::Immediate)?;
        if library_id(&tx)?.is_none() {
            return Err(CoreError::invalid("the library has no folder, so it makes no library file"));
        }
        let copy = copy_id(&tx, device)?;
        stamp(&tx, &copy, now)?;
        let id = new_id();
        set_meta(&tx, "file", &id)?;
        tx.commit()?;

        // The copy is made from the database as the connection sees it, log
        // and all; the log is folded in first so that it stays short.
        connection.query_row("PRAGMA wal_checkpoint(TRUNCATE)", [], |_| Ok(()))?;
        match std::fs::remove_file(path) {
            Err(error) if error.kind() != std::io::ErrorKind::NotFound => return Err(error.into()),
            _ => {}
        }
        connection.execute("VACUUM INTO ?1", [path])?;
        id
    };

    // The copy keeps the working copy's way of logging. A file that travels
    // keeps none, so that whoever opens it makes nothing beside it.
    let made = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX)?;
    made.pragma_update(None, "journal_mode", "DELETE")?;
    made.close().map_err(|(_, error)| error)?;
    Ok(id)
}

/// Look at the library file at `path`, a private copy that this may change.
/// Whatever goes wrong, the file is `Unreadable`.
pub(crate) fn inspect(path: &str) -> LibraryFile {
    let state = |state| LibraryFile { state, library_id: None, file_id: None, written_by: None, never_used: false };
    match look(path) {
        Ok(Some(file)) => file,
        Ok(None) => state(LibraryFileState::Newer),
        Err(_) => state(LibraryFileState::Unreadable),
    }
}

/// The file as it was found, `None` if it is newer than this build, or an
/// error for anything that makes it unreadable.
fn look(path: &str) -> Result<Option<LibraryFile>> {
    // Opened without being made: a file that is not there stays not there.
    let mut connection =
        Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX)?;

    // Read before anything that could change the file.
    let version: u32 = connection.pragma_query_value(None, "user_version", |row| row.get(0))?;
    let present = schema::present_version();
    if version > present {
        return Ok(None);
    }
    if version < present {
        // The sixth schema is the first a library file can have, so nothing
        // can be brought forward yet. This is untested until there is a
        // seventh.
        schema::prepare(&mut connection)?;
    }

    let checked: String = connection.query_row("PRAGMA quick_check", [], |row| row.get(0))?;
    if checked != "ok" {
        return Err(CoreError::invalid("the library file is damaged"));
    }
    // A file with no `folder_meta` at all, another program's or an older
    // Heracles database, errors here as well, and is unreadable the same.
    let Some(library) = library_id(&connection)? else {
        return Err(CoreError::invalid("the file is not a library file"));
    };
    let broken = query_optional(&connection, "PRAGMA foreign_key_check", [], |_| Ok(()))?;
    if broken.is_some() {
        return Err(CoreError::invalid("the library file names what it does not hold"));
    }

    let written_by = query_optional(
        &connection,
        "SELECT name FROM folder_copies WHERE id = (SELECT value FROM folder_meta WHERE key = 'copy')",
        [],
        |row| row.get(0),
    )?;
    Ok(Some(LibraryFile {
        state: LibraryFileState::Good,
        library_id: Some(library),
        file_id: meta(&connection, "file")?,
        written_by,
        never_used: never_used(&connection)?,
    }))
}
