//! A library kept in a folder: the folder holds another library, and this
//! Mac's notes are added to it.

mod support;

use heracles_core::store::DATABASE_FILE;
use heracles_core::store::folder_internals::things;
use heracles_core::{CoreError, JoinReport, NoteKind, NewNote, Note, Store};
use rusqlite::{Connection, params};
use std::path::Path;
use support::folder::{KITCHEN, LOFT, Mac, STUDY, file_of, join, mac, page, raw, same, settle, text_of};

/// A private copy of the library file at `file`, added to by `to`: "Add
/// This Mac's Notes to It". The file itself is left as it was.
fn add_to(to: &Mac, file: &Path) -> Result<JoinReport, CoreError> {
    let copy = to.dir.path().join(format!("incoming-{}.heracles", uuid::Uuid::new_v4()));
    std::fs::copy(file, &copy).unwrap();
    let report = to.store.folder_add_to(copy.to_string_lossy().into_owned(), to.device.clone());
    std::fs::remove_file(&copy).unwrap();
    report
}

/// The library's id, which it must have.
fn library_id(mac: &Mac) -> String {
    mac.store.folder_library_id().unwrap().expect("the library has an id")
}

fn former(mac: &Mac) -> Vec<String> {
    mac.store.folder_former_ids().unwrap()
}

/// The working database's file, with its log folded into it.
fn database(mac: &Mac) -> Vec<u8> {
    mac.store.checkpoint().unwrap();
    std::fs::read(mac.dir.path().join(DATABASE_FILE)).unwrap()
}

fn copy_id(mac: &Mac) -> String {
    mac.store.folder_copy_id(mac.device.clone()).unwrap()
}

fn note(store: &Store, kind: NoteKind, title: &str) -> Note {
    store.create_note(NewNote { kind: Some(kind), title: Some(title.to_string()), ..NewNote::default() }).unwrap()
}

#[test]
fn adding_this_macs_notes_gives_one_library_with_both() {
    let study = mac(STUDY);
    let kitchen = mac(KITCHEN);
    let garden = page(&study.store, "Garden plan", "Beans by the wall");
    let ferry = page(&kitchen.store, "Ferry times", "Morning sailing 07:40");
    let studys = study.store.folder_begin(study.device.clone()).unwrap();
    let kitchens = kitchen.store.folder_begin(kitchen.device.clone()).unwrap();
    assert_ne!(studys, kitchens, "the two libraries were made apart");
    assert_eq!(former(&kitchen), Vec::<String>::new());

    let report = add_to(&kitchen, &file_of(&study)).unwrap();

    assert!(report.taken >= 1, "{report:?}");
    assert_eq!(text_of(&kitchen.store, &garden.id), "Beans by the wall");
    assert_eq!(text_of(&kitchen.store, &ferry.id), "Morning sailing 07:40");
    assert_eq!(library_id(&kitchen), studys, "Kitchen's library is now Study's");
    assert_eq!(former(&kitchen), vec![kitchens.clone()], "Kitchen remembers the id it had");

    // Adding again to the library it already is, is only a join: nothing
    // is remembered twice.
    add_to(&kitchen, &file_of(&study)).unwrap();
    assert_eq!(library_id(&kitchen), studys);
    assert_eq!(former(&kitchen), vec![kitchens]);

    settle(&[&study, &kitchen]);
    assert_eq!(text_of(&study.store, &ferry.id), "Morning sailing 07:40");
    assert_eq!(text_of(&study.store, &garden.id), "Beans by the wall");
    same(&study, &kitchen);
    assert_eq!(former(&study), Vec::<String>::new(), "Study's library has only ever been one");
}

#[test]
fn a_library_with_no_id_yet_takes_the_files_and_remembers_nothing() {
    let study = mac(STUDY);
    let kitchen = mac(KITCHEN);
    let garden = page(&study.store, "Garden plan", "Beans by the wall");
    page(&kitchen.store, "Ferry times", "Morning sailing 07:40");
    assert_eq!(kitchen.store.folder_library_id().unwrap(), None);

    add_to(&kitchen, &file_of(&study)).unwrap();

    assert_eq!(library_id(&kitchen), library_id(&study));
    assert_eq!(former(&kitchen), Vec::<String>::new());
    assert_eq!(text_of(&kitchen.store, &garden.id), "Beans by the wall");
}

