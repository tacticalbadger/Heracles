//! Joining: taking in what a library file holds. Here it is decided, thing
//! by thing and part by part, from what each side records of it. Deciding
//! writes nothing: `apply` stores what was decided.
//!
//! A reader takes nothing on trust. What the file does not account for is
//! decided as if the file had never heard of it, and waits for a file that
//! does.

use super::super::Store;
use super::apply::{self, Held};
use super::counts::{Counts, Order};
use super::file::inspect;
use super::identity;
use super::parts::{self, Kind};
use super::stamp::stamp;
use crate::error::{CoreError, Result};
use crate::folder::{Device, JoinReport, LibraryFileState};
use rusqlite::{Connection, ErrorCode, OpenFlags};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

/// What names a thing: its kind and its id.
pub(super) type Key = (Kind, String);

/// What one side records of one part of a thing.
#[derive(Debug, Clone)]
pub(super) struct Part {
    pub counts: Counts,
    /// The counts as the side wrote them, to be stored as they are.
    pub written: String,
    /// `None` when the thing is gone.
    pub hash: Option<String>,
    pub at: String,
}

/// A row of `folder_things`, without the three columns that are a working
/// copy's own bookkeeping.
#[derive(Debug, Clone)]
pub(super) struct Row {
    pub gone: bool,
    pub says: Part,
    pub sits: Part,
}

impl Row {
    /// True if this row records something the file's row does not: a change
    /// to either part that the file has not seen. Counts that are the same
    /// over another hash, or over a mark on one side only, should never
    /// happen, and are such a change too. A row that is merely behind the
    /// file's records nothing the file lacks.
    fn beyond(&self, file: &Row) -> bool {
        let says = self.says.counts.compare(&file.says.counts);
        let sits = self.sits.counts.compare(&file.sits.counts);
        if [says, sits].iter().any(|order| matches!(order, Order::Ahead | Order::Apart)) {
            return true;
        }
        if self.gone != file.gone {
            return says == Order::Same;
        }
        (says == Order::Same && self.says.hash != file.says.hash)
            || (sits == Order::Same && self.sits.hash != file.sits.hash)
    }
}

/// One side of a join: this Mac's library, or the file's.
pub(super) struct Side {
    /// What it records of every thing it has heard of.
    pub rows: BTreeMap<Key, Row>,
    /// When each thing it holds was last changed, as the thing's own row
    /// has it.
    pub times: HashMap<Key, String>,
    /// The file's rows the join does not go by, because the file does not
    /// account for what they record. Nothing is decided from them. They
    /// still say what the file has heard of.
    left: HashSet<Key>,
}

impl Side {
    /// This Mac's side. It is read after a stamp, so every row is of a
    /// thing this Mac holds or of a mark it keeps.
    fn ours(tx: &Connection) -> Result<Side> {
        Ok(Side { rows: rows(tx)?, times: times(tx)?, left: HashSet::new() })
    }

    /// The file's side, as far as the file accounts for it. A thing with no
    /// row is never looked at, since only rows are compared. A row with
    /// neither a thing nor a gone mark, and a mark against a thing that is
    /// there, record what the file does not hold, and are left out.
    fn of_file(file: &Connection) -> Result<Side> {
        let times = times(file)?;
        let rows = rows(file)?;
        let unheld = rows.iter().filter(|(key, row)| row.gone == times.contains_key(*key));
        let left = unheld.map(|(key, _)| key.clone()).collect();
        Ok(Side { rows, times, left })
    }

    /// What the side records of a thing, if the join goes by it.
    fn row(&self, key: &Key) -> Option<&Row> {
        self.rows.get(key).filter(|_| !self.left.contains(key))
    }

    /// True if the side holds the thing: it has heard of it, and it is not
    /// gone.
    fn holds(&self, key: &Key) -> bool {
        self.row(key).is_some_and(|row| !row.gone)
    }
}

