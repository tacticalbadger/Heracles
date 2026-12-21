//! Who is who: the library's id, and each working copy's id and name.

use super::super::{new_id, query_optional};
use crate::error::Result;
use crate::folder::Device;
use rusqlite::{Connection, params};
use sha2::{Digest, Sha256};

/// The library's id, once it has been given a folder.
pub(super) fn library_id(connection: &Connection) -> Result<Option<String>> {
    meta(connection, "library")
}

/// Give the library an id if it has none. Either way, return it.
pub(super) fn begin(tx: &Connection) -> Result<String> {
    if let Some(id) = library_id(tx)? {
        return Ok(id);
    }
    let id = new_id();
    set_meta(tx, "library", &id)?;
    Ok(id)
}

/// This working copy's id: the one recorded, if it was made for this
/// hardware, and otherwise a new one.
pub(super) fn copy_id(tx: &Connection, device: &Device) -> Result<String> {
    if let Some(id) = meta(tx, "copy")?
        && id.split_once('-').is_some_and(|(hardware, _)| hardware == hardware_part(device))
    {
        remember(tx, &id, &device.name)?;
        return Ok(id);
    }
    fresh_copy_id(tx, device)
}

/// A new id for this working copy, whatever it had.
pub(super) fn fresh_copy_id(tx: &Connection, device: &Device) -> Result<String> {
    let random = new_id().replace('-', "");
    let id = format!("{}-{}", hardware_part(device), &random[..8]);
    set_meta(tx, "copy", &id)?;
    remember(tx, &id, &device.name)?;
    Ok(id)
}

/// The id a thing derives from what it is made of, the same on every Mac:
/// the first 16 bytes of the SHA-256 of the tag and the two parts, with a
/// 0x1F between them, written as a uuid.
#[allow(dead_code)] // The join and kept-twice tasks use it.
pub(super) fn derived_id(tag: &str, a: &str, b: &str) -> String {
    let mut hasher = Sha256::new();
    hasher.update(tag.as_bytes());
    hasher.update([0x1F]);
    hasher.update(a.as_bytes());
    hasher.update([0x1F]);
    hasher.update(b.as_bytes());
    let digest = hasher.finalize();
    let mut bytes = [0u8; 16];
    bytes.copy_from_slice(&digest[..16]);
    uuid::Uuid::from_bytes(bytes).to_string()
}

/// The note that is the GitHub board, if there is one.
pub(super) fn board_id(connection: &Connection) -> Result<Option<String>> {
    query_optional(connection, "SELECT note_id FROM github_board", [], |row| row.get(0))
}

/// True if the only note is a notebook named `Notebook`, not counting the
/// GitHub board.
pub(super) fn never_used(connection: &Connection) -> Result<bool> {
    let board = board_id(connection)?;
    let mut statement = connection.prepare("SELECT kind, title FROM notes WHERE id IS NOT ?1")?;
    let notes = statement
        .query_map([board], |row| Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?)))?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(matches!(notes.as_slice(), [(kind, title)] if kind == "notebook" && title == "Notebook"))
}

/// The first 8 hex characters of the SHA-256 of the hardware's name.
fn hardware_part(device: &Device) -> String {
    let digest = Sha256::digest(device.hardware.as_bytes());
    digest.iter().take(4).map(|byte| format!("{byte:02x}")).collect()
}

/// Record a working copy's name the first time it is seen, and never again.
fn remember(tx: &Connection, id: &str, name: &str) -> Result<()> {
    tx.execute("INSERT OR IGNORE INTO folder_copies (id, name) VALUES (?1, ?2)", params![id, name])?;
    Ok(())
}

pub(super) fn meta(connection: &Connection, key: &str) -> Result<Option<String>> {
    query_optional(connection, "SELECT value FROM folder_meta WHERE key = ?1", [key], |row| row.get(0))
}

pub(super) fn set_meta(tx: &Connection, key: &str, value: &str) -> Result<()> {
    tx.execute("INSERT OR REPLACE INTO folder_meta (key, value) VALUES (?1, ?2)", params![key, value])?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_derived_id_is_the_same_wherever_it_is_worked_out() {
        let digest = Sha256::digest(b"heracles-kept-twice\x1fa\x1fb");
        let hex: String = digest.iter().take(16).map(|byte| format!("{byte:02x}")).collect();
        let expected = format!("{}-{}-{}-{}-{}", &hex[0..8], &hex[8..12], &hex[12..16], &hex[16..20], &hex[20..32]);

        let derived = derived_id("heracles-kept-twice", "a", "b");
        assert_eq!(derived, expected);
        assert_eq!(derived.len(), 36);
    }
}
