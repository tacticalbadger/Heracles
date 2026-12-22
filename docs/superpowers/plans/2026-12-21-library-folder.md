# Library Folder Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The person chooses a folder (in OneDrive, iCloud Drive or anywhere on the Mac) and Heracles keeps the library there: one library file replaced whole, a file for each picture and PDF, and a joining of what two or three Macs hold, thing by thing, that loses nothing.

**Architecture:** Each Mac keeps the working copy it has today. A sixth schema adds, for every note, column, task and comment, a count per working copy for each of two parts ("what it says", "where it sits"), a hash, a time and a gone mark. The core stamps changes by comparing hashes, makes the library file in the same hold of the store as the stamp, and joins a private copy of the folder's file in one transaction. The app runs rounds (look, take in, write, carry) from a watcher and timers, shows the state, and its editors say what a save was made from.

**Tech Stack:** Rust 2024 (`core/`), rusqlite, sha2, uuid, time, UniFFI. Swift 6, AppKit, SwiftUI, Swift Testing (`macos/`). No new crate and no new Swift package.

**Spec:** `docs/superpowers/specs/2026-12-21-library-folder-design.md`. Read it before any task. Where this plan and the spec disagree, the spec is right.

## Global Constraints

- Work is committed on the branch `library-folder`. A commit ends with the `Co-Authored-By` line its writer's own instructions give. Nothing is pushed.
- With no folder chosen the app behaves exactly as before: every existing test passes unchanged, except where a task says a signature is added to.
- `V1` to `V5` in `core/src/store/schema.rs` are not edited. `V6` adds exactly these tables and alters nothing, and one index, `documents(note_id, revision)`, so that a stamp reads revisions without reading documents:

```sql
CREATE TABLE folder_things (
    kind        TEXT NOT NULL CHECK (kind IN ('note', 'column', 'task', 'comment')),
    id          TEXT NOT NULL,
    gone        INTEGER NOT NULL DEFAULT 0 CHECK (gone IN (0, 1)),
    says_counts TEXT NOT NULL CHECK (json_valid(says_counts)),
    says_hash   TEXT,                 -- NULL when gone
    says_at     TEXT NOT NULL,
    sits_counts TEXT NOT NULL CHECK (json_valid(sits_counts)),
    sits_hash   TEXT,                 -- NULL when gone; '' for a comment
    sits_at     TEXT NOT NULL,
    -- This working copy's own bookkeeping. A reader ignores all three.
    seen_revision  INTEGER,           -- the document revision says_hash was taken at
    taken_revision INTEGER,           -- the revision a document from the folder was stored at
    taken_from     TEXT,              -- the working copy it came from
    PRIMARY KEY (kind, id)
) WITHOUT ROWID;
CREATE TABLE folder_copies (id TEXT PRIMARY KEY, name TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE folder_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
CREATE TABLE folder_let_go (hash TEXT PRIMARY KEY) WITHOUT ROWID;
```

- `folder_meta` keys: `library` (the library's id, a v4 uuid), `copy` (this working copy's id), `file` (the id of the library file last made from this database, a v4 uuid), `former` (a JSON array of library ids this working copy had before), `tidied` (`1` once positions were made unique), `safety` (the date of the last safety copy, `YYYY-MM-DD`), `home` (the number of the database file on its disk; a working copy that finds itself in another file takes a fresh id).
- **A working copy's id** is `<h>-<r>`: `h` is the first 8 hex characters of the SHA-256 of the UTF-8 bytes of `Device.hardware`; `r` is the first 8 hex characters of a v4 uuid. Lowercase. The counts key `kept` is reserved and belongs to no working copy.
- **Counts** are a JSON object of working copy id to a positive integer, keys in sorted order, no spaces: `{"1a2b3c4d-9f8e7d6c":3}`. A missing key is 0. `{}` is allowed.
- **The hash of a part** is SHA-256, lowercase hex, over its fields in the order given. Each field is: its name, the byte `0x1F`, then for NULL the byte `N`, for a value the byte `V`, the value's length in bytes in decimal, `0x1F`, the value's bytes; then the byte `0x1E`. Integers and flags are their decimal text.

| Thing | says | sits |
|---|---|---|
| note | `title`, `icon`, `kind` (as the app is told it: `notebook`, `section`, `page`, `todolist`, `pdf`, `whiteboard`, `mindmap`), `file` (a PDF's file hash), `copyable` (a PDF's), `document` (the stored content; NULL when no row is stored) | `parent`, `position`, `favorited`, `archived`, `trashed` |
| column | `list`, `name` | `position` |
| task | `list`, `title`, `description`, `completed`, `due_date`, `deadline`, `priority`, `labels`, `reminders`, `location` | `column`, `parent`, `position` |
| comment | `task`, `body` | none: `sits_hash` is `''`, `sits_counts` is `{}` |

- **A derived id** is the first 16 bytes of `SHA-256(tag 0x1F a 0x1F b)` written as a uuid (8-4-4-4-12, lowercase), no bits changed. A kept-twice copy: tag `heracles-kept-twice`, `a` the original's id, `b` the losing says hash. The notebook made when none is left: tag `heracles-notebook`, `a` the library id, `b` empty.
- **Later** is the greater `at` string; if equal, the greater hash.
- **A kept-twice copy** has `says_counts` and `sits_counts` `{"kept":1}`, the losing version's `at` times, and its title is the losing title followed by ` (from <name>)`: `<name>` is the `folder_copies` name of the smallest working copy id whose count in the loser's `says_counts` exceeds the winner's, or `another Mac` if there is none or it has no name.
- **Never used:** the library holds exactly one note that is not the GitHub board, and it is a notebook titled `Notebook`, and that notebook has no stored document.
- **The GitHub board** (the note in `github_board`, its columns, their tasks, those tasks' comments) is never stamped, never read from a file, and never deleted by a join.
- **Names in the folder:** `library.heracles`; `images/<first two hex>/<hash>` and `files/<first two hex>/<hash>`; a made subfolder `Heracles`; a temporary file `.heracles-<copy id>-<uuid>.partial`; a file set aside `library (unreadable YYYY-MM-DD).heracles`.
- **Names in the working copy's folder:** private copies in `folder/` (`incoming-<uuid>.heracles`, `outgoing.heracles`); `backups/before-folder-YYYY-MM-DD.db` (the newest five kept); `backups/set-aside-YYYY-MM-DD-HHMMSS.db` (never removed); beside each, a folder of the same name holding its `images/` and `files/`; a same-day copy found damaged, renamed aside with `.incomplete` added.
- **Times:** a round 5 s after the last change, and every 60 s; quitting waits at most 10 s; an unreadable file is set aside 10 minutes after it was first found so; the folder's file is read every 10 minutes whether or not it looks changed; leftovers are removed after 1 hour; the write step turns back at most 3 times.
- The core never opens a database inside the folder, and never writes a file there except by renaming a whole one into place.
- Every test works in throwaway folders. No test reads or writes a folder of the owner's, `UserDefaults.standard`, the real Trash, or iCloud. Mac names in tests are invented: `Study MacBook`, `Kitchen MacBook`, `Loft iMac`.
- No web view. No `osascript`. Swift commands need `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. After any change in `core/src`, run `macos/build-core.sh --host-only` before `swift test --package-path macos`.
- In Swift tests: never nest `#require` in `#require` or `#expect`, and no mutating call inside one; waits are condition-based and 60 s or more; a test window's first responder is already set.

## Review Focus

1. **A library file that is not what it says:** no bytes, half a file, another program's SQLite database, a library with a task naming a column that is not in it, counts that are not an object, a hash that does not match its thing. Never joined, never a crash, and the working copy is byte for byte what it was. Tests in Tasks 4 and 5.
2. **The service's order:** an older file after a newer one, the same file twice, a file from a Mac that missed the last three exchanges, a picture before its note and after it. Every join is repeatable, and three Macs end with nothing to write. Tests in Tasks 5 and 11 (Task 12, the random test, was not built, at the owner's word).
3. **Deleting, and what is inside:** a section deleted while a page in it changes elsewhere; a notebook deleted while the other Mac adds a page to it; Empty Trash against a restore; a list or a column deleted against a task ticked. Nothing goes by the database's cascade. Tests in Task 6.
4. **Typing at the moment of a join:** a page editor holding unsaved keys, the caret resting in a title, a task's window open, quitting during a round. Tests in Tasks 10, 15 and 17.
5. **A folder that goes away:** unplugged in the middle of a round, read-only, full, the path now a file, `library.heracles` now a folder. The app carries on, the state says so, and nothing half-written is left under a final name. Tests in Tasks 11 and 15.

---

## File structure

```
core/src/folder.rs                 (new)  What crosses to the app: Device, LibraryFile, FileMark, Look, JoinReport, CarryReport…
core/src/store/schema.rs                  V6
core/src/store/folder/             (new folder)
  mod.rs                           The module's entry; the store's calls that only pass through
  identity.rs                      The library's id, the working copy's id and name
  counts.rs                        Counts: read, write, compare, greater-of
  parts.rs                         The four kinds of thing: their rows, their hashes, what is inside what
  stamp.rs                         Noticing changes
  file.rs                          Making the library file; inspecting one
  read.rs                          Reading a private copy of a library file: its rows, what it holds, what can be taken
  join.rs                          Deciding: the tables of the spec, and the frame of a join
  gone.rs                          Deciding: gone against there, and what stays
  apply.rs                         Storing what was decided
  delete.rs                        Deleting exactly what was named
  twice.rs                         Kept twice
  right.rs                         Putting things right after a join
  library.rs                       A different library, the safety copy, the set-aside copy
  saves.rs                         A save that says what it was made from
  place.rs                         Files in the folder: look, put, sweep, set aside
  carry.rs                         Pictures and PDFs, both ways
core/tests/support/folder.rs       (new)  A `Mac`: a store, its folder, its device; passing files between Macs
core/tests/folder_*.rs             (new)  One file per task

macos/Sources/HeraclesApp/LibraryFolder/   (new folder)
  LibraryFolderPolicy.swift        Whether this run uses a folder, and which
  LibraryFolderSetting.swift       The choice, in the preferences
  ThisMac.swift                    The Device of this Mac
  FolderChoice.swift               What to do with a folder that was chosen
  LibraryFolderSync.swift          The state and the round
  LibraryFolderSync+Round.swift    Look, take in, write, carry
  LibraryFolderSync+Asking.swift   Choosing, the question and its answers, stopping
  FolderOutside.swift              What the round needs from the Mac: the Trash, iCloud's versions, the clock
  FolderWatcher.swift              The folder watched, and what starts a round
  LibraryLocationView.swift        The sheet
macos/Sources/HeraclesApp/…               AppModel, HeraclesApp, Commands, SidebarView, the three coordinators, NoteDetailView, TaskDetailView, BoardView, PDFPaneController
macos/Tests/HeraclesAppTests/LibraryFolder*Tests.swift   (new)
macos/folder-check.sh              (new)  Two real copies of the app on one folder
```

---

### Task 1: The sixth schema, and who is who

**Files:**
- Create: `core/src/folder.rs`, `core/src/store/folder/mod.rs`, `core/src/store/folder/identity.rs`, `core/tests/folder_identity.rs`, `core/tests/support/folder.rs`
- Modify: `core/src/store/schema.rs`, `core/src/store/mod.rs` (`mod folder;`), `core/src/lib.rs` (`pub mod folder; pub use folder::*;`), `core/tests/support/mod.rs` (`pub mod folder;`)

**Interfaces:**
- Produces:

