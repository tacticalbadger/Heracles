//! A library kept in a folder: the store's side of it.

mod counts;
mod identity;
mod parts;
mod stamp;

/// What the core's own tests reach from outside the crate. It is not part
/// of the core's interface, and none of it crosses to Swift.
#[doc(hidden)]
pub mod internals {
    pub use super::counts::{Counts, Order};
    pub use super::parts::{Kind, Thing, hash, things};
}

use super::{Store, now};
use crate::error::Result;
use crate::folder::Device;

#[uniffi::export]
impl Store {
    /// The library's id, or `None` until it is given a folder.
    pub fn folder_library_id(&self) -> Result<Option<String>> {
        self.read(|connection| identity::library_id(connection))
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
        self.read(|connection| identity::never_used(connection))
    }

    /// Count what changed since the last stamp, as this working copy's
    /// changes. True if anything was counted. It announces nothing.
    pub fn folder_stamp(&self, device: Device) -> Result<bool> {
        self.folder_stamp_at(device, now())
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
