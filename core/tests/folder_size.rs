//! A library kept in a folder: how long it takes with a library of some
//! size, against the limits the design sets.
//!
//! It is ignored, as it is slow to build and means something only in a
//! release build. Run it with
//! `cargo test --release --test folder_size -- --ignored --nocapture`.
//!
//! Each time is the best of five runs, so that other work on the machine
//! counts as little as it can.

mod support;

use heracles_core::store::DATABASE_FILE;
use heracles_core::{Device, NewNote, NewTask, NoteKind, Store, folder_inspect};
use serde_json::json;
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};
use support::folder::{KITCHEN, Mac, STUDY, adopt, mac, raw, settle};
use tempfile::TempDir;

const RUNS: usize = 5;
const SECTIONS: usize = 20;
const PAGES_PER_SECTION: usize = 100;
const LISTS: usize = 10;
const TASKS_PER_LIST: usize = 20;
const CHANGED: usize = 20;

/// The design's limits.
const STAMP_AND_JOIN: Duration = Duration::from_millis(50);
const MAKING_THE_FILE: Duration = Duration::from_millis(250);

/// Words a page is made of, so that no two pages say the same.
const WORDS: [&str; 16] = [
    "harbour", "lantern", "orchard", "granite", "meadow", "copper", "willow", "ember", "quarry", "thistle", "saffron",
    "beacon", "hollow", "juniper", "cobalt", "marsh",
];

/// A document of one paragraph of about 2 KB, different for each page and
/// each version of it.
fn about_two_kilobytes(page: usize, version: usize) -> String {
    let mut text = format!("Page {page}, version {version}.");
    let mut word = page * 7 + version * 3;
    while text.len() < 2000 {
        text.push(' ');
        text.push_str(WORDS[word % WORDS.len()]);
        word = word * 5 + 1;
    }
    json!({"type": "doc", "content": [
        {"type": "paragraph", "content": [{"type": "text", "text": text}]}
    ]})
    .to_string()
}

/// A library of 2,000 pages in 20 sections and 10 lists of 20 tasks, made
/// once in a folder of its own, and closed so that it can be copied whole.
/// Returns the folder and the pages' ids.
fn the_library() -> (TempDir, Vec<String>) {
    let dir = tempfile::tempdir().unwrap();
    let store = Store::open(dir.path()).unwrap();
    let mut pages = Vec::new();
    for section in 0..SECTIONS {
        let section = store
            .create_note(NewNote {
                kind: Some(NoteKind::Section),
                title: Some(format!("Section {}", section + 1)),
                ..NewNote::default()
            })
            .unwrap();
        for _ in 0..PAGES_PER_SECTION {
            let number = pages.len();
            let page = store
                .create_note(NewNote {
                    parent_id: Some(section.id.clone()),
                    title: Some(format!("Page {}", number + 1)),
                    content: Some(about_two_kilobytes(number, 0)),
                    ..NewNote::default()
                })
                .unwrap();
            pages.push(page.id);
        }
    }
    for list in 0..LISTS {
        let list = store
            .create_note(NewNote {
                kind: Some(NoteKind::TodoList),
                title: Some(format!("List {}", list + 1)),
                ..NewNote::default()
            })
            .unwrap();
        let column = store.list_columns(&list.id).unwrap().remove(0);
        for task in 0..TASKS_PER_LIST {
            store
                .create_task(NewTask {
                    todo_list_id: list.id.clone(),
                    column_id: Some(column.id.clone()),
                    title: Some(format!("Task {}", task + 1)),
                    ..NewTask::default()
                })
                .unwrap();
        }
    }
    drop(store);
    (dir, pages)
}

/// A Mac whose working copy is a copy of the library in `from`, opened
/// afresh: it has never been stamped, and its connection remembers nothing.
fn copy_of(from: &Path, name: &str) -> Mac {
    let dir = tempfile::tempdir().unwrap();
    std::fs::copy(from.join(DATABASE_FILE), dir.path().join(DATABASE_FILE)).unwrap();
    let store = Store::open(dir.path()).unwrap();
    Mac { dir, store, device: Device { hardware: name.to_string(), name: name.to_string() } }
}

