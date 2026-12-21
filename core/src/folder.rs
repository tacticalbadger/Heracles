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