/// How the two sides stand on one part of a thing. Each is a row of the
/// table in the design, "Taking in the folder's library".
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Standing {
    /// This Mac has it, and the file has never heard of it.
    OnlyHere,
    /// The file has it, and this Mac has never heard of it.
    OnlyThere,
    /// The file marks it gone, and this Mac has never heard of it.
    GoneOnlyThere,
    /// This Mac marks it gone, and the file has never heard of it.
    GoneOnlyHere,
    /// Both have it, or both mark it gone, and each has seen what the other
    /// has.
    Same,
    /// Both have it, and the file has seen everything this Mac has, and more.
    Behind,
    /// Both have it, and this Mac has seen everything the file has, and more.
    Ahead,
    /// Both have it, and each has seen a change the other has not. Counts
    /// that are the same over hashes that differ should never happen, and
    /// are apart too.
    Apart,
    /// Both mark it gone, and their counts differ.
    BothGone,
    /// One marks it gone, and the other has it.
    GoneAgainstThere,
}

/// What a join does about one part of a thing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Verdict {
    /// This Mac's part stays as it is.
    Keep,
    /// The file's part is stored here.
    Take,
    /// The two stand in a way that has no rule here yet. Until it has one,
    /// this Mac's part stays exactly as it is, and the file's is not taken.
    Unsettled,
}

impl Standing {
    /// How the two sides stand on what a thing says.
    fn of_says(here: Option<&Row>, there: Option<&Row>) -> Standing {
        match (here, there) {
            (Some(here), None) if here.gone => Standing::GoneOnlyHere,
            (Some(_), None) => Standing::OnlyHere,
            (None, Some(there)) if there.gone => Standing::GoneOnlyThere,
            (None, Some(_)) => Standing::OnlyThere,
            (Some(here), Some(there)) => match (here.gone, there.gone) {
                (false, false) => Standing::of_part(&here.says, &there.says),
                (true, true) if here.says.counts == there.says.counts => Standing::Same,
                (true, true) => Standing::BothGone,
                (true, false) | (false, true) => Standing::GoneAgainstThere,
            },
            // Neither has heard of it: there is nothing to settle.
            (None, None) => Standing::Same,
        }
    }

    /// How the two sides stand on a part of a thing both have.
    fn of_part(here: &Part, there: &Part) -> Standing {
        match here.counts.compare(&there.counts) {
            Order::Same if here.hash == there.hash => Standing::Same,
            Order::Same | Order::Apart => Standing::Apart,
            Order::Behind => Standing::Behind,
            Order::Ahead => Standing::Ahead,
        }
    }

    /// What is done about a part that stands so.
    fn verdict(self) -> Verdict {
        match self {
            Standing::Same | Standing::OnlyHere | Standing::GoneOnlyHere | Standing::Ahead => Verdict::Keep,
            Standing::OnlyThere | Standing::Behind => Verdict::Take,
            // These four wait for their rules: a mark to record, two sets
            // of marks to make one, a mark against a thing that is there,
            // and two versions that are apart.
            Standing::GoneOnlyThere | Standing::BothGone | Standing::GoneAgainstThere | Standing::Apart => {
                Verdict::Unsettled
            }
        }
    }
}

/// What a join does about one thing: a verdict for each of its two parts.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) struct Decision {
    pub kind: Kind,
    pub id: String,
    /// True if this Mac holds the thing as the join begins. What is taken
    /// of a thing it does not hold is the thing whole.
    pub here: bool,
    /// What is done about what the thing says.
    pub says: Verdict,
    /// What is done about where it sits.
    pub sits: Verdict,
    /// The time the file's row was last changed, when both hold the thing
    /// and the file's time is the later. It is kept here too, whatever is
    /// done about the parts: the time is part of neither, and the later of
    /// the two travels.
    pub later: Option<String>,
}

impl Decision {
    pub(super) fn key(&self) -> Key {
        (self.kind, self.id.clone())
    }

    /// True if anything of the file's is stored.
    pub(super) fn takes(&self) -> bool {
        self.says == Verdict::Take || self.sits == Verdict::Take
    }
}