```rust
// core/src/folder.rs
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Device { pub hardware: String, pub name: String }

// impl Store, #[uniffi::export]
pub fn folder_library_id(&self) -> Result<Option<String>>;   // None until `folder_begin`
pub fn folder_begin(&self, device: Device) -> Result<String>; // gives the library an id if it has none; returns it
pub fn folder_copy_id(&self, device: Device) -> Result<String>;
pub fn folder_never_used(&self) -> Result<bool>;

// core/src/store/folder/identity.rs, pub(super)
pub(super) fn copy_id(tx: &Connection, device: &Device) -> Result<String>;  // makes one, or a fresh one when `h` does not match
pub(super) fn fresh_copy_id(tx: &Connection, device: &Device) -> Result<String>; // always a new `r`
pub(super) fn derived_id(tag: &str, a: &str, b: &str) -> String;
pub(super) fn board_id(connection: &Connection) -> Result<Option<String>>;   // the GitHub board's note
```

```rust
// core/tests/support/folder.rs
pub struct Mac { pub dir: TempDir, pub store: Store, pub device: Device }
pub fn mac(name: &str) -> Mac;       // hardware is `name` too; the library is given no id
pub const STUDY: &str = "Study MacBook"; pub const KITCHEN: &str = "Kitchen MacBook"; pub const LOFT: &str = "Loft iMac";
pub fn page(store: &Store, title: &str, text: &str) -> Note;   // a page whose document is one paragraph of `text`
pub fn text_of(store: &Store, id: &str) -> String;             // the document's plain text
pub fn raw(mac: &Mac) -> rusqlite::Connection;                 // a second connection to the working database, for looking
```

- A fresh working copy id is recorded in `folder_copies` with `device.name`, once. An id already there keeps its name.

- [ ] **Step 1: Write the failing tests.** In `schema.rs` tests: `a_library_from_the_fifth_schema_comes_forward_with_everything_as_it_was` (made with `V1`…`V5`, a notebook, a page with a document, a mind map row; `everything()` over all earlier tables is equal after `prepare`; version is 6; the four new tables are empty), and add the four new tables to what the older migration tests expect to find empty. In `core/tests/folder_identity.rs`:
  - `a_library_has_no_id_until_it_is_given_a_folder`: `folder_library_id()` is `None`; `folder_begin` returns a uuid; a second `folder_begin` returns the same one.
  - `a_working_copy_id_is_the_hardware_and_a_random_part`: for hardware `Study MacBook` it matches `^[0-9a-f]{8}-[0-9a-f]{8}$`, its first part is the first 8 hex of SHA-256 of `Study MacBook`, it is the same when asked again, and `folder_copies` holds it with the name `Study MacBook`.
  - `a_working_copy_carried_to_another_mac_takes_a_fresh_id`: asked with another hardware, the id's first part changes, the second part changes too, and both ids are in `folder_copies`.
  - `a_name_is_recorded_once`: the same hardware with another name leaves the recorded name as it was.
  - `a_library_never_used_is_one_empty_notebook_named_notebook`: true when new; false after a page is made; false after the notebook is renamed; still true with the GitHub board opened (`open_github_board`).
  - `a_derived_id_is_the_same_wherever_it_is_worked_out`: `derived_id("heracles-kept-twice", "a", "b")` equals a literal the test computes with `sha2` itself, and is 36 characters.
- [ ] **Step 2: Run** `cargo test --test folder_identity`: fails to compile.
- [ ] **Step 3: Implement** `V6` exactly as in Global Constraints with its entry in `MIGRATIONS`, `folder.rs`, `identity.rs`, and the test support.
- [ ] **Step 4: Run** `cargo test`. All pass.
- [ ] **Step 5: Commit:** `feat(core): the sixth schema, and a working copy's id`.

### Task 2: Counts, and the parts of a thing

**Files:**
- Create: `core/src/store/folder/counts.rs`, `core/src/store/folder/parts.rs`, `core/tests/folder_parts.rs`

**Interfaces:**
- Consumes: `board_id`.
- Produces, `pub(super)` unless the tests need more (then `pub` behind `#[doc(hidden)]`):

```rust
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Counts(BTreeMap<String, u64>);
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Order { Same, Ahead, Behind, Apart }       // self against other
impl Counts {
    pub fn parse(json: &str) -> Result<Counts>;     // not an object, or a value that is not a positive integer: an error
    pub fn to_json(&self) -> String;
    pub fn compare(&self, other: &Counts) -> Order;
    pub fn greater(&self, other: &Counts) -> Counts; // the greater of each
    pub fn bump(&mut self, copy: &str);
    pub fn of(&self, copy: &str) -> u64;
    pub fn kept() -> Counts;                          // {"kept":1}
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Kind { Note, Column, Task, Comment }        // stored as 'note', 'column', 'task', 'comment'

/// A thing as a database holds it, read from the working database or from a copy of a library file.
pub struct Thing { pub kind: Kind, pub id: String, pub says: String /* hash */, pub sits: String /* hash, '' for a comment */, pub inside: Option<(Kind, String)> }
pub fn things(connection: &Connection) -> Result<Vec<Thing>>;  // every thing that travels: the GitHub board and all in it left out
pub fn hash(fields: &[(&str, Option<&str>)]) -> String;
```

- `inside`: a note's parent; a column's list (a note); a task's parent task, else its column; a comment's task.
- `things` reads a document's content only to hash it. Task 3 adds the way round that.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_parts.rs`:
  - `counts_compare_four_ways`: `{}` and `{}` Same; `{"a":1}` against `{}` Ahead and the reverse Behind; `{"a":2,"b":1}` against `{"a":1,"b":1}` Ahead; `{"a":1}` against `{"b":1}` Apart; `{"a":2,"b":1}` against `{"a":1,"b":2}` Apart.
  - `counts_are_written_sorted_and_read_strictly`: `{"b":1,"a":2}` parses and is written `{"a":2,"b":1}`; `[]`, `{"a":0}`, `{"a":-1}`, `{"a":"1"}`, `{"a":1.5}` and `not json` are errors.
  - `the_greater_of_each`: `{"a":2,"b":1}` and `{"a":1,"c":4}` give `{"a":2,"b":1,"c":4}`.
  - `a_hash_is_worked_out_as_the_format_says`: `hash(&[("title", Some("Trip")), ("icon", None)])` equals SHA-256 of the bytes `title\x1FV4\x1FTrip\x1Eicon\x1FN\x1E`, computed in the test.
  - `what_a_note_says_and_where_it_sits_are_hashed_apart`: renaming a page changes `says` and not `sits`; moving it changes `sits` and not `says`; saving its document changes `says`; favouriting, archiving and trashing each change `sits`; the time of last change alone changes neither.
  - `a_task_a_column_and_a_comment_are_things`: for a list with two columns, a task with a subtask and a comment, `things` gives each with its `inside`; ticking the task changes its `says`; moving it to the other column changes its `sits`; a comment's `sits` is `''`.
  - `a_pdf_says_which_file` (import a small PDF as `core/tests/files.rs` does; its `says` differs from a page of the same title).
  - `the_github_board_and_what_is_in_it_are_left_out`: with the board opened and a card on it (as `core/tests/github_board.rs` makes one), `things` names neither the board, its columns nor the card.
- [ ] **Step 2: Run** `cargo test --test folder_parts`: fails to compile.
- [ ] **Step 3: Implement** `counts.rs` and `parts.rs`.
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): counts, and the parts of a thing`.

### Task 3: Stamping

**Files:**
- Create: `core/src/store/folder/stamp.rs`, `core/tests/folder_stamp.rs`
- Modify: `core/src/store/folder/parts.rs` (skip reading a document whose revision is `seen_revision`)

**Interfaces:**
- Consumes: `copy_id`, `things`, `Counts`.
- Produces:

```rust
// impl Store, #[uniffi::export]
pub fn folder_stamp(&self, device: Device) -> Result<bool>;   // true if anything was counted
// impl Store, #[doc(hidden)], not exported to Swift: a stamp at a time a test chooses
pub fn folder_stamp_at(&self, device: Device, now: String) -> Result<bool>;
// stamp.rs, pub(super): for use inside another call's transaction
pub(super) fn stamp(tx: &Connection, copy: &str, now: &str) -> Result<bool>;
```

- The rules, in order: (1) if `folder_meta.tidied` is absent, siblings that share a position are renumbered `0…n-1` in the order they are shown (notes by `position, title COLLATE NOCASE, key`; columns and tasks by `position, created_at, rowid`), only in groups where two share one, and `tidied` is set; (2) a thing with no row gets one, both counts `{copy:1}` (a comment's sits `{}`), `at` is `now`; (3) a part whose hash is not the recorded one: count for `copy` up one, hash and `at` set; (4) a row not gone whose thing is no longer there: `gone = 1`, both hashes NULL, `says_counts` for `copy` up one, `says_at` set. A row that is gone and whose thing is there again (brought back by an undo of the app's own) is counted as a change to `says` and `gone` cleared.
- A stamp announces nothing on the change feed.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_stamp.rs` (helper `row(&mac, kind, id) -> (gone, says_counts, says_hash, says_at, sits_counts, sits_hash, sits_at)`):
  - `the_first_stamp_counts_everything_once`: a library with a notebook, a page, a list with a column and a task and a comment; every thing has `{<copy>:1}` for says and for sits, the comment `{}` for sits; `folder_stamp` returned true.
  - `a_second_stamp_with_nothing_changed_counts_nothing`: returns false; every row is equal to before.
  - `each_way_of_changing_a_note_is_noticed_in_its_part`: a table of closures over the store, each followed by a stamp and the part expected to have gone up by one and the part expected not to: `rename_note` says; `set_note_icon` says; `save_document` says; `move_note` sits (and each renumbered sibling's sits); `set_note_favorited`, `set_note_archived`, `trash_note` (the whole subtree), `restore_note` sits; `update_task` with a title says; `move_task` sits; `rename_column` says; `reorder_columns` sits; `update_comment` says.
  - `a_change_made_twice_between_stamps_is_counted_once`.
  - `deleting_a_note_marks_it_and_everything_in_it_gone`: a section with two pages deleted; three rows are gone with says hash NULL and says count 2; `empty_trash` does the same for what was in the trash.
  - `deleting_a_list_marks_its_columns_tasks_and_comments_gone`.
  - `the_time_is_the_time_of_the_stamp` (`says_at` of a changed part is not before the test began and sorts after the first stamp's).
  - `siblings_sharing_a_position_are_given_their_own_once`: three pages put at position 0 by SQL on the second connection, titles `b`, `a`, `c`; after the first stamp their positions are 0, 1, 2 in the order `a`, `b`, `c`; put back at 0 and stamped again, they stay at 0 (`tidied` is set).
  - `a_stamp_announces_nothing`: an observer subscribed sees no batch.
  - `a_document_that_did_not_change_is_not_read_again`: after a stamp, `seen_revision` equals the document's revision.
- [ ] **Step 2: Run** `cargo test --test folder_stamp`: fails to compile.
- [ ] **Step 3: Implement.** One transaction through `Store::write` with an empty `Changes`.
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): changes are noticed by comparing what is stored`.

### Task 4: The library file

**Files:**
- Create: `core/src/store/folder/file.rs`, `core/tests/folder_file.rs`
- Modify: `core/src/folder.rs`, `core/tests/support/folder.rs`

**Interfaces:**
- Consumes: `stamp`, `copy_id`.
- Produces:

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum LibraryFileState { Good, Newer, Unreadable }
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct LibraryFile {
    pub state: LibraryFileState,
    pub library_id: Option<String>,   // Some only when Good
    pub file_id: Option<String>,
    pub written_by: Option<String>,   // the name of the working copy that made it
    pub never_used: bool,
}
#[uniffi::export] pub fn folder_inspect(path: String) -> LibraryFile;                 // never an error
// impl Store, #[uniffi::export]
pub fn folder_write_file(&self, path: String, device: Device) -> Result<String>;      // returns the file's id
```

```rust
// core/tests/support/folder.rs
pub fn file_of(mac: &Mac) -> PathBuf;   // `folder_begin` if needed, then `folder_write_file` to a new path under mac.dir
```

- `folder_write_file`, holding the store's connection from first to last: begin; `stamp`; set `folder_meta.file` to a new uuid; commit; `PRAGMA wal_checkpoint(TRUNCATE)`; remove anything at `path`; `VACUUM INTO path`. Then, on a connection of its own to the file made: `PRAGMA journal_mode = DELETE`, and close. It requires a library id (`Invalid` without one).
- `folder_inspect` works on the path it is given, which is a private copy: it may change it. `Unreadable`: not there, not a database, `PRAGMA quick_check` not `ok`, no `folder_meta.library`, or `PRAGMA foreign_key_check` gives a row. `Newer`: `user_version` above this build's. A lower `user_version` is brought forward in the copy with `schema::prepare`.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_file.rs`:
  - `the_file_is_a_whole_library_by_itself`: `file_of` a library with a page "Garden plan"; a copy of that one file opened as a library (as `database_file.rs` does) lists the page; no `-wal` or `-shm` is beside the file made, and none appears beside a copy opened read-only with rusqlite's `OpenFlags::SQLITE_OPEN_READ_ONLY`.
  - `the_file_carries_the_stamp_of_what_is_in_it`: a page made, no stamp asked for, then `file_of`; in the file the page has a `folder_things` row whose `says_hash` is the hash of what the file holds.
  - `each_file_has_an_id_of_its_own`: two files from one library differ in `file_id`; `folder_inspect` of each gives `Good`, the library's id, and `written_by` `Study MacBook`.
  - `a_library_with_no_id_makes_no_file` (`Invalid`).
  - `what_is_not_a_library_is_unreadable`: no file; an empty file; the first 2,000 bytes of a good file; a text file; a SQLite database with one table of its own; a good file with `folder_meta.library` deleted; a good file in which, with foreign keys off, a task was given a column id that names nothing. Each `Unreadable`, none a panic.
  - `a_file_from_a_newer_version_is_told_apart` (`user_version` set to 7: `Newer`).
  - `a_file_of_this_schema_is_good`. No library file of an older schema can exist yet, since the sixth is the first to have one: leave a comment in `folder_inspect` saying that the bringing forward is untested until there is a seventh.
  - `a_file_says_whether_its_library_was_never_used`.
  - `making_the_file_holds_the_store`: a thread that saves a document in a loop while twenty files are made; every file made passes `folder_inspect` as `Good`, and in every one each thing's recorded `says_hash` is the hash of what that file holds.
- [ ] **Step 2: Run** `cargo test --test folder_file`: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): the library file, made whole and checked`.

### Task 5: Joining: what one side has and the other lacks

**Files:**
- Create: `core/src/store/folder/join.rs`, `core/src/store/folder/apply.rs`, `core/tests/folder_join.rs`
- Modify: `core/src/folder.rs`, `core/src/error.rs` (`CoreError::Join(String)`, said as `the folder's library could not be joined: {0}`), `core/tests/support/folder.rs`

