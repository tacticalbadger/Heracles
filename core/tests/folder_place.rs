//! A library kept in a folder: the library file in and out of the folder.
//!
//! The folder here is a throwaway one. The core only ever copies the file
//! out of it, and only ever puts a whole file into it by a rename.

mod support;

use heracles_core::{
    CoreError, FileMark, LibraryFileState, Look, folder_look, folder_put, folder_put_copying, folder_set_aside,
    folder_sweep,
};
use std::path::{Path, PathBuf};
use std::time::{Duration, SystemTime};
use support::folder::{STUDY, file_of, mac};
use tempfile::TempDir;

const COPY: &str = "1a2b3c4d-9f8e7d6c";
const OTHER_COPY: &str = "5e6f7a8b-0c1d2e3f";

/// A folder that stands in for the chosen one, and a private folder beside
/// it for the copies the look makes.
struct Place {
    folder: TempDir,
    private: TempDir,
}

fn place() -> Place {
    Place { folder: tempfile::tempdir().unwrap(), private: tempfile::tempdir().unwrap() }
}

fn text(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

impl Place {
    fn library(&self) -> PathBuf {
        self.folder.path().join("library.heracles")
    }

    fn look(&self, seen: Option<FileMark>, read_anyway: bool) -> Result<Look, CoreError> {
        folder_look(text(self.folder.path()), text(self.private.path()), seen, read_anyway)
    }

    /// A library file of Study's, made somewhere private, and put in the
    /// folder as its library file.
    fn with_a_library(&self) {
        let study = mac(STUDY);
        std::fs::copy(file_of(&study), self.library()).unwrap();
    }

    /// The names in the folder, sorted.
    fn names(&self) -> Vec<String> {
        names_in(self.folder.path())
    }
}

fn names_in(folder: &Path) -> Vec<String> {
    let mut names: Vec<String> = std::fs::read_dir(folder)
        .unwrap()
        .map(|entry| entry.unwrap().file_name().to_string_lossy().into_owned())
        .collect();
    names.sort();
    names
}

fn no_partial_in(folder: &Path) {
    let partial: Vec<String> = names_in(folder).into_iter().filter(|name| name.ends_with(".partial")).collect();
    assert!(partial.is_empty(), "no half a file is left in the folder: {partial:?}");
}

#[test]
fn an_empty_folder_has_no_mark() {
    let place = place();
    let look = place.look(None, false).unwrap();
    assert_eq!(look, Look { mark: None, copy: None, file: None, strays: vec![], others: false });
}

#[test]
fn a_folder_that_is_not_there_is_an_error() {
    let place = place();
    let gone = place.folder.path().join("unplugged");
    let looked = folder_look(text(&gone), text(place.private.path()), None, false);
    assert!(matches!(looked, Err(CoreError::Io(_))), "{looked:?}");
}

#[test]
fn the_file_is_copied_out_and_inspected() {
    let place = place();
    place.with_a_library();
    let before = place.names();

    let look = place.look(None, false).unwrap();

    let copy = PathBuf::from(look.copy.expect("the file was read"));
    assert_eq!(copy.parent(), Some(place.private.path()), "the copy is a private one");
    assert!(copy.file_name().unwrap().to_string_lossy().starts_with("incoming-"));
    assert_eq!(std::fs::read(&copy).unwrap(), std::fs::read(place.library()).unwrap());
    let file = look.file.expect("the copy was inspected");
    assert_eq!(file.state, LibraryFileState::Good);
    assert!(file.library_id.is_some());
    assert!(look.mark.is_some());
    assert_eq!(place.names(), before, "the folder holds nothing new, and no log beside the file");
    assert!(!place.names().iter().any(|name| name.ends_with("-wal")));
}

#[test]
fn a_file_already_seen_is_not_read_again() {
    let place = place();
    place.with_a_library();
    let first = place.look(None, false).unwrap();

    let again = place.look(first.mark, false).unwrap();

    assert_eq!(again.mark, first.mark);
    assert_eq!((again.copy, again.file), (None, None));
    // The earlier copy was the look's to remove.
    assert!(!Path::new(&first.copy.unwrap()).exists());
}

#[test]
fn a_file_already_seen_is_read_when_asked_anyway() {
    let place = place();
    place.with_a_library();
    let first = place.look(None, false).unwrap();

    let again = place.look(first.mark, true).unwrap();

    assert!(again.copy.is_some());
    assert_eq!(again.file.map(|file| file.state), Some(LibraryFileState::Good));
}

#[test]
fn a_file_replaced_is_seen_as_changed_even_when_its_size_is_the_same() {
    let place = place();
    place.with_a_library();
    let first = place.look(None, false).unwrap();

    // Another Mac's file, of the same bytes, put in place by a rename.
    let elsewhere = place.private.path().join("from-elsewhere");
    std::fs::copy(place.library(), &elsewhere).unwrap();
    std::fs::rename(&elsewhere, place.library()).unwrap();

    let again = place.look(first.mark, false).unwrap();

    assert_eq!(again.mark.unwrap().size, first.mark.unwrap().size);
    assert_ne!(again.mark, first.mark);
    assert!(again.copy.is_some(), "it is read again");
}

#[test]
fn strays_are_found() {
    let place = place();
    place.with_a_library();
    let folder = place.folder.path();
    std::fs::copy(place.library(), folder.join("library-Kitchen MacBook.heracles")).unwrap();
    std::fs::copy(place.library(), folder.join("library 2.heracles")).unwrap();
    std::fs::write(folder.join(".DS_Store"), b"what Finder keeps").unwrap();
    std::fs::create_dir(folder.join("images")).unwrap();
    std::fs::create_dir(folder.join("files")).unwrap();

    let look = place.look(None, false).unwrap();

    let names: Vec<&str> = look.strays.iter().map(|stray| stray.name.as_str()).collect();
    assert_eq!(names, ["library 2.heracles", "library-Kitchen MacBook.heracles"]);
    for stray in &look.strays {
        assert_eq!(Path::new(&stray.copy).parent(), Some(place.private.path()), "{} is copied out", stray.name);
        assert_eq!(stray.file.state, LibraryFileState::Good, "{} is inspected", stray.name);
    }
    assert!(!look.others);

    std::fs::write(folder.join("notes.txt"), b"a list of seeds").unwrap();
    assert!(place.look(None, false).unwrap().others);
}

#[test]
fn a_file_set_aside_is_not_a_stray() {
    let place = place();
    place.with_a_library();
    let folder = place.folder.path();
    for name in ["library (unreadable 2026-12-21).heracles", "library (unreadable 2026-12-21) 2.heracles"] {
        std::fs::copy(place.library(), folder.join(name)).unwrap();
    }

    let look = place.look(None, false).unwrap();

    assert_eq!(look.strays, vec![]);
    assert!(!look.others);
    assert_eq!(names_in(place.private.path()).len(), 1, "only the library file is copied out");
}

#[test]
fn library_heracles_that_is_a_folder_is_unreadable_and_nothing_is_copied() {
    let place = place();
    std::fs::create_dir(place.library()).unwrap();

    let look = place.look(None, true).unwrap();

    assert!(look.mark.is_some());
    assert_eq!(look.copy, None);
    assert_eq!(look.file.map(|file| file.state), Some(LibraryFileState::Unreadable));
    assert!(names_in(place.private.path()).is_empty(), "nothing is copied");
}

/// A library file of Study's in the private folder, as the write step makes
/// one.
fn outgoing(place: &Place) -> PathBuf {
    let study = mac(STUDY);
    let path = place.private.path().join("outgoing.heracles");
    std::fs::copy(file_of(&study), &path).unwrap();
    path
}

#[test]
fn putting_moves_a_whole_file_into_place() {
    let place = place();
    let file = outgoing(&place);
    let bytes = std::fs::read(&file).unwrap();

    let mark = folder_put(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();

    assert_eq!(std::fs::read(place.library()).unwrap(), bytes);
    assert!(mark.is_some());
    assert_eq!(place.look(mark, false).unwrap().copy, None, "the mark is the one of the file now there");
    no_partial_in(place.folder.path());
}

#[test]
fn putting_refuses_when_the_folders_file_is_not_the_one_expected() {
    let place = place();
    place.with_a_library();
    let theirs = std::fs::read(place.library()).unwrap();
    let file = outgoing(&place);

    // Expected: no file at all. There is one.
    let put = folder_put(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();
    assert_eq!(put, None);
    // Expected: a file that was there once and is not now.
    let stale = FileMark { size: 1, modified: 0, number: 1 };
    let put = folder_put(text(&file), text(place.folder.path()), COPY.to_string(), Some(stale)).unwrap();
    assert_eq!(put, None);

    assert_eq!(std::fs::read(place.library()).unwrap(), theirs, "the folder's file is untouched");
    assert!(file.exists(), "the private file is still there");

    // Expected right, it goes.
    let seen = place.look(None, false).unwrap().mark;
    let put = folder_put(text(&file), text(place.folder.path()), COPY.to_string(), seen).unwrap();
    assert!(put.is_some());
    assert_ne!(std::fs::read(place.library()).unwrap(), theirs);
}

#[test]
fn putting_where_no_file_was_expected_never_replaces_one() {
    let place = place();
    place.with_a_library();
    let theirs = std::fs::read(place.library()).unwrap();
    let file = outgoing(&place);

    // The folder's file came after this Mac last looked: the whole file is
    // linked to the name, which is refused, and nothing is replaced. On
    // one disk and across two.
    let put = folder_put(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();
    assert_eq!(put, None);
    let copied = folder_put_copying(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();
    assert_eq!(copied, None);

    assert_eq!(std::fs::read(place.library()).unwrap(), theirs, "the folder's file is untouched");
    assert_eq!(place.names(), ["library.heracles"], "nothing else is left in the folder");
    assert!(file.exists(), "the private file is still there");
}

#[test]
fn putting_where_no_file_was_expected_leaves_one_name_for_the_file() {
    for copying in [false, true] {
        let place = place();
        let file = outgoing(&place);
        let bytes = std::fs::read(&file).unwrap();
        let put = if copying { folder_put_copying } else { folder_put };

        let mark = put(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();

        assert_eq!(std::fs::read(place.library()).unwrap(), bytes, "copying: {copying}");
        assert_eq!(place.names(), ["library.heracles"], "copying: {copying}");
        assert_eq!(place.look(mark, false).unwrap().copy, None, "the mark is the one of the file now there");
        assert_eq!(file.exists(), copying, "a file moved on one disk keeps no second name");
    }
}

#[test]
fn putting_across_two_disks_goes_by_a_dotted_name() {
    let place = place();
    let file = outgoing(&place);
    let bytes = std::fs::read(&file).unwrap();

    let mark = folder_put_copying(text(&file), text(place.folder.path()), COPY.to_string(), None).unwrap();

    assert!(mark.is_some());
    assert_eq!(std::fs::read(place.library()).unwrap(), bytes, "the file arrives whole");
    no_partial_in(place.folder.path());
    assert_eq!(place.names(), ["library.heracles"]);
}

#[cfg(unix)]
#[test]
fn a_folder_that_cannot_be_written_is_an_error_and_leaves_nothing() {
    use std::os::unix::fs::PermissionsExt;
    let place = place();
    let file = outgoing(&place);
    let folder = place.folder.path();
    std::fs::set_permissions(folder, std::fs::Permissions::from_mode(0o555)).unwrap();

    let put = folder_put(text(&file), text(folder), COPY.to_string(), None);
    let copied = folder_put_copying(text(&file), text(folder), COPY.to_string(), None);
    let left = place.names();

    std::fs::set_permissions(folder, std::fs::Permissions::from_mode(0o755)).unwrap();
    assert!(matches!(put, Err(CoreError::Io(_))), "{put:?}");
    assert!(matches!(copied, Err(CoreError::Io(_))), "{copied:?}");
    assert!(left.is_empty(), "nothing is left in the folder: {left:?}");
    assert!(file.exists(), "the private file is still there");
}

#[test]
fn sweeping_removes_only_this_copys_old_leftovers() {
    let place = place();
    let folder = place.folder.path();
    let two_hours_ago = SystemTime::now() - Duration::from_secs(2 * 60 * 60);
    let leftover = |name: &str, written: Option<SystemTime>| {
        let path = folder.join(name);
        let file = std::fs::File::create(&path).unwrap();
        if let Some(written) = written {
            file.set_modified(written).unwrap();
        }
        path
    };
    let ours_old = leftover(&format!(".heracles-{COPY}-0f1e2d3c.partial"), Some(two_hours_ago));
    let ours_new = leftover(&format!(".heracles-{COPY}-4b5a6978.partial"), None);
    let theirs_old = leftover(&format!(".heracles-{OTHER_COPY}-8c9dae0b.partial"), Some(two_hours_ago));

    let removed = folder_sweep(text(folder), COPY.to_string()).unwrap();

    assert_eq!(removed, 1);
    assert!(!ours_old.exists());
    assert!(ours_new.exists(), "a new one may be a copy still being made");
    assert!(theirs_old.exists(), "another working copy's is its own to sweep");
}

#[test]
fn setting_aside_renames_and_never_overwrites() {
    let place = place();
    let folder = place.folder.path();
    let set_aside = |content: &[u8]| {
        std::fs::write(place.library(), content).unwrap();
        folder_set_aside(text(folder), "2026-12-21".to_string()).unwrap()
    };

    assert_eq!(set_aside(b"the first unreadable file"), "library (unreadable 2026-12-21).heracles");
    assert_eq!(set_aside(b"the second"), "library (unreadable 2026-12-21) 2.heracles");
    assert_eq!(set_aside(b"the third"), "library (unreadable 2026-12-21) 3.heracles");

    assert!(!place.library().exists());
    let kept = |name: &str| std::fs::read(folder.join(name)).unwrap();
    assert_eq!(kept("library (unreadable 2026-12-21).heracles"), b"the first unreadable file");
    assert_eq!(kept("library (unreadable 2026-12-21) 2.heracles"), b"the second");
    assert_eq!(kept("library (unreadable 2026-12-21) 3.heracles"), b"the third");
}