/// Decide what is done about every thing either side has heard of. This
/// reads the two sides and nothing else, and it writes nothing.
pub(super) fn decide(mine: &Side, theirs: &Side) -> Vec<Decision> {
    let believed = theirs.rows.keys().filter(|key| !theirs.left.contains(*key));
    let keys: BTreeSet<&Key> = mine.rows.keys().chain(believed).collect();
    keys.into_iter()
        .map(|key| {
            let (here, there) = (mine.row(key), theirs.row(key));
            let says = Standing::of_says(here, there);
            // Where a thing sits is settled apart from what it says only
            // when both sides have it. Otherwise it goes with what it says:
            // a thing is taken whole, or not at all.
            let both = here.zip(there).filter(|(here, there)| !here.gone && !there.gone);
            let sits = both.map_or(says, |(here, there)| Standing::of_part(&here.sits, &there.sits));
            let later = both.and_then(|_| {
                let (ours, file) = (mine.times.get(key)?, theirs.times.get(key)?);
                (file > ours).then(|| file.clone())
            });
            let (says, sits) = (says.verdict(), sits.verdict());
            Decision { kind: key.0, id: key.1.clone(), here: mine.holds(key), says, sits, later }
        })
        .collect()
}

/// Join the library file at `path`, a private copy, into the store's
/// library: stamp, decide, store, and stamp what the join itself changed,
/// in one write. Either all of it is stored or none of it is.
pub(super) fn join(store: &Store, path: &str, device: &Device, now: &str) -> Result<JoinReport> {
    let looked = inspect(path);
    if looked.state != LibraryFileState::Good {
        return Err(CoreError::invalid("the file is not a library file this version of Heracles can take in"));
    }
    let file = Connection::open_with_flags(path, OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX)?;

    let joined = store.write(|tx, changes| {
        if identity::library_id(tx)? != looked.library_id {
            return Err(CoreError::invalid("the file is another library's, and is not joined into this one"));
        }
        // A thing may be stored before what it is inside. The rules are
        // checked when the write is committed, and not before.
        tx.execute_batch("PRAGMA defer_foreign_keys = ON")?;
        let copy = identity::copy_id(tx, device)?;
        stamp(tx, &copy, now)?;

        let mine = Side::ours(tx)?;
        let mut theirs = Side::of_file(&file)?;
        let (decisions, held) = plan(&mine, &mut theirs, &file);
        let taken = apply::store(tx, &decisions, &held, &mine, &theirs, changes)?;
        stamp(tx, &copy, now)?;

        // This Mac is ahead when it holds something the file lacks: a thing
        // the file has no row for, or a change the file's row has not seen.
        // A thing the join could not take does not make it so. There the
        // file is the one ahead, and a file made here would have nothing to
        // tell it: two Macs would write back and forth for ever.
        let ahead = rows(tx)?.iter().any(|(key, row)| theirs.rows.get(key).is_none_or(|file| row.beyond(file)));
        Ok(JoinReport { taken, deleted: 0, kept_twice: Vec::new(), ahead })
    });
    joined.map_err(|error| match error {
        // A rule of the database that the join would have broken. The write
        // is undone, and it is said in the join's own words.
        CoreError::Database(rusqlite::Error::SqliteFailure(failure, message))
            if failure.code == ErrorCode::ConstraintViolation =>
        {
            CoreError::Join(message.unwrap_or_else(|| failure.to_string()))
        }
        other => other,
    })
}

