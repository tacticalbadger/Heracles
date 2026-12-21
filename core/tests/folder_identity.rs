//! A library kept in a folder: who is who.

mod support;

use heracles_core::{Device, NewNote, NoteKind};
use sha2::{Digest, Sha256};
use support::folder::{KITCHEN, STUDY, mac, page, raw};

fn first_eight_hex(text: &str) -> String {
    Sha256::digest(text.as_bytes()).iter().take(4).map(|byte| format!("{byte:02x}")).collect()
}

fn looks_like_a_copy_id(id: &str) -> bool {
    let bytes = id.as_bytes();
    bytes.len() == 17
        && bytes[8] == b'-'
        && id.chars().filter(|c| *c != '-').all(|c| matches!(c, '0'..='9' | 'a'..='f'))
}

#[test]
fn a_library_has_no_id_until_it_is_given_a_folder() {
    let mac = mac(STUDY);
    assert_eq!(mac.store.folder_library_id().unwrap(), None);
    let id = mac.store.folder_begin(mac.device.clone()).unwrap();
    assert!(uuid::Uuid::parse_str(&id).is_ok(), "{id}");
    assert_eq!(uuid::Uuid::parse_str(&id).unwrap().get_version_num(), 4);
    assert_eq!(mac.store.folder_begin(mac.device.clone()).unwrap(), id);
    assert_eq!(mac.store.folder_library_id().unwrap(), Some(id));

    let copy: String =
        raw(&mac).query_row("SELECT value FROM folder_meta WHERE key = 'copy'", [], |row| row.get(0)).unwrap();
    assert_eq!(copy, mac.store.folder_copy_id(mac.device.clone()).unwrap(), "the working copy has its id too");
}

#[test]
fn a_working_copy_id_is_the_hardware_and_a_random_part() {
    let mac = mac(STUDY);
    let id = mac.store.folder_copy_id(mac.device.clone()).unwrap();
    assert!(looks_like_a_copy_id(&id), "{id}");
    assert_eq!(&id[..8], first_eight_hex(STUDY));
    assert_eq!(mac.store.folder_copy_id(mac.device.clone()).unwrap(), id);

    let name: String =
        raw(&mac).query_row("SELECT name FROM folder_copies WHERE id = ?1", [&id], |row| row.get(0)).unwrap();
    assert_eq!(name, STUDY);
}

#[test]
fn a_working_copy_carried_to_another_mac_takes_a_fresh_id() {
    let mac = mac(STUDY);
    let first = mac.store.folder_copy_id(mac.device.clone()).unwrap();
    let kitchen = Device { hardware: KITCHEN.to_string(), name: KITCHEN.to_string() };
    let second = mac.store.folder_copy_id(kitchen).unwrap();

    assert_ne!(first[..8], second[..8]);
    assert_ne!(first[9..], second[9..]);
    assert_eq!(&second[..8], first_eight_hex(KITCHEN));
    let held: i64 = raw(&mac)
        .query_row("SELECT COUNT(*) FROM folder_copies WHERE id IN (?1, ?2)", [&first, &second], |row| row.get(0))
        .unwrap();
    assert_eq!(held, 2);
}

#[test]
fn a_name_is_recorded_once() {
    let mac = mac(STUDY);
    let id = mac.store.folder_copy_id(mac.device.clone()).unwrap();
    let renamed = Device { hardware: STUDY.to_string(), name: "Attic MacBook".to_string() };
    assert_eq!(mac.store.folder_copy_id(renamed).unwrap(), id);

    let connection = raw(&mac);
    let name: String =
        connection.query_row("SELECT name FROM folder_copies WHERE id = ?1", [&id], |row| row.get(0)).unwrap();
    assert_eq!(name, STUDY);
    let rows: i64 = connection.query_row("SELECT COUNT(*) FROM folder_copies", [], |row| row.get(0)).unwrap();
    assert_eq!(rows, 1);
}

#[test]
fn a_library_never_used_is_one_empty_notebook_named_notebook() {
    let fresh = mac(STUDY);
    assert!(fresh.store.folder_never_used().unwrap());

    let with_a_page = mac(STUDY);
    page(&with_a_page.store, "Garden plan", "Tomatoes");
    assert!(!with_a_page.store.folder_never_used().unwrap());

    let renamed = mac(STUDY);
    let notebook = renamed.store.list_notes().unwrap().into_iter().next().unwrap();
    renamed.store.rename_note(&notebook.id, "Home").unwrap();
    assert!(!renamed.store.folder_never_used().unwrap());

    let with_board = mac(STUDY);
    with_board.store.open_github_board().unwrap();
    assert!(with_board.store.folder_never_used().unwrap());

    let second_notebook = mac(STUDY);
    second_notebook
        .store
        .create_note(NewNote { kind: Some(NoteKind::Notebook), title: Some("Work".into()), ..NewNote::default() })
        .unwrap();
    assert!(!second_notebook.store.folder_never_used().unwrap());
}