fn timed(work: impl FnOnce()) -> Duration {
    let start = Instant::now();
    work();
    start.elapsed()
}

fn ms(duration: Duration) -> String {
    format!("{:.1} ms", duration.as_secs_f64() * 1000.0)
}

fn path(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

/// A private copy of the library file at `file` for `to` to join.
fn private_copy(to: &Mac, file: &Path) -> PathBuf {
    let copy = to.dir.path().join(format!("incoming-{}.heracles", uuid::Uuid::new_v4()));
    std::fs::copy(file, &copy).unwrap();
    copy
}

/// The times of one round of taking in a file.
struct Round {
    /// The look's inspection of the private copy it has just made.
    look: Duration,
    /// The same inspection once more, as the join makes it before it reads
    /// the file. It is timed apart, so that the join's share is known.
    inspect_again: Duration,
    stamp: Duration,
    join: Duration,
    /// How many things the join took.
    taken: u32,
}

impl Round {
    /// The stamp and the join: what the design's limit is about.
    fn stamp_and_join(&self) -> Duration {
        self.stamp + self.join
    }
}

/// One round of `to` taking in `file` as the app runs it: the look copies
/// the file to a private place and inspects the copy, then the store is
/// stamped and the copy joined.
fn round(to: &Mac, file: &Path) -> Round {
    let copy = private_copy(to, file);
    let look = timed(|| {
        folder_inspect(path(&copy));
    });
    let inspect_again = timed(|| {
        folder_inspect(path(&copy));
    });
    let stamp = timed(|| {
        to.store.folder_stamp(to.device.clone()).unwrap();
    });
    let mut taken = 0;
    let join = timed(|| {
        taken = to.store.folder_join(path(&copy), to.device.clone()).unwrap().taken;
    });
    std::fs::remove_file(&copy).unwrap();
    Round { look, inspect_again, stamp, join, taken }
}

/// The best of each time of `rounds`, said in a line.
fn said(rounds: &[Round]) -> String {
    let best_of = |time: fn(&Round) -> Duration| ms(best(&rounds.iter().map(time).collect::<Vec<_>>()));
    format!(
        "{} (the stamp {}, the join {}, of which inspecting the file again about {}; before them, the look's inspection {})",
        best_of(Round::stamp_and_join),
        best_of(|round| round.stamp),
        best_of(|round| round.join),
        best_of(|round| round.inspect_again),
        best_of(|round| round.look),
    )
}

/// Change `CHANGED` pages on `mac`, each to a version it has not had.
fn change_pages(mac: &Mac, pages: &[String], version: usize) {
    for (number, id) in pages.iter().enumerate().take(CHANGED) {
        mac.store.save_document(id, &about_two_kilobytes(number, version), None).unwrap();
    }
}

/// Make the next join of `mac` the first of a day that changes anything:
/// the day's safety copy is forgotten and removed.
fn forget_the_safety_copy(mac: &Mac) {
    raw(mac).execute("DELETE FROM folder_meta WHERE key = 'safety'", []).unwrap();
    let backups = mac.dir.path().join("backups");
    if backups.exists() {
        std::fs::remove_dir_all(backups).unwrap();
    }
}

fn best(times: &[Duration]) -> Duration {
    *times.iter().min().unwrap()
}

#[test]
#[ignore = "slow; it means something only in a release build"]
fn a_library_of_two_thousand_pages_is_stamped_written_and_joined_within_the_limits() {
    let (library, pages) = the_library();
    println!("A library of {} pages in {SECTIONS} sections, and {LISTS} lists of {TASKS_PER_LIST} tasks.", pages.len());
    println!("Each time is the best of {RUNS} runs.");

    // The first stamp, each on a working copy opened afresh.
    let mut firsts = Vec::new();
    let mut macs = Vec::new();
    for _ in 0..RUNS {
        let mac = copy_of(library.path(), STUDY);
        mac.store.folder_begin(mac.device.clone()).unwrap();
        firsts.push(timed(|| {
            mac.store.folder_stamp(mac.device.clone()).unwrap();
        }));
        macs.push(mac);
    }
    let study = macs.remove(0);
    drop(macs);
    println!("The first stamp: {}", ms(best(&firsts)));

    let nothing: Vec<Duration> = (0..RUNS)
        .map(|_| {
            timed(|| {
                assert!(!study.store.folder_stamp(study.device.clone()).unwrap());
            })
        })
        .collect();
    println!("A stamp with nothing changed: {}", ms(best(&nothing)));

    let made = study.dir.path().join("outgoing.heracles");
    let writes: Vec<Duration> = (0..RUNS)
        .map(|_| {
            timed(|| {
                study.store.folder_write_file(path(&made), study.device.clone()).unwrap();
            })
        })
        .collect();
    let size = std::fs::metadata(&made).unwrap().len();
    println!("folder_write_file: {}", ms(best(&writes)));
    println!("The library file's size: {size} bytes ({:.1} MB)", size as f64 / 1_000_000.0);

    // Kitchen takes Study's library, and the two settle.
    let kitchen = mac(KITCHEN);
    adopt(&study, &kitchen);
    settle(&[&study, &kitchen]);

    // Each run, Kitchen changes 20 pages and writes its file, and Study
    // takes it in on a day that already has its safety copy.
    let mut kitchen_stamps = Vec::new();
    let mut changed = Vec::new();
    let from_kitchen = kitchen.dir.path().join("outgoing.heracles");
    for run in 0..RUNS {
        change_pages(&kitchen, &pages, run + 1);
        kitchen_stamps.push(timed(|| {
            assert!(kitchen.store.folder_stamp(kitchen.device.clone()).unwrap());
        }));
        kitchen.store.folder_write_file(path(&from_kitchen), kitchen.device.clone()).unwrap();
        let round = round(&study, &from_kitchen);
        assert_eq!(round.taken, CHANGED as u32, "the join did not take the pages that changed");
        changed.push(round);
    }
    println!("A stamp after {CHANGED} pages changed: {}", ms(best(&kitchen_stamps)));
    println!("A stamp and a join in which {CHANGED} pages changed: {}", said(&changed));

    // The same file again: there is nothing in it to take.
    let idle: Vec<Round> = (0..RUNS)
        .map(|_| {
            let round = round(&study, &from_kitchen);
            assert_eq!(round.taken, 0, "a file taken in already had something to take");
            round
        })
        .collect();
    println!("A stamp and a join with nothing changed: {}", said(&idle));

    // The first join of a day that changes anything makes the day's safety
    // copy first. It is made once a day, and is not held to the limit.
    let mut firsts_of_day = Vec::new();
    for run in 0..RUNS {
        change_pages(&kitchen, &pages, RUNS + run + 1);
        kitchen.store.folder_write_file(path(&from_kitchen), kitchen.device.clone()).unwrap();
        forget_the_safety_copy(&study);
        firsts_of_day.push(round(&study, &from_kitchen));
        assert!(study.dir.path().join("backups").exists(), "the first join of the day made no safety copy");
    }
    println!(
        "A stamp and the first join of a day, safety copy and all, in which {CHANGED} pages changed: {}",
        said(&firsts_of_day)
    );

    let stamp_and_join = best(&changed.iter().map(Round::stamp_and_join).collect::<Vec<_>>());
    assert!(
        stamp_and_join < STAMP_AND_JOIN,
        "a stamp and a join of {CHANGED} changed pages took {}, over the limit of {}",
        ms(stamp_and_join),
        ms(STAMP_AND_JOIN)
    );
    assert!(
        best(&writes) < MAKING_THE_FILE,
        "making the library file took {}, over the limit of {}",
        ms(best(&writes)),
        ms(MAKING_THE_FILE)
    );
}