**Interfaces:**
- Consumes: Tasks 1 to 4.
- Produces:

```rust
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct JoinReport {
    pub taken: u32,                 // things stored from the file
    pub deleted: u32,
    pub kept_twice: Vec<String>,    // ids of the copies made
    pub left: u32,                  // things left for the next file: not accounted for by the file, or not takeable
    pub ahead: bool,                // this library now holds something the file does not
}
// impl Store, #[uniffi::export]
pub fn folder_join(&self, path: String, device: Device) -> Result<JoinReport>;
```

```rust
// core/tests/support/folder.rs
pub fn give(from: &Mac, to: &Mac) -> JoinReport;      // file_of(from), copied, joined by `to`
pub fn settle(macs: &[&Mac]);                          // give every Mac to every other, round and round, until no report is `ahead`; panics after 12 rounds
pub fn same(a: &Mac, b: &Mac);                         // asserts both hold the same things: every travelling row of every table equal but for keys, revisions and the bookkeeping columns, and every `folder_things` row equal
pub fn adopt(from: &Mac, to: &Mac);                    // test-only: sets `to`'s library id to `from`'s by SQL, so two libraries made apart can be joined before Task 9
```

- `folder_join(path)`: `path` is a private copy that `folder_inspect` calls `Good`, with this library's id. Anything else is `Invalid`. In one `Store::write` transaction with `PRAGMA defer_foreign_keys = ON`: `stamp`; read the file through a second, read-only connection; decide; store; `stamp` again; report. This task decides only the rows of the spec's table in which nothing is apart and nothing is gone: never heard of, same, behind, ahead, for says and then for sits. Tasks 6 to 8 add the rest to the same function; until then a case not yet handled keeps this Mac's version.
- Storing what is taken: the row's columns byte for byte (a note's `key` is this database's own; `created_at` the file's for a thing taken for the first time and the earlier of the two for a thing both hold; `updated_at` the greater of the two); a document's content byte for byte with revision one more than this note's stored revision (1 if none); `document_images` rebuilt from the content; `images` and `files` rows inserted if missing; `note_files`, `whiteboards`, `mind_maps` rows as the file has them; the search index's body set from the document's plain text; the `folder_things` row as the file has it, with `seen_revision` and `taken_revision` this note's new revision and `taken_from` the working copy id whose count this Mac lacked (the smallest, if several).
- A join never deletes a `documents` row. Where the file's note has no stored document and this Mac's has one, the empty document is stored at the next revision, and the join's closing stamp counts it as this Mac's change.
- A join takes every `folder_copies` row of the file that this database lacks. A name already recorded is not changed.
- Two contradictions in a file (a row not gone with no thing behind it; a gone mark against a thing the file still holds) count as the file not having the thing.
- A reader's checks (spec, "A reader takes nothing on trust"): a thing in the file with no row in its `folder_things`, a row there with neither thing nor `gone`, and a thing whose parts do not hash to its row are each left out of this join as if the file did not have them.
- The change feed: `changes.note` for a note stored or whose row changed, `changes.document(id, revision, None)` for a document stored, `changes.board(list)` for a column, task or comment stored.
- `ahead` is true when, after the join, this library holds something the file lacks: the file has no row for a thing; or this library's counts for either part are ahead of, or apart from, the file's; or the counts are the same while a hash or the gone mark is not. A part the file is ahead on that this join could not take does not make this Mac ahead: it has nothing to give there, and is tried again with the next file.
- So that the app still builds against this core: `AppModel.words(for:)` in `macos/Sources/HeraclesApp/AppModel.swift` gains the case `.Join`, said as its message. After it, run `macos/build-core.sh --host-only` and `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift build --package-path macos`.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_join.rs`:
  - `a_page_made_on_one_mac_appears_on_the_other`: Study and Kitchen `adopt`ed; a page "Garden plan" with text "Beans by the wall" on Study; `give(&study, &kitchen)`; Kitchen has it under the same id and parent with that text; `report.taken >= 1`; `same(&study, &kitchen)`; search on Kitchen for `beans` finds it.
  - `a_change_travels_and_the_older_side_gives_way`: the page edited on Study to "Peas by the wall", given; Kitchen's text is that; its document revision is one more than before; given again, `taken == 0`.
  - `the_side_that_is_ahead_keeps_its_own_and_says_so`: Kitchen edits, Study gives its older file to Kitchen: Kitchen's text is unchanged and `ahead` is true.
  - `a_rename_and_a_move_travel_apart`: Study renames the page, Kitchen moves it under another section (both having had it); after `settle` both have the new title in the new place and no copy was made.
  - `everything_a_list_holds_travels`: a list with two columns, a task with a due date, labels, a reminder and a subtask, and a comment; after `give` Kitchen's `list_columns`, `list_tasks`, `list_comments` equal Study's in every field but nothing local.
  - `a_whiteboard_a_mind_map_and_a_pdf_arrive_as_what_they_are`: kinds equal on Kitchen; the PDF's `note_file` names the same hash (the file itself is Task 11's).
  - `a_picture_a_page_uses_is_recorded_as_used` (`document_images` and `images` rows on Kitchen).
  - `what_is_taken_is_stored_byte_for_byte`: a document whose JSON has its keys in an order `Document::to_json` would not write, put into Study's database by SQL and stamped; after `give`, Kitchen's stored content is those bytes, and a second `give` each way takes nothing and is not `ahead`.
  - `taking_something_in_is_not_itself_a_change`: after `give(&study, &kitchen)`, `folder_stamp` on Kitchen returns false, and `give(&kitchen, &study)` reports `taken == 0`, `ahead == false`.
  - `the_same_file_twice_and_an_older_file_after_a_newer_change_nothing`: keep Study's file F1; Study edits; file F2; Kitchen joins F2 then F1 then F2: after each the text is the newest it has seen.
  - `an_open_window_hears_of_it`: an observer on Kitchen sees one batch for the join holding `NotesChanged` with the page and `DocumentChanged` with `origin` `None`; and `BoardChanged` for a task taken.
  - `a_file_of_another_library_is_refused`, `a_file_that_is_not_good_is_refused` (both `Invalid`, and Kitchen's database file is byte for byte what it was, compared after `checkpoint`).
  - `a_thing_the_file_does_not_account_for_is_left_for_the_next_file`: in a copy of Study's file, by SQL: one page's `folder_things` row deleted; another's `says_hash` changed to a wrong one; a row added for an id with no thing and `gone = 0`. Kitchen joins the copy: none of the three is taken or recorded, the rest is.
  - `the_github_board_does_not_travel`: Study has the board with a card; Kitchen, joined, has no board; Kitchen's own board, made after, is untouched by another join.
  - `times_of_last_change_end_the_same` (`updated_at` is the greater of the two on both after `settle`).
- [ ] **Step 2: Run** `cargo test --test folder_join`: fails to compile.
- [ ] **Step 3: Implement** `join.rs` (deciding, as data: one decision for each thing and part) and `apply.rs` (storing). Keep deciding free of writes, so that Tasks 6 to 8 add cases to a table and not to a tangle.
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): one library takes in what another holds`.

### Task 6: Joining: gone against there

**Files:**
- Create: `core/src/store/folder/gone.rs`, `core/src/store/folder/delete.rs`, `core/tests/folder_gone.rs`
- Modify: `core/src/store/folder/join.rs`, `apply.rs`, `read.rs`

**Interfaces:**
- Consumes: Task 5. Produces: no new signature. `JoinReport.deleted` is now filled.