/// Decide, and read from the file whatever is to be taken, checking each
/// thing against its row as it is read. The row of what the file does not
/// account for is left out, and the deciding is done again without it,
/// until every thing to be taken can be.
fn plan(mine: &Side, theirs: &mut Side, file: &Connection) -> (Vec<Decision>, HashMap<Key, Held>) {
    let mut held: HashMap<Key, Held> = HashMap::new();
    loop {
        let decisions = decide(mine, theirs);
        let mut left: HashSet<Key> = HashSet::new();
        for decision in decisions.iter().filter(|decision| decision.takes()) {
            let key = decision.key();
            if held.contains_key(&key) {
                continue;
            }
            let Some(thing) = read(file, &key, &theirs.rows[&key]) else {
                left.insert(key);
                continue;
            };
            held.insert(key, thing);
        }
        // A thing can be stored only where everything it names is: here
        // already, or taken whole in this same join. Otherwise it waits,
        // with whatever is inside it in its turn.
        let whole: HashSet<Key> =
            decisions.iter().filter(|decision| decision.takes() && !decision.here).map(Decision::key).collect();
        for decision in decisions.iter().filter(|decision| decision.takes()) {
            let key = decision.key();
            let Some(thing) = held.get(&key) else { continue };
            let placed = |named: &Key| mine.holds(named) || (whole.contains(named) && held.contains_key(named));
            if !thing.names(decision).iter().all(placed) {
                left.insert(key);
            }
        }
        if left.is_empty() {
            return (decisions, held);
        }
        for key in &left {
            held.remove(key);
        }
        theirs.left.extend(left);
    }
}

/// What the file holds of a thing, if it is what the file's row says it
/// is: both parts hash to the row's hashes, and it can be stored. `None`
/// for anything else, whatever went wrong in the reading.
fn read(file: &Connection, key: &Key, recorded: &Row) -> Option<Held> {
    let thing = parts::thing(file, key.0, &key.1).ok()??;
    if recorded.says.hash.as_deref() != Some(thing.says.as_str())
        || recorded.sits.hash.as_deref() != Some(thing.sits.as_str())
    {
        return None;
    }
    apply::held(file, key.0, &key.1).ok()?
}

/// Every row of `folder_things` in a database, by kind and id. A row that
/// cannot be read as one is no row: counts that are not counts, a thing
/// that is there with no hash, or a mark with one.
fn rows(connection: &Connection) -> Result<BTreeMap<Key, Row>> {
    let mut statement = connection.prepare(
        "SELECT kind, id, gone, says_counts, says_hash, says_at, sits_counts, sits_hash, sits_at
         FROM folder_things",
    )?;
    let mut found = BTreeMap::new();
    let mut rows = statement.query([])?;
    while let Some(row) = rows.next()? {
        if let Some((key, row)) = row_of(row) {
            found.insert(key, row);
        }
    }
    Ok(found)
}

fn row_of(row: &rusqlite::Row<'_>) -> Option<(Key, Row)> {
    let part = |first: usize| -> Option<Part> {
        let written: String = row.get(first).ok()?;
        Some(Part {
            counts: Counts::parse(&written).ok()?,
            written,
            hash: row.get(first + 1).ok()?,
            at: row.get(first + 2).ok()?,
        })
    };
    let kind = Kind::named(&row.get::<_, String>(0).ok()?)?;
    let id: String = row.get(1).ok()?;
    let gone = match row.get::<_, i64>(2).ok()? {
        0 => false,
        1 => true,
        _ => return None,
    };
    let (says, sits) = (part(3)?, part(6)?);
    (says.hash.is_none() == gone && sits.hash.is_none() == gone).then_some(((kind, id), Row { gone, says, sits }))
}

