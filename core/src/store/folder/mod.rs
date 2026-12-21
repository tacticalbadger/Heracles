//! A library kept in a folder: the store's side of it.

mod apply;
mod counts;
mod file;
mod identity;
mod join;
mod parts;
mod read;
mod stamp;
mod twice;

/// What the core's own tests reach from outside the crate. It is not part
/// of the core's interface, and none of it crosses to Swift.
#[doc(hidden)]
pub mod internals {
    pub use super::counts::{Counts, Order};
    pub use super::parts::{Kind, Thing, hash, things};
}

use super::{Store, now};
use crate::error::Result;
use crate::folder::{Device, JoinReport, LibraryFile};

/// Look at a library file, copied out of the folder to a private place:
/// whether it is good, newer than this build, or unreadable. The copy may
/// be changed. It never fails: whatever goes wrong makes it unreadable.
#[uniffi::export]
pub fn folder_inspect(path: String) -> LibraryFile {
    file::inspect(&path)
}

#[uniffi::export]
impl Store {
    /// The library's id, or `None` until it is given a folder.
    pub fn folder_library_id(&self) -> Result<Option<String>> {
        self.read(identity::library_id)
    }

    /// Give the library an id if it has none, and return it. This working
    /// copy is given its id in the same write, so a library with a folder
    /// always knows which working copy it is.
    pub fn folder_begin(&self, device: Device) -> Result<String> {
        self.write(|tx, _| {
            identity::copy_id(tx, &device)?;
            identity::begin(tx)
        })
    }

    /// This working copy's id, made on first asking. It is a new one when
    /// the database has been carried to another Mac.
    pub fn folder_copy_id(&self, device: Device) -> Result<String> {
        self.write(|tx, _| identity::copy_id(tx, &device))
    }

    /// True if the library holds nothing but the notebook it was born with.
    pub fn folder_never_used(&self) -> Result<bool> {
        self.read(identity::never_used)
    }

    /// Count what changed since the last stamp, as this working copy's
    /// changes. True if anything was counted. It announces nothing.
    pub fn folder_stamp(&self, device: Device) -> Result<bool> {
        self.folder_stamp_at(device, now())
    }

    /// Stamp, then make the library file at `path`, a whole copy of the
    /// database with an id of its own, and return that id. Whatever is at
    /// `path` is replaced. The library must have an id.
    pub fn folder_write_file(&self, path: String, device: Device) -> Result<String> {
        file::write(self, &path, &device, &now())
    }

    /// Take in the library file at `path`, a private copy of the folder's
    /// file that `folder_inspect` calls good and that is this library's.
    /// Anything else is refused, and nothing is changed.
    ///
    /// What the file holds and this library lacks is stored, thing by
    /// thing, in one write: all of it or none, and the windows hear of it
    /// in one batch. A join that would break a rule of the database fails
    /// with `CoreError::Join`, and changes nothing either.
    pub fn folder_join(&self, path: String, device: Device) -> Result<JoinReport> {
        join::join(self, &path, &device, &now(), None)
    }
}

// Deciding what is gone against there, and deleting it.
mod delete;
mod gone;

impl Store {
    /// `folder_join`, deleting exactly the things `only` names in place of
    /// those the join decided to delete. It exists for the core's tests, to
    /// show that a join refuses a delete the database would carry further.
    #[doc(hidden)]
    pub fn folder_join_deleting(&self, path: String, device: Device, only: Vec<String>) -> Result<JoinReport> {
        join::join(self, &path, &device, &now(), Some(&only))
    }
}

impl Store {
    /// `folder_stamp` at a time the caller gives, for the core's tests.
    #[doc(hidden)]
    pub fn folder_stamp_at(&self, device: Device, now: String) -> Result<bool> {
        // Nothing is recorded in the changes, so nothing is announced.
        self.write(|tx, _| {
            let copy = identity::copy_id(tx, &device)?;
            stamp::stamp(tx, &copy, &now)
        })
    }
}