- The spec's section "Gone against there", whole. Decide from the lowest things up, by where each thing will be inside after this join (its decided sits): a thing with no mark against it stays; a thing with a mark against it **stays** if the mark fails rule 1 against it, or if anything that will be inside it stays (and what the side with the mark has never heard of has no mark against it, so it stays). A thing that stays against a mark has its `says_counts` made the greater of the two and then this working copy's count put up by one.
- Brought back here: the thing's row, document and the rest are taken from the file as Task 5 stores them. The file has it, because the file has whatever is inside it.
- Deleting: the set of ids to delete is fixed first. They are deleted lowest first. After the deletes, the number of `notes`, `task_columns`, `tasks` and `task_comments` rows that went must equal the set's size: if not, `CoreError::Join` and the transaction is undone. `forget_unshown_files` is run as `delete_note` runs it. `changes.deleted` names the notes; `changes.board` the lists of tasks that went.
- The GitHub board is never something staying inside. Before a notebook holding it is deleted, the board is moved to the first notebook that stays (by `position`, then `id`), at the end.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_gone.rs`, each ending in `settle` and `same` unless it says otherwise:
  - `a_delete_travels_when_the_deleter_had_seen_everything`: both have page P; Study deletes it for good; Kitchen, given, has no P; `deleted == 1`.
  - `an_edit_the_deleter_had_not_seen_keeps_the_note`: Kitchen edits P's text, Study deletes P; after `settle` both have P with Kitchen's text.
  - `a_restore_the_deleter_had_not_seen_keeps_the_note`: P is in the trash on both; Kitchen restores it; Study empties the trash; both end with P, not in the trash.
  - `a_move_the_deleter_had_not_seen_keeps_the_note`: Kitchen moves P out of section S; Study deletes S (P goes with it there); both end with P where Kitchen put it, and S gone.
  - `a_section_comes_back_holding_the_page_changed_inside_it`: S holds P1, P2, P3; Study deletes S; Kitchen edits P2; both end with S holding P2 only, P2 with Kitchen's text.
  - `a_page_added_to_a_notebook_the_other_mac_deleted_is_not_lost`: notebooks N1 (first) and N2 on both; Study deletes N1; Kitchen adds page Q to N1; both end with N1 back holding Q. The join that deletes nothing else reports `deleted == 0` on Kitchen.
  - `each_mac_deleting_the_others_notebook_loses_nothing`: N1 holds A, N2 holds B; Study deletes N1 (A goes to N2), Kitchen deletes N2 (B goes to N1); both end with every page, and at least one notebook.
  - `a_task_ticked_keeps_its_list_from_a_delete`: a list with columns C1, C2 and tasks T1, T2 in C1; Study deletes the list; Kitchen ticks T1; both end with the list, C1 and T1 (ticked), and neither C2 nor T2.
  - `a_task_added_to_a_column_the_other_mac_deleted`: Study deletes column C2 (its cards go to C1); Kitchen adds task T to C2; both end with C2 back holding T.
  - `a_subtask_changed_keeps_its_parent`, `a_comment_edited_keeps_its_task`.
  - `a_delete_seen_by_a_third_mac_stays_a_delete`: Loft takes Study's delete of P, then Kitchen's older file that still has P unchanged: P stays gone on Loft.
  - `a_deleted_thing_is_not_brought_back_by_an_old_file` (Study deletes P; Study then joins its own earlier file, kept from before).
  - `nothing_goes_by_the_cascade`, in two halves. First: a file doctored to mark section S gone with counts ahead, and from which page P's row and its `folder_things` row are removed altogether. Kitchen has P in S, unchanged. P is something the file has never heard of, so S stays and P with it. Second: the delete set forced wrong, through a `#[doc(hidden)] pub fn folder_join_deleting(&self, path: String, device: Device, only: Vec<String>) -> Result<JoinReport>` that deletes exactly the ids it is given and is told S alone while P is still in it: `CoreError::Join`, and the database file is byte for byte what it was (compared after `checkpoint`).
  - `the_github_board_is_moved_before_its_notebook_goes`: Kitchen's board is in N1; Study deletes N1 (having N2); Kitchen ends with the board in N2 and its card still on it.
  - `a_gone_mark_the_file_itself_contradicts_deletes_nothing`: a copy of Study's file in which page P is marked gone with counts ahead while the file still holds P: Kitchen keeps P, `deleted == 0`, `left >= 1`. And `a_row_with_no_thing_behind_it_is_neither_taken_nor_acted_on`.
  - `a_pdf_deleted_elsewhere_lets_go_of_its_file` (the `files` row goes on Kitchen and the hash is in `folder_let_go`; Task 11 uses it. For this task, assert the `files` row only, and add the `folder_let_go` assertion in Task 11.)
