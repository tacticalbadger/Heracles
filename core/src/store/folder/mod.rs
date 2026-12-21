//! A library kept in a folder: the store's side of it.

mod identity;

use super::Store;
use crate::error::Result;
use crate::folder::Device;

#[uniffi::export]
impl Store {
    /// The library's id, or `None` until it is given a folder.
    pub fn folder_library_id(&self) -> Result<Option<String>> {
        self.read(|connection| identity::library_id(connection))
    }

    /// Give the library an id if it has none, and return it.
    pub fn folder_begin(&self, _device: Device) -> Result<String> {
        self.write(|tx, _| identity::begin(tx))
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
}