/// When each thing a database holds was last changed.
fn times(connection: &Connection) -> Result<HashMap<Key, String>> {
    Ok(parts::listed(connection)?.into_iter().map(|(kind, id, changed)| ((kind, id), changed)).collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn part(counts: &str, hash: Option<&str>) -> Part {
        Part {
            counts: Counts::parse(counts).unwrap(),
            written: counts.to_string(),
            hash: hash.map(String::from),
            at: TEN.to_string(),
        }
    }

    /// A thing that is there, with the same counts and hash for each part.
    fn there(counts: &str, hash: &str) -> Row {
        Row { gone: false, says: part(counts, Some(hash)), sits: part(counts, Some(hash)) }
    }

    fn gone(counts: &str) -> Row {
        Row { gone: true, says: part(counts, None), sits: part("{}", None) }
    }

    const TEN: &str = "2026-12-21T10:00:00.000Z";
    const ELEVEN: &str = "2026-12-21T11:00:00.000Z";

    fn side(row: Option<Row>, time: &str) -> Side {
        let key = (Kind::Note, "garden".to_string());
        let times = row.iter().filter(|row| !row.gone).map(|_| (key.clone(), time.to_string())).collect();
        Side { rows: row.into_iter().map(|row| (key.clone(), row)).collect(), times, left: HashSet::new() }
    }

    /// The one decision made about a thing that stands so on each side,
    /// when the file's time of last change is the later.
    fn decided(here: Option<Row>, there: Option<Row>) -> Decision {
        let mut decisions = decide(&side(here, TEN), &side(there, ELEVEN));
        assert_eq!(decisions.len(), 1);
        decisions.remove(0)
    }

    #[test]
    fn what_only_one_side_has_is_kept_or_taken_whole() {
        let kept = decided(Some(there(r#"{"a":1}"#, "h")), None);
        assert_eq!((kept.here, kept.says, kept.sits), (true, Verdict::Keep, Verdict::Keep));

        let taken = decided(None, Some(there(r#"{"a":1}"#, "h")));
        assert_eq!((taken.here, taken.says, taken.sits), (false, Verdict::Take, Verdict::Take));
    }

    #[test]
    fn each_part_of_what_both_have_is_decided_by_its_own_counts() {
        let same = decided(Some(there(r#"{"a":1}"#, "h")), Some(there(r#"{"a":1}"#, "h")));
        assert_eq!((same.says, same.sits), (Verdict::Keep, Verdict::Keep));
        assert!(!same.takes());

        let behind = decided(Some(there(r#"{"a":1}"#, "h")), Some(there(r#"{"a":2}"#, "i")));
        assert_eq!((behind.here, behind.says, behind.sits), (true, Verdict::Take, Verdict::Take));

        let ahead = decided(Some(there(r#"{"a":2,"b":1}"#, "i")), Some(there(r#"{"a":2}"#, "h")));
        assert_eq!((ahead.says, ahead.sits), (Verdict::Keep, Verdict::Keep));

        // Behind in what it says, and ahead in where it sits.
        let mut mine = there(r#"{"a":1}"#, "h");
        mine.sits = part(r#"{"a":1,"b":1}"#, Some("moved"));
        let mut file = there(r#"{"a":2}"#, "i");
        file.sits = part(r#"{"a":1}"#, Some("h"));
        let mixed = decided(Some(mine), Some(file));
        assert_eq!((mixed.says, mixed.sits), (Verdict::Take, Verdict::Keep));
    }

    #[test]
    fn what_is_apart_or_gone_is_named_and_left_untouched() {
        let a = || there(r#"{"a":2}"#, "h");
        let standing = |here: Option<Row>, there: Option<Row>| Standing::of_says(here.as_ref(), there.as_ref());

        assert_eq!(standing(Some(a()), Some(there(r#"{"b":1}"#, "i"))), Standing::Apart);
        assert_eq!(standing(Some(a()), Some(there(r#"{"a":2}"#, "i"))), Standing::Apart, "same counts, another hash");
        assert_eq!(standing(None, Some(gone(r#"{"a":2}"#))), Standing::GoneOnlyThere);
        assert_eq!(standing(Some(gone(r#"{"a":2}"#)), None), Standing::GoneOnlyHere);
        assert_eq!(standing(Some(gone(r#"{"a":2}"#)), Some(gone(r#"{"a":2}"#))), Standing::Same);
        assert_eq!(standing(Some(gone(r#"{"a":2}"#)), Some(gone(r#"{"a":3}"#))), Standing::BothGone);
        assert_eq!(standing(Some(a()), Some(gone(r#"{"a":3}"#))), Standing::GoneAgainstThere);
        assert_eq!(standing(Some(gone(r#"{"a":3}"#)), Some(a())), Standing::GoneAgainstThere);

        // None of them has a rule yet. Nothing is taken, whichever side has
        // seen more.
        for (here, file) in [
            (Some(a()), Some(there(r#"{"b":1}"#, "i"))),
            (None, Some(gone(r#"{"a":2}"#))),
            (Some(gone(r#"{"a":2}"#)), Some(gone(r#"{"a":3}"#))),
            (Some(a()), Some(gone(r#"{"a":3}"#))),
            (Some(gone(r#"{"a":1}"#)), Some(a())),
        ] {
            let decision = decided(here, file);
            assert_eq!((decision.says, decision.sits), (Verdict::Unsettled, Verdict::Unsettled), "{decision:?}");
            assert!(!decision.takes(), "{decision:?}");
        }

        // A part that waits does not hold the other part back.
        let mut moved = a();
        moved.sits = part(r#"{"a":2,"b":1}"#, Some("moved"));
        let mut file = there(r#"{"a":3}"#, "i");
        file.sits = part(r#"{"a":2,"c":1}"#, Some("moved elsewhere"));
        let decision = decided(Some(moved), Some(file));
        assert_eq!((decision.says, decision.sits), (Verdict::Take, Verdict::Unsettled));
    }

    #[test]
    fn a_row_is_beyond_the_files_only_by_what_the_file_has_not_seen() {
        let row = |says: &str, sits: &str| Row { sits: part(sits, Some("h")), ..there(says, "h") };
        let mark = |says: &str| Row { gone: true, says: part(says, None), sits: part(r#"{"a":1}"#, None) };
        let file = row(r#"{"a":2}"#, r#"{"a":1}"#);

        assert!(!file.beyond(&file));
        assert!(!row(r#"{"a":1}"#, r#"{"a":1}"#).beyond(&file), "the file has seen more, and this row nothing else");
        assert!(row(r#"{"a":3}"#, r#"{"a":1}"#).beyond(&file), "ahead in what it says");
        assert!(row(r#"{"a":1}"#, r#"{"a":1,"b":1}"#).beyond(&file), "behind in one part and ahead in the other");
        assert!(row(r#"{"a":1,"b":1}"#, r#"{"a":1}"#).beyond(&file), "apart");
        assert!(mark(r#"{"a":3}"#).beyond(&file), "a delete the file has not seen");
        assert!(!file.beyond(&mark(r#"{"a":3}"#)), "a mark that has seen all of it");
        assert!(!mark(r#"{"a":3}"#).beyond(&mark(r#"{"a":4}"#)));

        // What should never happen counts as a change the file has not
        // seen: the same counts over another hash, or over one mark.
        assert!(there(r#"{"a":2}"#, "i").beyond(&there(r#"{"a":2}"#, "h")));
        assert!(mark(r#"{"a":2}"#).beyond(&file));
        assert!(file.beyond(&mark(r#"{"a":2}"#)));
    }

    #[test]
    fn the_later_time_of_last_change_is_the_one_kept() {
        let row = || Some(there(r#"{"a":1}"#, "h"));
        let later = |ours: &str, file: &str| decide(&side(row(), ours), &side(row(), file)).remove(0).later;

        assert_eq!(later(TEN, ELEVEN).as_deref(), Some(ELEVEN));
        assert_eq!(later(ELEVEN, TEN), None);
        assert_eq!(later(TEN, TEN), None);

        // It is part of neither part, so it is kept whatever is done about
        // them, when both sides hold the thing. A thing only one side holds
        // has one time and no other.
        let apart = decided(Some(there(r#"{"a":1}"#, "h")), Some(there(r#"{"b":1}"#, "i")));
        assert_eq!(apart.later.as_deref(), Some(ELEVEN));
        assert_eq!(decided(None, row()).later, None);
        assert_eq!(decided(Some(there(r#"{"a":1}"#, "h")), Some(gone(r#"{"a":2}"#))).later, None);
    }
}