- [ ] **Step 2: Run** `cargo test --test folder_gone`: the new cases fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): a delete travels only where it was seen whole`.

### Task 7: Joining: apart

**Files:**
- Create: `core/src/store/folder/twice.rs`, `core/tests/folder_apart.rs`
- Modify: `core/src/store/folder/join.rs`, `apply.rs`

**Interfaces:**
- Consumes: Tasks 5 and 6, `derived_id`, `Counts::kept`. Produces: `JoinReport.kept_twice` filled.

- The spec's rows for apart, and its section "Kept twice". After any apart case the counts are the greater of each. Apart with the same hash: counts only.
- Kept twice applies when a note's stored documents differ (a page, a whiteboard, a mind map), or a task's `title` or `description` differ. The winner is the later says. The thing keeps the winner's says; the loser becomes the copy.
- The copy: its id `derived_id("heracles-kept-twice", original id, loser's says hash)`; its row the loser's with the title suffixed; its place the original's decided sits with `favorited` 0; `created_at` and `updated_at` the loser's; a note copy has the loser's document (revision 1), pictures, PDF row and kind rows; a task copy has no subtasks and no comments. Its `folder_things` row: both counts `{"kept":1}`, hashes of what it now is, `at` the loser's. If a row for that id is already here or in the file, the copy is not written directly: it is decided against that row by the ordinary rules (so a mark that is ahead of `{"kept":1}` leaves it gone).
- Everything else that is apart: the later part wins whole.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_apart.rs`:
  - `a_page_changed_on_both_is_kept_twice`: P "Garden plan" on both; Study writes "Beans", stamped at a time the test sets earlier (the helper `stamp_at(&mac, "2026-12-21T10:00:00.000Z")`, a `#[doc(hidden)] pub fn folder_stamp_at`), Kitchen writes "Peas" at 10:05; `give(&study, &kitchen)`: P has "Peas"; a second page titled `Garden plan (from Study MacBook)` has "Beans", sits in the same parent at the same position, is not a favourite; `kept_twice` names it. After `settle`, `same`, and each Mac has exactly those two.
  - `both_macs_settling_it_at_once_make_one_copy`: each joins the other's file before either has seen a result; after `settle` there is one copy, not two, and its id is the derived id the test computes.
  - `a_copy_the_person_deleted_is_not_made_again`: after the case above Study deletes the copy; Loft, which has only the two apart versions from files kept from before, settles it itself and then joins Study's file; after `settle` no Mac has the copy.
  - `a_copy_that_was_edited_is_not_copied_again`: the copy is edited on Study only; after `settle` there is still one copy, with the edit.
  - `the_clock_chooses_which_keeps_the_place_and_nothing_else`: the same case with the times the other way round: P has "Beans" and the copy is `Garden plan (from Kitchen MacBook)` with "Peas".
  - `equal_times_are_settled_by_the_hash` (both stamped at the same instant: both Macs end the same).
  - `three_versions_give_two_copies_in_every_order`: Study, Kitchen and Loft each write different text; for all six orders of giving, after `settle` every Mac has P and the same two copies, with the three texts among them.
  - `a_whiteboard_and_a_mind_map_are_kept_twice_as_what_they_are` (the copy's kind).
  - `a_title_changed_on_both_is_settled_by_the_later_and_no_copy_is_made`; the same for an icon; for a section's title; for a PDF's title.
  - `a_note_moved_to_two_places_ends_in_the_later_one`; `two_macs_reordering_the_same_pages_end_the_same` (P0, P1, P2: Study moves P2 first, Kitchen moves P0 last, both stamped at the same instant; after `settle`, `same`. That no two share a position is Task 8's to assert).
  - `a_task_whose_notes_changed_on_both_is_kept_twice`: the copy is a task `Book the ferry (from Study MacBook)` in the same column, with the losing notes, no subtasks and no comments; the original keeps its subtasks and comments.
  - `tasks_ticked_on_two_macs_are_not_a_clash`: T1 ticked on Study, T2 on Kitchen, same list; after `settle` both are ticked and `kept_twice` was empty in every join.
  - `a_task_ticked_on_one_and_dated_on_the_other_takes_the_later_whole`.
  - `a_column_renamed_on_both_takes_the_later`, `a_comment_edited_on_both_takes_the_later`.
  - `the_name_is_the_mac_whose_change_the_winner_lacked`, and `with_no_name_recorded_it_says_another_mac` (the `folder_copies` row removed from both by SQL).
  - `same_counts_with_different_content_are_treated_as_apart`: Kitchen's document changed by SQL without a stamp of its own and its `says_hash` set to match; the join keeps both versions.
- [ ] **Step 2: Run** `cargo test --test folder_apart`: the new cases fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): what was changed on both Macs is kept twice or settled by the later`.

### Task 8: Putting things right after a join

**Files:**
- Create: `core/src/store/folder/right.rs`, `core/tests/folder_right.rs`
- Modify: `core/src/store/folder/join.rs`

**Interfaces:**
- Consumes: Tasks 5 to 7. Produces: `pub(super) fn put_right(tx: &Connection, changes: &mut Changes, library: &str) -> Result<()>`, called by the join after storing and before its closing stamp.

- The spec's section "Putting things right after a join", in its order. "First" is by `position`, then `id`. The notebook made when none is left has the id `derived_id("heracles-notebook", library id, "")`, the title `Notebook`, position 0. If that id is marked gone here, its row is cleared of `gone` by the closing stamp's rule for a thing that is there again.
- Shared positions: for notes, groups by parent, ordered `position, title COLLATE NOCASE, id`; for columns, groups by list, ordered `position, name COLLATE NOCASE, id`; for tasks, groups by column or by parent task, ordered `position, title COLLATE NOCASE, id`. Only a group in which two share a position is renumbered, `0…n-1`.
- Each note or list touched is announced on the change feed.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_right.rs`, each ending in `settle` and `same`:
  - `a_page_added_to_a_section_trashed_elsewhere_moves_up_out_of_the_trash`: Study trashes S; Kitchen adds Q to S; both end with S in the trash and Q, not in the trash, in S's notebook. Then `empty_trash` on either leaves Q.
  - `with_everything_above_it_in_the_trash_it_goes_to_the_first_notebook_that_is_not`.
  - `two_notes_each_moved_into_the_other_end_in_the_first_notebook`: sections X and Y; Study moves X into Y, Kitchen moves Y into X; both end with X and Y reachable, `list_notes` on each shows both, and no note's parent chain loops.
  - `two_subtasks_each_moved_under_the_other_end_as_cards_in_the_first_column`.
  - `with_no_notebook_left_one_is_made_and_it_is_the_same_one`: N1 and N2 both empty; Study deletes N1, Kitchen deletes N2; both end with one notebook, titled `Notebook`, whose id is the derived id.
  - `pages_made_at_the_same_place_on_two_macs_get_places_of_their_own`: each Mac adds a page to the same notebook (both at the next position); after `settle` no two siblings share a position and both Macs list them in the same order: by title, then id.
  - `the_copy_sits_just_after_the_original` (Task 7's first case: after `settle` the copy's position is the original's plus one).
  - `two_tasks_added_to_one_column_get_places_of_their_own`.
  - `two_macs_reordering_the_same_pages_end_with_three_places` (Task 7's case: after `settle` the three positions are 0, 1, 2 in some order, the same on both).
  - `what_a_join_puts_right_is_stamped_and_travels` (after one `give` that moved a page, the receiving Mac's report is `ahead`, and after `settle` the giving Mac has the page in the same place).
  - `a_join_that_puts_nothing_right_changes_nothing_twice` (after `settle`, one more `give` each way: `taken == 0`, `ahead == false`).
- [ ] **Step 2: Run** `cargo test --test folder_right`: fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): a join leaves nothing where it cannot be seen`.

### Task 9: A different library, a copy gone wrong, and the copies kept for safety

**Files:**
- Create: `core/src/store/folder/library.rs`, `core/tests/folder_library.rs`
- Modify: `core/src/folder.rs`, `core/src/store/folder/join.rs`, `core/tests/support/folder.rs` (`adopt` now calls `folder_add_to`)

**Interfaces:**
- Produces:

```rust
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct UseReport { pub set_aside: String /* the path of the copy kept */, pub join: JoinReport }
// impl Store, #[uniffi::export]
pub fn folder_add_to(&self, path: String, device: Device) -> Result<JoinReport>;   // "Add This Mac's Notes to It"
pub fn folder_use(&self, path: String, device: Device) -> Result<UseReport>;       // "Use That Library"
pub fn folder_former_ids(&self) -> Result<Vec<String>>;
```

- `folder_add_to`: the file's library id becomes this library's (the old one, if any, appended to `former`), then the join. A library with no id yet takes the file's and nothing is appended.
- `folder_use`: the database is copied whole to `backups/set-aside-YYYY-MM-DD-HHMMSS.db` (`VACUUM INTO`, UTC), then in one transaction with foreign keys put off to its end: every note that is not the GitHub board is deleted with no mark made, `folder_things` and `folder_let_go` are emptied, the id is taken as in `folder_add_to`, the file is joined, and the board, if there is one, is put at the end of the first notebook the library now has (by `position`, then `id`). `folder_copies` and `folder_meta.copy` are kept.
- `folder_join` now accepts a file whose library id is this library's **or one in `former`**.
- **A copy gone wrong:** at the start of every join, before its first stamp, if the file holds, for any thing and part, a count for this working copy's id greater than this database holds for that thing and part (a thing this database has no row for counts as 0), `fresh_copy_id` is taken and used for the stamp and everything after.
- **The safety copy:** at the start of every join that is about to store or delete anything, if `folder_meta.safety` is not today's date (UTC), the database is copied whole to `backups/before-folder-YYYY-MM-DD.db` before the first change, `safety` is set, and of the files named `before-folder-*.db` all but the newest five by name are removed. Since the copy must be made outside a transaction: decide first in a read, copy if there is anything to do, then run the join.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_library.rs`:
  - `adding_this_macs_notes_gives_one_library_with_both`: Study has "Garden plan", Kitchen has "Ferry times", made apart with ids of their own; Kitchen `folder_add_to` Study's file; Kitchen has both pages and Study's library id; its old id is in `folder_former_ids`; after `settle` Study has both too.
  - `using_that_library_sets_this_one_aside_and_takes_the_other`: Kitchen `folder_use`: it has "Garden plan" and not "Ferry times"; `set_aside` is a file under `backups/` named `set-aside-…​.db` that opens as a library holding "Ferry times"; after `settle` Study does not have "Ferry times" and nothing on Study is marked gone that was Kitchen's.
  - `using_that_library_keeps_this_macs_github_board`: Kitchen's board with a card, and an unsent description (`body_draft`) on it; after `folder_use` the board is in the first notebook of the library taken, the card and the draft are there.
  - `a_stray_file_with_the_id_this_mac_had_before_can_be_joined` (a file Kitchen made before adding is joined after, without `Invalid`), and `a_file_of_a_library_this_mac_never_had_is_still_refused`.
  - `a_working_copy_put_back_from_a_backup_overrules_nothing`: Study and Kitchen in step on P. Study's whole data folder is copied aside (after `checkpoint`). Study edits P to "newer" and gives to Kitchen. Study's folder is replaced by the copy (the store reopened): it has the old text. Study now edits P to "after the restore" and joins Kitchen's file. Study's working copy id has a new second part; P is kept twice: both "newer" and "after the restore" are on Study, and after `settle` on Kitchen.
  - `a_page_untouched_since_the_backup_simply_catches_up` (the same, with no edit after the restore: P has "newer", no copy).
  - `the_first_join_of_a_day_that_changes_anything_keeps_a_safety_copy`: after a `give` that takes a page, `backups/before-folder-<today>.db` exists and opens as a library without that page; a second join that day makes no second file; a join that takes nothing on a day with no copy makes none.
  - `only_the_newest_five_safety_copies_are_kept`: seven files named for seven earlier days put in `backups/`, then a join that changes something: exactly five `before-folder-*.db` files remain, today's and the four newest of the seven; a `set-aside-…​.db` file there is untouched.
- [ ] **Step 2: Run** `cargo test --test folder_library`: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): two libraries made one, and a copy kept before anything is taken`.

### Task 10: A save that says what it was made from

**Files:**
- Create: `core/src/store/folder/saves.rs`, `core/tests/folder_saves.rs`
- Modify: `core/src/store/notes.rs`, `core/src/ffi.rs`

**Interfaces:**
- Produces:

```rust
// impl Store; ffi.rs exports it with owned arguments under the same name
pub fn save_document_from(&self, note_id: &str, content: &str, origin: Option<&str>, based_on: i64) -> Result<StoredDocument>;
```

- `save_document` is unchanged in every way.
- `save_document_from`: as `save_document`, but first, in the same transaction: if the content differs from what is stored, and the note's `folder_things.taken_revision` is greater than `based_on`, the stored version is kept as a copy exactly as Task 7 makes one (id derived from the note's id and the stored says hash; title suffixed with the name of `taken_from`; counts `{"kept":1}`; beside the note), unless a thing with that id is already there or marked gone. Then the save goes in. `changes.note` names the copy.
- A note with no `folder_things` row, or no `taken_revision`, saves as `save_document` does.

- [ ] **Step 1: Write the failing tests** in `core/tests/folder_saves.rs`:
  - `a_save_made_from_what_is_stored_is_an_ordinary_save`: no copy; the revision goes up by one.
  - `a_save_made_from_before_a_version_arrived_keeps_that_version_first`: Kitchen has P at revision r, text "old"; Study's "from Study" is given to Kitchen (revision r+1); Kitchen then `save_document_from(P, "old and one more key", Some("editor"), r)`: P has "old and one more key"; a page `Garden plan (from Study MacBook)` beside it has "from Study"; after `settle`, `same`, and Study has both.
  - `nothing_typed_and_nothing_copied`: the same call with content equal to what is now stored makes no copy and changes nothing.
  - `a_second_stale_save_makes_no_second_copy` (the copy's id is already there).
  - `a_save_from_another_window_of_this_mac_makes_no_copy`: two local saves, the second `based_on` the first's old revision, no join between: no copy.
  - `the_copy_made_this_way_is_the_one_a_join_would_have_made`: its id equals `derived_id` of P's id and the says hash of Study's version.
  - `with_no_folder_ever_used_it_is_an_ordinary_save` (no `folder_things` rows at all).
- [ ] **Step 2: Run** `cargo test --test folder_saves`: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): a save says what it was made from`.

### Task 11: Files in the folder

**Files:**
- Create: `core/src/store/folder/place.rs`, `core/src/store/folder/carry.rs`, `core/tests/folder_place.rs`, `core/tests/folder_carry.rs`
- Modify: `core/src/folder.rs`, `core/src/store/files.rs` (`forget_unshown_files` records each hash in `folder_let_go` when the library has an id), `core/tests/folder_gone.rs` (the assertion left for this task)

**Interfaces:**
- Produces:

```rust
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FileMark { pub size: u64, pub modified: i64 /* ns since 1970 */, pub number: u64 /* the file's number on its disk */ }
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Stray { pub name: String, pub copy: String, pub file: LibraryFile }
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct Look {
    pub mark: Option<FileMark>,       // None: the folder has no `library.heracles`
    pub copy: Option<String>,         // the private copy made this time; None when the file was not read
    pub file: Option<LibraryFile>,    // of that copy
    pub strays: Vec<Stray>,           // every other `*.heracles` file, copied and inspected
    pub others: bool,                 // the folder holds something that is none of: a `.heracles` file, `images`, `files`, a name beginning with a dot
}
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct CarryReport { pub put_in: u32, pub brought: Vec<String> /* hashes now here */, pub waiting: u32, pub removed: u32 }

#[uniffi::export] pub fn folder_look(folder: String, private_dir: String, seen: Option<FileMark>, read_anyway: bool) -> Result<Look>;
#[uniffi::export] pub fn folder_put(file: String, folder: String, copy_id: String, expect: Option<FileMark>) -> Result<Option<FileMark>>;
#[uniffi::export] pub fn folder_sweep(folder: String, copy_id: String) -> Result<u32>;
#[uniffi::export] pub fn folder_set_aside(folder: String, date: String) -> Result<String>;   // returns the new name
// impl Store, #[uniffi::export]
pub fn folder_carry(&self, folder: String) -> Result<CarryReport>;
pub fn folder_private_dir(&self) -> Result<String>;   // <data dir>/folder, made if it is not there
```

- `folder_look`: an `Io` error when the folder is not there or cannot be listed. `library.heracles` that is not a regular file is reported as a mark with `file` `Unreadable` and no copy. The file is copied to `private_dir/incoming-<uuid>.heracles` and inspected when `seen` is `None`, differs from its mark, or `read_anyway`. Earlier `incoming-*` files in `private_dir` are removed first. Strays are always copied and inspected.
- `folder_put`: if the folder's file's mark is not `expect` (both `None` counts as equal), nothing is moved and `None` is returned. Otherwise the file is moved to `folder/library.heracles`: by `rename` when that works, else copied to `.heracles-<copy id>-<uuid>.partial` in the folder, synced, and renamed. Returns the mark of the file now there.
- `folder_sweep` removes files in the folder named `.heracles-<copy id>-*.partial` last written an hour or more ago, and returns how many.
- `folder_set_aside` renames `library.heracles` to `library (unreadable <date>).heracles`, adding ` 2`, ` 3`… before the extension if that name is taken.
- `folder_carry`: (1) every hash in `images` or `files` that a note here uses (`document_images`, `note_files`), that this data folder has and the folder lacks, is copied in, by the same temp-and-rename as `folder_put`; (2) every such hash this data folder lacks and the folder has is copied here to a temporary name, hashed, and renamed into place only if its SHA-256 is its name (else removed, and counted as waiting); (3) every hash in `folder_let_go` that no `note_files` row names is removed from the folder and from the table; one that is named again is only removed from the table. `waiting` counts hashes a note uses that neither place has.

- [ ] **Step 1: Write the failing tests.** In `core/tests/folder_place.rs`:
  - `an_empty_folder_has_no_mark`; `a_folder_that_is_not_there_is_an_error`; `the_file_is_copied_out_and_inspected` (the copy is under `private_dir`, the folder holds no new file and no `-wal`); `a_file_already_seen_is_not_read_again` (`copy` is `None`) and `is_read_when_asked_anyway`; `a_file_replaced_is_seen_as_changed` even when its size is the same.
  - `strays_are_found`: `library-Kitchen MacBook.heracles` and `library 2.heracles` beside the main file are each copied and inspected; `notes.txt` makes `others` true; `.DS_Store`, `images` and `files` do not.
  - `library_heracles_that_is_a_folder_is_unreadable_and_nothing_is_copied`.
  - `putting_moves_a_whole_file_into_place`: after `folder_put` the folder's file equals the private one byte for byte, the private one is gone or left (either), and no `.partial` is in the folder.
  - `putting_refuses_when_the_folders_file_is_not_the_one_expected` (returns `None`, the folder's file untouched, the private file still there).
  - `putting_across_two_disks_goes_by_a_dotted_name`: not testable with two disks here; test the fallback directly through a `#[doc(hidden)] pub fn folder_put_copying(...)` that takes that path always: the file arrives whole and no `.partial` remains.
  - `a_folder_that_cannot_be_written_is_an_error_and_leaves_nothing` (the folder made read-only with `std::fs::set_permissions`; restored at the end).
  - `sweeping_removes_only_this_copys_old_leftovers`: three `.partial` files: this copy's, two hours old (its time set with `filetime`-free std: write then `File::set_modified`); this copy's, new; another copy's, old. Only the first goes.
  - `setting_aside_renames_and_never_overwrites`.
  In `core/tests/folder_carry.rs`:
  - `a_picture_goes_into_the_folder_and_out_to_the_other_mac`: Study stores a picture in a page; `folder_carry(folder)` puts `images/ab/<hash>` in; Kitchen, joined, carries: `brought` names the hash, `image_path` on Kitchen gives a file with the same bytes.
  - `a_pdf_travels_the_same_way`.
  - `a_file_whose_bytes_are_not_its_name_is_not_accepted`: the folder's copy truncated by the test: Kitchen's carry leaves nothing under the final name, counts it as waiting, and takes it when the folder's file is whole again.
  - `a_note_whose_file_is_nowhere_is_waiting` (the folder's and Study's copies both removed by the test: `waiting == 1`).
  - `a_pdf_deleted_for_good_leaves_the_folder`: Study deletes the PDF's note; `folder_let_go` has the hash; carry removes `files/…` from the folder and empties the table.
  - `a_pdf_another_note_still_shows_is_put_back`: Kitchen duplicated the PDF's note before Study deleted the original; Study's carry removes the file; Kitchen's next carry puts it in again; Study, joined to Kitchen and carried, has it.
  - `a_pdf_imported_again_before_the_carry_is_not_removed`.
  - `a_file_no_note_here_uses_is_left_alone` (a file under `images/` the test puts there).
  - `carrying_twice_does_nothing_the_second_time`.
- [ ] **Step 2: Run** both: fail to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `cargo test`. **Step 5: Commit:** `feat(core): the library file and its pictures and PDFs, in and out of a folder`.

### Task 12: Three Macs, at random

> **Not built.** The owner dropped this task on 2026-12-21 and tries the joining by hand. Nothing below is carried out, and no later task depends on it.

**Files:**
- Create: `core/tests/folder_random.rs`
- Modify: whatever in `core/src/store/folder/` the test proves wrong

**Interfaces:**
- Consumes: everything above. Produces: nothing new.

- A test, not a feature. Its generator is a small xorshift in the test file, seeded: no new crate.
- One run: three Macs joined to one library, a seed, 300 steps. A step is one of, by weight:
  - a change on one Mac: make a page, a section, a notebook, a list; rename; save a document with text unique to that step (`"s<seed>-<step>"`); move a note under another or among its siblings; favourite, archive, trash, restore; delete for good; empty the trash; duplicate; add, rename, reorder, delete a column; add a task or a subtask, change its title, its notes (unique text), tick it, move it, delete it; add, edit, delete a comment. An action the core refuses (`LastNotebook`, a move into itself) is skipped.
  - a stamp at a time the generator chooses, within two minutes either side of a running clock, so that clocks disagree;
  - a file made by one Mac and kept in a pool;
  - a file from the pool (any, however old) joined by a Mac. A file is never removed from the pool.
- After the steps: `settle` all three, then assert:
  1. `same` for each pair.
  2. **Nothing typed is missing:** for every unique text ever saved as a document or as a task's notes, either some note's document or some task's notes on the settled library holds it, or some Mac made an ordinary save of another text into that thing **while its own database held that very text in it**, or the thing was deleted for good on a Mac whose database held that very text in it at the moment of the delete. The test keeps this ledger as it goes.
  3. No rule of the database is broken: `PRAGMA foreign_key_check` and `PRAGMA integrity_check` clean on each; every note that is not a notebook has a parent; no parent chain loops; no two siblings share a position.
  4. Nothing to write: one more file from each to each takes nothing and is not `ahead`.
  5. No join returned an error at any step.
- `#[test] fn three_macs_at_random()` runs seeds 1 to 25. On failure it prints the seed and the step, so one run can be repeated: `fn one(seed: u64)` is callable from a second, ignored test that reads `FOLDER_SEED`.

- [ ] **Step 1: Write** the test and its ledger.
- [ ] **Step 2: Run** `cargo test --test folder_random -- --nocapture`. Whatever fails is a fault in Tasks 3 to 9, or in the spec.
- [ ] **Step 3: Fix** the core for each failure, adding to the task's own test file the smallest case that shows it. A failure that shows the **spec** wrong is not patched round: stop, and report it with the seed, the step and the shortest sequence found.
- [ ] **Step 4: Run** `cargo test` until all pass, then seeds 26 to 200 once (`FOLDER_SEEDS=26..200`), and record in the report how long 25 seeds take.
- [ ] **Step 5: Commit:** `test(core): three libraries changed and joined at random end the same`.

### Task 13: Whether this run uses a folder, which, and what to do with one that was chosen

**Files:**
- Create: `macos/Sources/HeraclesApp/LibraryFolder/LibraryFolderPolicy.swift`, `LibraryFolderSetting.swift`, `ThisMac.swift`, `FolderChoice.swift`
- Create: `macos/Tests/HeraclesAppTests/LibraryFolderChoiceTests.swift`

**Interfaces:**
- Consumes: the core's `Device`, `LibraryFile`, `Look`, `folderLook`, `folderInspect` (run `macos/build-core.sh --host-only` first).
- Produces:

```swift
enum LibraryFolderPolicy {
    /// The folder this run uses, or nil. With HERACLES_DATA_DIR set, only what HERACLES_LIBRARY_FOLDER names.
    static func folder(environment: [String: String], chosen: URL?) -> URL?
}
struct LibraryFolderSetting {
    init(defaults: UserDefaults)
    var folder: URL? { get nonmutating set }   // keys "libraryFolderBookmark" (Data) and "libraryFolderPath" (String)
}
enum ThisMac {
    /// HERACLES_DEVICE ("hardware|name") if set, for trials; else the Mac's hardware UUID and its name ("This Mac" if it has none).
    static func device(environment: [String: String]) -> Device
}
enum FolderChoice: Equatable {
    case write(URL)            // empty or new: this Mac's library goes in
    case join(URL)             // holds this same library
    case takeTheirs(URL)       // holds another, and this Mac's was never used
    case writeOver(URL)        // holds another that was never used, and this Mac has notes
    case ask(URL)              // holds another, and both have notes
    case needsAnEmptyFolder
    /// `look` is of `folder`; `inner` of its `Heracles` subfolder if there is one, nil if there is none.
    static func decide(folder: URL, look: Look, inner: Look?, libraryID: String?, formerIDs: [String], neverUsed: Bool) -> FolderChoice
}
```

- `decide` follows the spec's table in "Choosing". A folder with `others` true and no good library file is not used itself: the answer is for `folder/Heracles` (`.write` if `inner` is nil). A library file that is `Newer` or `Unreadable` in a chosen folder: `.join` (the round then shows the state). A file whose id is in `formerIDs` counts as this same library.
- The bookmark is made with no options (the app is not sandboxed). Reading: resolve the bookmark; if it is stale or fails, use the path; if the path names no folder, the URL is still returned (the round says the folder cannot be reached).

- [ ] **Step 1: Write the failing tests** (Swift Testing, `@MainActor struct`, a `UserDefaults(suiteName:)` made and removed by each test, folders under the temporary directory):
  - `aTrialOrATestUsesNoFolderWhateverWasChosen`, `aTrialNamesItsFolderInTheEnvironment`, `anOrdinaryRunUsesWhatWasChosen`.
  - `theChoiceIsKeptAndFollowsAFolderThatWasRenamed` (set, rename the folder on disk, read: the new URL), `aFolderThatIsGoneIsStillNamed`, `clearingItForgetsBoth`.
  - `theDeviceComesFromTheEnvironmentInATrial` (`"mac-a|Study MacBook"`), and `withoutOneItHasAHardwareIdAndAName` (both non-empty).
  - One test for each row of the table: `anEmptyFolderIsWrittenTo`, `aFolderHoldingThisLibraryIsJoined`, `aFolderHoldingALibraryThisMacHadBeforeIsJoined`, `aMacNeverUsedTakesTheFoldersLibrary`, `aLibraryNeverUsedInTheFolderIsWrittenOver`, `twoLibrariesWithNotesAreAskedAbout`, `bothNeverUsedTakesTheFolders`, `aFolderOfOtherThingsGetsAHeraclesFolder` (`.write(folder/Heracles)`), `anExistingHeraclesFolderIsJudgedByTheSameTable`, `aHeraclesFolderOfOtherThingsAsksForAnEmptyOne`.
  The `Look` values are made by really writing library files with the core into throwaway folders and calling `folderLook`.
- [ ] **Step 2: Run** `swift test --package-path macos --filter LibraryFolderChoiceTests`: fails to compile.
- [ ] **Step 3: Implement.** The hardware UUID comes from IOKit (`IOPlatformExpertDevice`, `kIOPlatformUUIDKey`). It is passed to the core, which hashes it: it is written nowhere else and never logged.
- [ ] **Step 4: Run** the filter, then the whole Swift suite. **Step 5: Commit:** `feat(macos): which folder, and what to do with one that was chosen`.

### Task 14: The round

**Files:**
- Create: `macos/Sources/HeraclesApp/LibraryFolder/LibraryFolderSync.swift`, `LibraryFolderSync+Round.swift`, `FolderOutside.swift`
- Create: `macos/Tests/HeraclesAppTests/LibraryFolderRoundTests.swift`, `LibraryFolderTestSupport.swift`
- Modify: `macos/Sources/HeraclesApp/AppModel.swift`

**Interfaces:**
- Consumes: Task 13 and the core's calls.
- Produces:

```swift
/// What a round needs from the Mac, so a test can stand in for it.
struct FolderOutside: Sendable {
    var now: @Sendable () -> Date
    var trash: @Sendable (URL) throws -> Void                    // real: FileManager.trashItem
    var hiddenVersions: @Sendable (URL) -> [URL]                 // real: iCloud's unresolved versions of the file, each a readable URL
    var resolveHiddenVersions: @Sendable (URL) throws -> Void    // real: marks them resolved and removes them
    static let real: FolderOutside
}

/// The core's calls a round makes, so a test can stand in for one of them. `real(store)` passes each straight through.
struct FolderCore: Sendable {
    var look: @Sendable (_ folder: String, _ privateDir: String, _ seen: FileMark?, _ readAnyway: Bool) throws -> Look
    var join: @Sendable (_ path: String, _ device: Device) throws -> JoinReport
    var writeFile: @Sendable (_ path: String, _ device: Device) throws -> String
    var put: @Sendable (_ file: String, _ folder: String, _ copyID: String, _ expect: FileMark?) throws -> FileMark?
    var carry: @Sendable (_ folder: String) throws -> CarryReport
    static func real(_ store: Store) -> FolderCore
}

@MainActor @Observable
final class LibraryFolderSync {
    enum State: Equatable {
        case off
        case upToDate(Date)
        case saving, takingIn
        case unreachable(since: Date)
        case newer
        case different(LibraryFile)
        case unreadable            // set aside, and this Mac's library written in its place
        case notJoined(String)
    }
    private(set) var state: State
    private(set) var folder: URL?
    /// Goes up each time a round brings pictures or PDFs here. Views that show one read it.
    private(set) var arrivals: Int
    init(model: AppModel, device: Device, folder: URL?, setting: LibraryFolderSetting? = nil,
         outside: FolderOutside = .real, core: FolderCore? = nil,
         afterAChange: Duration = .seconds(5), every: Duration = .seconds(60))
    /// One round: look, take in, write, carry. Returns when it is over. A round asked for while one runs is run once after it.
    func round() async
    /// The line for the foot of the sidebar, or nil when there is nothing to say there.
    var attention: String? { get }
    /// The line for the sheet.
    var line: String { get }
}
// AppModel
@ObservationIgnored var libraryFolder: LibraryFolderSync?
var privateFolder: URL? { get }    // from the core's `folderPrivateDir`
```

- `AppModel.init(store:)` is not changed.
- The round, as the spec's "When things happen": **look** off the main thread (`folderLook`, `read_anyway` when ten minutes have passed since the last read); **take in** on the main thread (`await model.flushEditors()`, then `folderJoin` for the main copy when its `file_id` is neither the last this Mac wrote nor the last it joined, then each stray that is this library's or a former id's, then each hidden version, each a `folderJoin`); **write** off the main thread when the last join was `ahead`, or the model has changed since the last write, or the folder has no file (`folderCarry` first, then `folderWriteFile` to `privateFolder/outgoing.heracles`, then `folderPut` expecting the mark seen; on `nil` go back to look, at most 3 times, then leave it); **carry** off the main thread (`folderCarry`; `arrivals` goes up if `brought` is not empty). Then: strays that were joined go to `outside.trash`, hidden versions are resolved, `folderSweep`.
- "Changed since the last write" is kept by the round's own `ChangeObserver` on the store, ignored while the round's own join runs.
- States: an `Io` error anywhere, or a folder that is not there: `.unreachable(since:)`, keeping the first `since`. `Newer`: `.newer`, and nothing is joined or written. A library id that is neither this library's nor a former one: `.different(file)`, and nothing is joined or written (Task 16 answers it). `Unreadable`: nothing is joined or written until ten minutes after it was first found so, by `outside.now`; then `folderSetAside`, write, `.unreadable`. A `CoreError.Join`: `.notJoined(message)`, and nothing is written while it lasts. Otherwise `.upToDate(now)`. A round with no folder does nothing and is `.off`.
- A round stamps (`folderStamp`) even when the look fails.
- The lines are the spec's, word for word. `attention` is nil for `.off`, `.upToDate`, `.saving`, `.takingIn`.

- [ ] **Step 1: Write the failing tests** in `LibraryFolderRoundTests.swift`. `LibraryFolderTestSupport.swift` gives `struct TestMac { let model: AppModel; let sync: LibraryFolderSync; let trashed: Box<[URL]> }` and `func twoMacs() throws -> (TestMac, TestMac, folder: URL)`: two stores in two throwaway data folders, devices `mac-a|Study MacBook` and `mac-b|Kitchen MacBook`, one throwaway library folder, both libraries joined to one id through the core, and an `outside` whose clock the test moves and whose trash records.
  - `aPageTypedOnOneMacIsInTheFolderAndThenOnTheOther`: a page on A, `await a.sync.round()`: the folder holds `library.heracles`; `await b.sync.round()`: B's `model.library` has the page; both states are `.upToDate`.
  - `aRoundWithNothingToDoWritesNothing`: the folder's file's mark is the same after two more rounds on each.
  - `bothMacsChangingThingsEndTheSameAfterAFewRounds` (four rounds alternating; both libraries list the same titles).
  - `aPictureArrivesAndIsCounted` (`arrivals` on B goes from 0 to 1; `imagePath` gives a file).
  - `anOpenEditorHandsOverBeforeTheJoin`: an `EditorCoordinator` on B showing P with unsaved typing (as `EditorCoordinatorTests` makes one); A's version of P arrives in a round on B: B has both texts, one of them in a note titled `… (from Study MacBook)`.
  - `aFolderThatIsGoneIsSaidSoAndCaughtUpWithLater`: the folder renamed away: `.unreachable`, `attention` is the spec's line, a page made meanwhile is kept; renamed back: next round `.upToDate` and the folder's file holds the page. `since` is the first failure's time across two failed rounds.
  - `aNewerFileStopsTheSharingAndChangesNothing` (the folder's file given `user_version` 7 by the test: `.newer`; the file's bytes unchanged after two rounds; A's page still there).
  - `anUnreadableFileIsSetAsideOnlyAfterTenMinutes`: garbage written as `library.heracles`; a round: nothing renamed; the clock moved 9 minutes: nothing; 11 minutes: the folder holds `library (unreadable <date>).heracles` with the garbage and a good `library.heracles`; `.unreadable`.
  - `aLibraryOfAnotherIdIsNotJoinedAndNotWrittenOver` (`.different`; the file's bytes unchanged; this Mac's notes unchanged).
  - `aJoinThatFailsWritesNothing`: with a `FolderCore` whose `join` throws `CoreError.Join`: `.notJoined` with its message, the folder's file unchanged after two rounds.
  - `aConflictCopyIsJoinedAndGoesToTheTrash`: a second file `library-Kitchen MacBook.heracles` made by B holding a page A lacks: after A's round A has the page and `trashed` names that file; a `.heracles` file of another library is not joined and not trashed.
  - `aHiddenVersionIsJoinedAndResolved` (the stand-in returns one URL; after the round the page is there and resolve was called once).
  - `theWriteStepTurnsBackWhenTheFileChangedUnderIt`: a `FolderCore` whose `put` first lets B replace the folder's file, once: A ends `.upToDate` holding B's page too, and the folder's file holds both.
  - `aRoundAskedForDuringARoundRunsOnceAfter` (three calls made together: the core's write is reached at most twice; all three calls return).
  - `withNoFolderARoundDoesNothing`.
- [ ] **Step 2: Run** the filter: fails to compile.
- [ ] **Step 3: Implement.** Off-main work goes through one serial queue or actor of the round's own. Nothing in a round may block the main thread on the folder.
- [ ] **Step 4: Run** the filter, then the whole suite. **Step 5: Commit:** `feat(macos): a round: look, take in, write, carry`.

### Task 15: What starts a round, and quitting

**Files:**
- Create: `macos/Sources/HeraclesApp/LibraryFolder/FolderWatcher.swift`, `macos/Tests/HeraclesAppTests/LibraryFolderTimingTests.swift`
- Modify: `macos/Sources/HeraclesApp/LibraryFolder/LibraryFolderSync.swift`, `HeraclesApp.swift`, `AppModel.swift`

**Interfaces:**
- Consumes: Task 14.
- Produces:

```swift
extension LibraryFolderSync {
    /// Begin watching and timing. Called once, at launch, when there is a folder; again when one is chosen.
    func start()
    func stopWatching()
    /// For quitting: one round, given up on after `limit`. Returns whether it finished.
    func lastRound(limit: Duration = .seconds(10)) async -> Bool
    static let afterAChange: Duration   // 5 s
    static let every: Duration          // 60 s
}
```

- A round is asked for: when the folder's contents change (a `DispatchSource` on the folder, and on `images` and `files` in it when they exist; several events within one second are one asking); every 60 s; 5 s after the last change the store announces that the round did not make itself; at once on `NSApplication.didResignActiveNotification`, `NSWorkspace.willSleepNotification`, `NSApplication.didBecomeActiveNotification` and `NSWorkspace.didWakeNotification`.
- `AppModel.prepareToQuit` becomes: flush the editors; GitHub as now; `await libraryFolder?.lastRound()`; the checkpoint. `HeraclesApp.init` makes the `LibraryFolderSync` from `LibraryFolderPolicy`, `LibraryFolderSetting(defaults: .standard)` and `ThisMac`, and calls `start()`. It does not wait for a round.
- The delays are the two `init` already takes.

- [ ] **Step 1: Write the failing tests** in `LibraryFolderTimingTests.swift` (waits are condition-based, 60 s limit, with the delays set to 50 ms and 200 ms):
  - `aChangeIsInTheFolderAMomentAfterItIsMade` (make a page, wait until the folder's file, inspected through the core, holds it).
  - `typingThatGoesOnIsSavedOnceAfterItStops`: ten saves 10 ms apart: the folder's file mark changes at most twice in that time.
  - `aChangeInTheFolderIsTakenInWithoutBeingAskedFor` (B started; A writes; wait until B's library has the page).
  - `theTickCatchesWhatTheWatcherMissed` (B started with watching turned off by a test flag; wait until B has the page).
  - `leavingTheAppSavesAtOnce` (post `didResignActiveNotification` to the default centre with `afterAChange` set to an hour: the folder's file has the page).
  - `whatTheRoundItselfTookInDoesNotStartAnother` (after B takes A's page in, the folder's file's mark is unchanged for a second).
  - `quittingSavesWhatWasJustTyped`: a page made, `await model.prepareToQuit()`: the folder's file holds it.
  - `quittingDoesNotWaitLongerThanItsLimit`: a `FolderCore` whose `look` blocks for 5 s and `lastRound(limit: .milliseconds(200))`: returns false within 2 s; the page is in the working copy.
  - `stoppingWatchingStopsEverything` (no round is run in the second after).
- [ ] **Step 2: Run** the filter: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the filter, then the whole suite. **Step 5: Commit:** `feat(macos): rounds start by themselves, and the last one before quitting`.

### Task 16: The sheet, the question, and the foot of the sidebar

**Files:**
- Create: `macos/Sources/HeraclesApp/LibraryFolder/LibraryFolderSync+Asking.swift`, `LibraryLocationView.swift`, `macos/Tests/HeraclesAppTests/LibraryFolderAskingTests.swift`
- Modify: `macos/Sources/HeraclesApp/Commands.swift`, `SidebarView.swift`, `RootView.swift`, `Workspace.swift`, `WindowCheck.swift`

**Interfaces:**
- Consumes: Tasks 13 to 15.
- Produces:

```swift
extension LibraryFolderSync {
    enum Answer { case addMine, useThat, cancel }
    /// What choosing `folder` leads to. Carries out everything but `.ask` and `.needsAnEmptyFolder`, which it returns for the sheet to show.
    func choose(_ folder: URL) async -> FolderChoice
    /// The answer to `.ask`, or to the state `.different`.
    func answer(_ answer: Answer) async
    /// Stop using the folder. Nothing in it is touched.
    func stop()
    /// Where "Use That Library" set this Mac's notes aside, for the sheet to show. Nil until it has.
    private(set) var setAside: URL? { get }
    /// The folder the last choice made inside the one chosen, for the sheet to say so.
    private(set) var madeInside: URL? { get }
}
// Workspace
var isLibraryLocationShown: Bool
```

- `choose`: `folderLook` of the folder and of its `Heracles` subfolder, `FolderChoice.decide`, then: `.write` and `.writeOver`: `folderBegin`, make the folder if needed, keep the setting, `start()`, a round (for `.writeOver` the first put expects the mark seen and replaces that file). `.join`: keep the setting, `start()`, a round. `.takeTheirs`: `folderUse` on the copy looked at, then as `.join`. `.ask`: the folder is remembered as pending, nothing is kept or written. `.needsAnEmptyFolder`: nothing.
- `answer(.addMine)`: strays that carry this library's id or a former one are joined first; `folderAddTo` with the main copy; keep the setting; `start()`; a round; joined strays to the trash. `answer(.useThat)`: the same strays are joined first, so that what is set aside holds them; `folderUse`; `setAside` set; then as above. `answer(.cancel)`: a pending choice is forgotten; in the state `.different` the folder is stopped being used.
- `stop()`: the setting cleared, watching stopped, state `.off`. The library keeps its id.
- **File ▸ Library Location…**, in the group that holds Import and Export, above them, with a divider after. It sets `isLibraryLocationShown` on the front window's workspace.
- The sheet (480 wide): a heading "Library Location"; where the library is kept ("On this Mac only" or the folder's path, in the middle-truncated form, selectable); the state's line; when `madeInside` is set, "The library is kept in a folder named Heracles inside the one you chose."; when `setAside` is set, "This Mac's notes were set aside at:" and the path, selectable; buttons **Choose Folder…** (an `NSOpenPanel` for one folder, can make folders, prompt "Choose"), **Show in Finder** and **Stop Using This Folder** (both only with a folder), **Done** (default). For `.ask` and for the state `.different` it shows instead: "This folder already holds a Heracles library.", "Add This Mac's Notes to It keeps both sets of notes in one library. Nothing is lost.", "Use That Library sets this Mac's notes aside in a file and replaces them with the folder's.", and buttons **Add This Mac's Notes to It** (default), **Use That Library**, **Cancel**. For `.needsAnEmptyFolder`: "That folder holds other things, and so does the Heracles folder inside it. Choose an empty folder."
- The foot of the sidebar: when `attention` is not nil, a row like the importing row, with `exclamationmark.icloud` in place of the progress view, the line in `.caption` secondary, two lines at most, and a click opens the sheet. Its accessibility label is the line.
- `WindowCheck` checks that the menu item is there and enabled.

- [ ] **Step 1: Write the failing tests** in `LibraryFolderAskingTests.swift`:
  - `choosingAnEmptyFolderPutsTheLibraryInIt`, `choosingAFolderOfOtherThingsMakesAHeraclesFolder` (`madeInside` set; `notes.txt` untouched; the setting names the inner folder).
  - `aSecondMacNeverUsedSimplyTakesTheLibrary` (no question; B has A's pages; B's backups folder has a `set-aside-` file all the same).
  - `aSecondMacWithNotesIsAsked`: `.ask` returned; the folder's file's bytes unchanged; B's setting still empty; then `answer(.addMine)`: both sets on B, and on A after a round.
  - `usingThatLibrarySetsThisMacsNotesAsideAndSaysWhere` (`setAside` names a file that exists; B has A's pages only).
  - `cancellingLeavesEverythingAsItWas`.
  - `twoMacsPointedAtAnEmptyFolderBeforeEitherSawTheOther`: both have notes; A chooses, then B's file replaces A's by the test (the service's doing); A's round: `.different`, `attention` not nil, nothing written; `answer(.addMine)` on A: after rounds both have both sets of notes and one library id.
  - `aLibraryNeverUsedInTheFolderIsWrittenOverWithoutAsking`.
  - `aStrayOfThisMacsFormerLibraryIsJoinedAndTrashedByTheAnswer`.
  - `stoppingLeavesTheFolderAlone` (bytes unchanged, state `.off`, a later change writes nothing).
  - `theSheetSaysTheStateInTheSpecsWords`: for each state, `line` equals the spec's sentence (the time formatted as the Mac formats a short time).
  - `theFootOfTheSidebarSpeaksOnlyWhenSomethingIsWrong`.
- [ ] **Step 2: Run** the filter: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the filter, the whole suite, then `macos/build-app.sh --host-only && macos/window-check.sh`. **Step 5: Commit:** `feat(macos): File ▸ Library Location…`.

### Task 17: The editors and the fields

**Files:**
- Modify: `macos/Sources/HeraclesApp/AppModel.swift`, `EditorCoordinator.swift`, `Whiteboard/WhiteboardCoordinator.swift`, `MindMap/MindMapCoordinator.swift`, `NoteDetailView.swift`, `TaskDetailView.swift`, `BoardView.swift`, `SidebarView.swift`, `PDFPaneController.swift`
- Create: `macos/Sources/HeraclesApp/FieldText.swift`, `macos/Tests/HeraclesAppTests/LibraryFolderEditorTests.swift`, `FieldTextTests.swift`

**Interfaces:**
- Consumes: `save_document_from` (Task 10), `arrivals` (Task 14).
- Produces:

```swift
// AppModel: replaces `saveDocument(_:content:origin:)` for the three coordinators. The old one stays for the rest.
func saveDocument(_ noteID: String, content: String, origin: String?, basedOn revision: Int64)

/// What a field showed when the caret came, so that it writes only what the person changed.
struct FieldText: Equatable {
    private(set) var shown: String          // what the field shows
    private(set) var began: String?         // what it showed when the caret arrived; nil with no caret
    init(_ stored: String)
    mutating func focus()                   // the caret arrived
    mutating func type(_ text: String)
    /// The store changed. An untouched field follows it, caret or not. A field the person changed keeps their text.
    mutating func stored(_ text: String)
    /// The caret left. Returns the text to write, or nil when the person changed nothing.
    mutating func blur() -> String?
}
```

- Each coordinator passes the revision it last loaded or was told its own save became (`shown.revision`) as `basedOn`, in both its immediate and its deferred save. After a save it takes the revision from the model as now.
- Fields that use `FieldText`: a note's title (`NoteDetailView`), a task's title, notes and location (`TaskDetailView`; the notes' save 600 ms after typing writes only if the text differs from `began`, and then `began` becomes what was written), a column's name where it is edited in place (`BoardView`), and the sidebar's Rename alert (Rename does nothing when the text is what the alert opened with).
- A picture that failed to load is asked for again when `model.libraryFolder?.arrivals` changes: the editor reloads the pictures it shows as missing, without reloading the document. A PDF pane whose file is not there shows "This PDF hasn't arrived from the folder yet." in place of the pages and loads the file when `arrivals` changes.

- [ ] **Step 1: Write the failing tests.** `FieldTextTests.swift`:
  - `anUntouchedFieldWritesNothingWhenTheCaretLeaves`, `anUntouchedFieldFollowsTheStoreEvenWithTheCaretInIt` (focus, `stored("B's title")`, blur: nil, and `shown` is "B's title").
  - `whatThePersonTypedIsWritten`, `whatThePersonTypedIsKeptWhenTheStoreChanges` (focus, type, `stored(...)`, blur: the typed text).
  - `typingBackToWhatItWasWritesNothing`.
  - `afterWritingTheFieldBeginsAgainFromWhatItWrote`.
  `LibraryFolderEditorTests.swift` (two Macs from Task 14's support):
  - `aPageBeingTypedInKeepsItsTextAndTheOtherMacsIsKeptBesideIt`: B's `EditorCoordinator` shows P; A's edit of P arrives in a round on B **with B's editor made dirty just after the hand-over** (the test types into the editor from the store's change observer, so the key lands after the join and before the editor is told); B's deferred save runs: P has B's text; a page `… (from Study MacBook)` has A's; nothing of either is missing; after rounds A has both.
  - the same for a whiteboard through `WhiteboardCoordinator` and a mind map through `MindMapCoordinator`.
  - `anEditorThatHoldsNothingSimplyShowsTheOtherMacsText` (no copy).
  - `twoWindowsOnOneMacBehaveAsBefore`: with no folder, a dirty editor's save over another window's save makes no copy.
  - `aTitleFieldWithTheCaretRestingInItDoesNotUndoARename`: `NoteDetailView`'s title logic driven through `FieldText` as the view drives it: B's caret in P's title, untouched; A renames P; a round on B; the caret leaves: P's title is A's on both.
  - `aTasksNotesFieldLikewise`, `renameInTheSidebarWithNothingChangedDoesNothing`.
  - `aPictureThatArrivesLaterShowsWithoutTheNoteBeingReopened`: B shows a page whose picture's file is not there (the editor's image view holds none); the file is put in the folder; a round: the image view holds the picture.
  - `aPdfWhoseFileHasNotArrivedSaysSoAndThenShowsIt`.
- [ ] **Step 2: Run** the two filters: fail to compile.
- [ ] **Step 3: Implement.** Do not change what a dirty editor does with a change from another window: only what its save tells the core.
- [ ] **Step 4: Run** the filters, then the whole suite: every existing editor, whiteboard, mind map, board and sidebar test passes unchanged. **Step 5: Commit:** `fix(macos): old text in an editor or a field is never written over a change from elsewhere`.

### Task 18: Two real copies of the app on one folder

**Files:**
- Create: `macos/folder-check.sh`, `macos/Sources/HeraclesApp/FolderCheck.swift`
- Modify: `macos/Sources/HeraclesApp/main.swift` (or wherever `WindowCheck.argument` is read), `macos/test-release-scripts.sh` if it lists the scripts

**Interfaces:**
- Consumes: the built app. Produces: `macos/folder-check.sh`, which prints `FOLDER CHECK PASSED` and exits 0, or says what failed and exits 1.

- The script, modelled on `macos/window-check.sh`: makes a throwaway root under `build/folder-check/`; starts the built app twice, as `window-check.sh` starts its one copy, each with its own `HERACLES_DATA_DIR`, the same `HERACLES_LIBRARY_FOLDER`, `HERACLES_DEVICE` `check-a|Study MacBook` and `check-b|Kitchen MacBook`, `HERACLES_GITHUB` off, and `--folder-check <role> <script file>`. Neither copy is brought to the front. It never uses a folder outside `build/folder-check/`.
- `FolderCheck` (in the app, behind the argument, refused unless `HERACLES_DATA_DIR` is set): the two copies take turns through files in the throwaway root (`a.1.done`, `b.1.done`…), each step with a 60 s limit:
  1. A makes a page "Garden plan" with text; B waits until it has it, by itself.
  2. B edits it; A waits until it has B's text.
  3. Both edit it within one second of a signal; both wait until each has two notes, one titled `Garden plan (from …)`, holding both texts between them.
  4. A makes a list and two tasks; B ticks one while A ticks the other, on a signal; both wait until both are ticked and there is one list.
  5. A deletes a section for good while B edits a page in it, on a signal; both wait until both have the section back holding that page.
  6. A stores a picture in a page; B waits until `imagePath` gives a file.
  7. B quits by the app's own quit path with a page made in the same run-loop turn; A waits until it has that page.
  Each copy then checks its own database with `PRAGMA integrity_check` and `foreign_key_check` through the core's existing test hook if there is one, else through a new `#[doc(hidden)] pub fn folder_check_database(&self) -> Result<Vec<String>>` in the core.
- [ ] **Step 1: Write** `FolderCheck.swift` and the script.
- [ ] **Step 2: Run** `macos/build-app.sh --host-only && macos/folder-check.sh`. Expected: `FOLDER CHECK PASSED`.
- [ ] **Step 3: Fix** what it shows, with a test in the task that owns the fault.
- [ ] **Step 4: Run** it three times running, and `macos/window-check.sh` once.
- [ ] **Step 5: Commit:** `test(macos): two real copies of the app on one folder`.

### Task 19: The size measured, and the record brought up to date

**Files:**
- Create: `macos/Tests/HeraclesAppTests/LibraryFolderLimitTests.swift`, `core/tests/folder_size.rs`
- Modify: `README.md`, `docs/status.md`, `CHANGELOG.md`, `BUILDING.md`

**Interfaces:**
- Consumes: everything.

- [ ] **Step 1: Measure in the core** (`core/tests/folder_size.rs`, `#[ignore]`, run with `cargo test --release --test folder_size -- --ignored --nocapture`): a library of 2,000 pages of about 2 KB each in 20 sections, 10 lists of 20 tasks. Print: the first stamp; a stamp with nothing changed; a stamp after 20 pages changed; `folder_write_file`; a join in which 20 pages changed; a join with nothing changed; the library file's size. Assert the spec's limits: stamp plus join of 20 under 50 ms, the file under 250 ms.
- [ ] **Step 2: Measure in the app** (`LibraryFolderLimitTests`, run as `swift test -c release -Xswiftc -enable-testing --package-path macos --filter LibraryFolderLimitTests`): with that library, the main-thread time of a round with nothing to do is under 20 ms (measured as the longest stretch the main actor is held, by a timer on the main run loop that records the gaps between its firings).
- [ ] **Step 3: If a limit is missed,** find why and fix it in the task that owns it. If it cannot be met, do not loosen the test: report the number.
- [ ] **Step 4: Bring the record up to date.**
  - `README.md`: a line in the features list ("**A library folder.** …"), a section "A library folder" after "Data storage" saying what the person does and sees, what is in the folder, that a working copy stays on each Mac, what is kept twice, what does not travel, and the limit on size; "Data storage" corrected (the `folder/` and new `backups/` names; the sixth schema refused by 0.7.0 and before).
  - `docs/status.md`: a section "A library folder" in the form of "Mind maps": what was built, the measured numbers, the calls that are the owner's to overturn (the spec's list), what was not tried (the spec's list), known limits, and how to go back to a safety copy by hand (the spec's sentence made into steps). A row in the table of risks for each line of the spec's "Found by a second reading", naming its test.
  - `CHANGELOG.md`: under `## [Unreleased]`.
  - `BUILDING.md`: `macos/folder-check.sh` beside the window check; `HERACLES_LIBRARY_FOLDER` and `HERACLES_DEVICE` beside `HERACLES_DATA_DIR`.
- [ ] **Step 5: Run** `cargo test`, `macos/build-core.sh --host-only`, the whole Swift suite, `macos/test-release-scripts.sh`, `macos/build-app.sh --host-only`, `macos/window-check.sh`, `macos/folder-check.sh`. **Commit:** `docs: the library folder, measured and recorded`.