#[test]
fn a_stray_file_with_the_id_this_mac_had_before_can_be_joined() {
    let study = mac(STUDY);
    let kitchen = mac(KITCHEN);
    page(&study.store, "Garden plan", "Beans by the wall");
    let ferry = page(&kitchen.store, "Ferry times", "Morning sailing 07:40");
    // A file Kitchen made before it was added, left in the folder.
    let stray = file_of(&kitchen);
    let kitchens = library_id(&kitchen);
    // A change made since, which the stray file has not seen.
    kitchen.store.rename_note(&ferry.id, "Ferry times, summer").unwrap();

    add_to(&kitchen, &file_of(&study)).unwrap();
    let studys = library_id(&study);
    assert_eq!(library_id(&kitchen), studys);

    let joined = join(&kitchen, &stray);

    assert!(joined.is_ok(), "{joined:?}");
    assert_eq!(kitchen.store.get_note(&ferry.id).unwrap().unwrap().title, "Ferry times, summer");
    assert_eq!(library_id(&kitchen), studys, "joining the stray file changes no id");
    assert_eq!(former(&kitchen), vec![kitchens]);

    // Study never had Kitchen's old id, and refuses the stray file.
    let refused = join(&study, &stray);
    assert!(matches!(refused, Err(CoreError::Invalid(_))), "{refused:?}");
}

#[test]
fn a_file_of_a_library_this_mac_never_had_is_still_refused() {
    let study = mac(STUDY);
    let kitchen = mac(KITCHEN);
    let loft = mac(LOFT);
    page(&study.store, "Garden plan", "Beans by the wall");
    page(&kitchen.store, "Ferry times", "Morning sailing 07:40");
    page(&loft.store, "Loft plan", "Boxes under the eaves");
    file_of(&kitchen);
    add_to(&kitchen, &file_of(&study)).unwrap();
    let lofts = file_of(&loft);

    let before = database(&kitchen);
    let refused = join(&kitchen, &lofts);

    assert!(matches!(refused, Err(CoreError::Invalid(_))), "{refused:?}");
    assert_eq!(database(&kitchen), before, "Kitchen's database is byte for byte what it was");
}

#[test]
fn a_file_that_cannot_be_added_leaves_this_library_as_it_was() {
    let study = mac(STUDY);
    let kitchen = mac(KITCHEN);
    page(&study.store, "Garden plan", "Beans by the wall");
    let shed = note(&kitchen.store, NoteKind::Section, "Shed");
    let ferry = page(&kitchen.store, "Ferry times", "Morning sailing 07:40");
    let kitchens = kitchen.store.folder_begin(kitchen.device.clone()).unwrap();

    // A file that is not a library file is refused before anything changes.
    let broken = kitchen.dir.path().join("broken.heracles");
    std::fs::write(&broken, b"not a library").unwrap();
    let before = database(&kitchen);
    let refused = add_to(&kitchen, &broken);
    assert!(matches!(refused, Err(CoreError::Invalid(_))), "{refused:?}");
    assert_eq!(database(&kitchen), before, "Kitchen's database is byte for byte what it was");

    // A file of another library whose join would break a rule of the
    // database: it says Kitchen's page has become a notebook, which sits in
    // nothing, while Kitchen has since put the page in the section.
    let file = file_of(&kitchen);
    kitchen.store.move_note(&ferry.id, Some(&shed.id), None).unwrap();
    {
        let connection = Connection::open(&file).unwrap();
        let other = study.store.folder_begin(study.device.clone()).unwrap();
        connection.execute("UPDATE folder_meta SET value = ?1 WHERE key = 'library'", [&other]).unwrap();
        connection.execute("UPDATE notes SET kind = 'notebook', parent_id = NULL WHERE id = ?1", [&ferry.id]).unwrap();
        let held = things(&connection).unwrap();
        let thing = held.iter().find(|thing| thing.id == ferry.id).unwrap();
        let counts = format!(r#"{{"{}":1,"{}":9}}"#, copy_id(&study), copy_id(&kitchen));
        let changed = connection
            .execute(
                "UPDATE folder_things SET says_counts = ?2, says_hash = ?3, sits_hash = ?4 WHERE id = ?1",
                params![ferry.id, counts, thing.says, thing.sits],
            )
            .unwrap();
        assert_eq!(changed, 1);
    }

    let refused = add_to(&kitchen, &file);

    assert!(matches!(refused, Err(CoreError::Join(_))), "{refused:?}");
    assert_eq!(library_id(&kitchen), kitchens, "Kitchen keeps the id it had");
    assert_eq!(former(&kitchen), Vec::<String>::new(), "and remembers no other");
    let in_meta: i64 =
        raw(&kitchen).query_row("SELECT count(*) FROM folder_meta WHERE key = 'former'", [], |row| row.get(0)).unwrap();
    assert_eq!(in_meta, 0, "no record of former ids is left behind");
    assert_eq!(kitchen.store.get_note(&ferry.id).unwrap().unwrap().parent_id.as_deref(), Some(shed.id.as_str()));
}
