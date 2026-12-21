//! Pictures and PDFs, carried both ways between this Mac and the folder.
//!
//! A file in either place is named by the hash of its bytes, and is never
//! changed. What goes into the folder goes whole, by a rename. What comes
//! out of it is taken only if its bytes hash to its name: a service may
//! show a file before it has brought all of it.

use super::super::images::image_hash;
use super::super::{Store, new_id, query_ids};
use super::identity::meta;
use super::place::copy_into;
use crate::error::{CoreError, Result};
use crate::folder::CarryReport;
use rusqlite::OptionalExtension;
use sha2::{Digest, Sha256};
use std::io::{ErrorKind, Read, Write};
use std::path::{Path, PathBuf};

/// The two kinds of file, by the folder each is kept in.
#[derive(Clone, Copy)]
enum Kind {
    Picture,
    Pdf,
}

impl Kind {
    fn folder(self) -> &'static str {
        match self {
            Kind::Picture => "images",
            Kind::Pdf => "files",
        }
    }

    fn here(self, store: &Store, hash: &str) -> PathBuf {
        match self {
            Kind::Picture => store.image_file(hash),
            Kind::Pdf => store.file_path(hash),
        }
    }
}

fn there(folder: &Path, kind: Kind, hash: &str) -> PathBuf {
    folder.join(kind.folder()).join(&hash[..2]).join(hash)
}

/// Make `<folder>/<kind>/<two hex>` where it is not there, one level at a
/// time. The chosen folder itself is never made: if it went away during the
/// round, this fails rather than build an empty one in its place.
fn make_folders_for(folder: &Path, kind: Kind, hash: &str) -> Result<()> {
    let kind_folder = folder.join(kind.folder());
    for made in [kind_folder.clone(), kind_folder.join(&hash[..2])] {
        match std::fs::create_dir(&made) {
            Err(error) if error.kind() != ErrorKind::AlreadyExists => return Err(error.into()),
            _ => {}
        }
    }
    Ok(())
}

pub(super) fn carry(store: &Store, folder: &Path) -> Result<CarryReport> {
    // A folder that is not there is an error before anything is made in it.
    if !std::fs::metadata(folder)?.is_dir() {
        return Err(CoreError::invalid("the library folder is not a folder"));
    }
    let (copy_id, used) = store.read(|connection| {
        let copy_id = meta(connection, "copy")?;
        let pictures = query_ids(connection, "SELECT DISTINCT hash FROM document_images ORDER BY hash", [])?;
        let pdfs = query_ids(connection, "SELECT DISTINCT hash FROM note_files ORDER BY hash", [])?;
        Ok((copy_id, [(Kind::Picture, pictures), (Kind::Pdf, pdfs)]))
    })?;
    let Some(copy_id) = copy_id else {
        return Err(CoreError::invalid("the library has no folder, so it carries nothing"));
    };

    let mut report = CarryReport::default();
    for (kind, hashes) in used {
        // A hash that is not one names no file: it is never made a path.
        for hash in hashes.iter().filter_map(|hash| image_hash(hash)) {
            let here = kind.here(store, hash);
            let there = there(folder, kind, hash);
            match (here.is_file(), there.is_file()) {
                (true, false) => {
                    make_folders_for(folder, kind, hash)?;
                    copy_into(&here, folder, &copy_id, &there)?;
                    report.put_in += 1;
                }
                (false, true) => match bring(store, &there, &here, hash)? {
                    true => report.brought.push(hash.to_string()),
                    false => report.waiting += 1,
                },
                (false, false) => report.waiting += 1,
                (true, true) => {}
            }
        }
    }
    report.removed = let_go(store, folder)?;
    Ok(report)
}

/// Copy the folder's file at `there` to a private name here, hashing it on
/// the way, and give it its name only if the hash is that name. False if
/// it is not: the copy is removed, and the file waits for a later carry.
fn bring(store: &Store, there: &Path, here: &Path, hash: &str) -> Result<bool> {
    let incoming = store.incoming_dir();
    std::fs::create_dir_all(&incoming)?;
    let copy = incoming.join(new_id());
    let brought = (|| -> std::io::Result<bool> {
        let mut from = std::fs::File::open(there)?;
        let mut to = std::fs::File::create(&copy)?;
        let mut hasher = Sha256::new();
        let mut piece = vec![0; 64 * 1024];
        loop {
            let read = from.read(&mut piece)?;
            if read == 0 {
                break;
            }
            hasher.update(&piece[..read]);
            to.write_all(&piece[..read])?;
        }
        let found: String = hasher.finalize().iter().map(|byte| format!("{byte:02x}")).collect();
        if found != hash {
            return Ok(false);
        }
        to.sync_all()?;
        drop(to);
        std::fs::create_dir_all(here.parent().expect("a kept file always has a folder"))?;
        std::fs::rename(&copy, here)?;
        Ok(true)
    })();
    match brought {
        Ok(true) => Ok(true),
        Ok(false) => {
            let _ = std::fs::remove_file(&copy);
            Ok(false)
        }
        Err(error) => {
            let _ = std::fs::remove_file(&copy);
            Err(error.into())
        }
    }
}

/// Remove from the folder every PDF this Mac has let go of, unless a note
/// here shows it again, and forget each one. Returns how many were removed.
///
/// Done in one write, so that an import of the same file cannot come
/// between the asking and the removing.
fn let_go(store: &Store, folder: &Path) -> Result<u32> {
    store.write(|tx, _| {
        let mut removed = 0;
        for hash in query_ids(tx, "SELECT hash FROM folder_let_go ORDER BY hash", [])? {
            let shown = tx
                .query_row("SELECT 1 FROM note_files WHERE hash = ?1 LIMIT 1", [&hash], |_| Ok(()))
                .optional()?
                .is_some();
            if !shown && let Some(hash) = image_hash(&hash) {
                match std::fs::remove_file(there(folder, Kind::Pdf, hash)) {
                    Ok(()) => removed += 1,
                    Err(error) if error.kind() == ErrorKind::NotFound => {}
                    Err(error) => return Err(error.into()),
                }
            }
            tx.execute("DELETE FROM folder_let_go WHERE hash = ?1", [&hash])?;
        }
        Ok(removed)
    })
}
