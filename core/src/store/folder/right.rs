//! Putting things right after a join. Two Macs can each make a change that
//! is fine alone and wrong together: a page added to a section the other
//! Mac put in the trash, two notes each moved into the other, the last
//! notebooks deleted one on each Mac, two pages given the same place. Once
//! a join has stored and deleted what it decided, what it leaves where it
//! cannot be seen is moved to where it can.
//!
//! The rules read only what every Mac holds alike, and "first" is by
//! position and then by id, so two Macs that put the same thing right put
//! it in the same place. What is put right is this Mac's own change: the
//! join's closing stamp counts it, and it travels in this Mac's next file.
//!
//! Only what is wrong is touched, and the GitHub board is never counted
//! among its siblings here: it is not stamped, and does not travel. It is
//! moved only out of a notebook in the trash, on this Mac alone.

use super::super::notes::{NoteRow, insert_note};
use super::super::{Changes, now, query_ids, query_optional};
use super::apply;
use super::counts::Counts;
use super::identity::{board_id, derived_id, library_id};
use super::join::{Key, Side};
use super::parts::{self, Kind};
use crate::error::Result;
use crate::model::NoteKind;
use rusqlite::{Connection, params};
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

/// The tag of the derived id of the notebook made when none is left.
const TAG: &str = "heracles-notebook";

/// Put right what the join left, in the order the design gives: a library
/// with no notebook out of the trash is given one, a note in the trash's
/// keeping comes out, a loop is broken, the GitHub board comes out of a
/// notebook in the trash, and siblings that share a position are given
/// places of their own. Each note or list touched is announced.
///
/// The notebook comes first, so that what comes out of the trash or out of
/// a loop always has a notebook to go to that is shown.
pub(super) fn put_right(tx: &Connection, changes: &mut Changes, library: &str) -> Result<()> {
    let board = board_id(tx)?;
    let board = board.as_deref();
    if first_notebook(tx)?.is_none() {
        notebook(tx, library, changes)?;
    }
    out_of_the_trash(tx, changes, board)?;
    if notes_in_loops(tx, changes, board)? {
        // A note that hung below a loop of notes in the trash now has a
        // notebook above it, and is brought out as any other.
        out_of_the_trash(tx, changes, board)?;
    }
    tasks_in_loops(tx, changes, board)?;
    board_out_of_the_trash(tx, changes, board)?;
    places_of_their_own(tx, changes, board)
}

/// Before a join deletes, see that a notebook not in the trash stays:
/// there is always one. If what it deletes would leave none, the notebook
/// made when none is left is made first, or brought out of the trash, so
/// that the GitHub board has one to go to; it is the same notebook
/// `put_right` would give the library afterwards. If that notebook is
/// itself among what is to be deleted, it is taken out and stays, as a
/// thing staying against a mark does (`apply::stays`), so that its staying
/// outranks the mark on every Mac.
///
/// Returns what is to be deleted.
pub(super) fn before_deleting(
    tx: &Connection,
    doomed: &BTreeSet<Key>,
    mine: &Side,
    theirs: &Side,
    copy: &str,
    now: &str,
    changes: &mut Changes,
) -> Result<BTreeSet<Key>> {
    let mut doomed = doomed.clone();
    let notebooks = query_ids(tx, "SELECT id FROM notes WHERE kind = 'notebook' AND trashed = 0", [])?;
    if notebooks.into_iter().any(|id| !doomed.contains(&(Kind::Note, id))) {
        return Ok(doomed);
    }
    let library = library_id(tx)?.unwrap_or_default();
    let key = (Kind::Note, notebook_id(&library));
    if doomed.remove(&key) {
        apply::stays(tx, &key, mine, theirs, copy, now)?;
        changes.note(&key.1);
    }
    notebook(tx, &library, changes)?;
    Ok(doomed)
}

/// The id of the notebook made when none is left, the same on every Mac of
/// the library.
fn notebook_id(library: &str) -> String {
    derived_id(TAG, library, "")
}

/// Give the library the notebook made when none is left, and return its
/// id. It is made, titled `Notebook`, first at the top; if its id is marked
/// gone here, the closing stamp finds it there again and clears the mark.
/// If it is there already and in the trash, it alone is brought out: what
/// was put in the trash with it stays there, and is shown there.
fn notebook(tx: &Connection, library: &str, changes: &mut Changes) -> Result<String> {
    let id = notebook_id(library);
    let trashed: Option<bool> = query_optional(tx, "SELECT trashed FROM notes WHERE id = ?1", [&id], |row| row.get(0))?;
    match trashed {
        Some(false) => return Ok(id),
        Some(true) => {
            tx.execute("UPDATE notes SET trashed = 0, archived = 0 WHERE id = ?1", [&id])?;
        }
        None => insert_note(
            tx,
            NoteRow {
                id: &id,
                kind: NoteKind::Notebook,
                parent_id: None,
                title: "Notebook",
                icon: None,
                position: 0,
                now: &now(),
            },
        )?,
    }
    changes.note(&id);
    Ok(id)
}

/// The first notebook not in the trash: by position, then id.
fn first_notebook(tx: &Connection) -> Result<Option<String>> {
    let sql = "SELECT id FROM notes WHERE kind = 'notebook' AND trashed = 0 ORDER BY position, id LIMIT 1";
    query_optional(tx, sql, [], |row| row.get(0))
}

/// The position after the last of `parent`'s notes, the GitHub board not
/// counted.
fn end_of(tx: &Connection, parent: &str, board: Option<&str>) -> Result<i64> {
    let sql = "SELECT COALESCE(MAX(position) + 1, 0) FROM notes WHERE parent_id = ?1 AND id IS NOT ?2";
    Ok(tx.query_row(sql, params![parent, board], |row| row.get(0))?)
}

/// Put a note at the end of `home`'s notes, and announce it.
fn move_note(tx: &Connection, changes: &mut Changes, id: &str, home: &str, board: Option<&str>) -> Result<()> {
    let position = end_of(tx, home, board)?;
    tx.execute("UPDATE notes SET parent_id = ?2, position = ?3 WHERE id = ?1", params![id, home, position])?;
    changes.note(id);
    Ok(())
}

/// A note not in the trash whose parent is (a page added on one Mac to a
/// section trashed on the other) is moved up to the nearest note above it
/// that is not, or else to the first notebook that is not, as bringing a
/// note back from the trash does. There is always such a notebook: it is
/// made first if there is none.
fn out_of_the_trash(tx: &Connection, changes: &mut Changes, board: Option<&str>) -> Result<()> {
    let hidden = query_ids(
        tx,
        "SELECT child.id FROM notes child JOIN notes parent ON parent.id = child.parent_id
         WHERE child.trashed = 0 AND parent.trashed = 1 AND child.id IS NOT ?1
         ORDER BY child.position, child.id",
        [board],
    )?;
    for id in hidden {
        let mut seen = HashSet::from([id.clone()]);
        let mut above = parent_of(tx, &id)?;
        let mut home = None;
        // Up through the trash; a chain that goes round ends the search.
        while let Some(at) = above.take()
            && seen.insert(at.clone())
        {
            let (parent, trashed): (Option<String>, bool) =
                tx.query_row("SELECT parent_id, trashed FROM notes WHERE id = ?1", [&at], |row| {
                    Ok((row.get(0)?, row.get(1)?))
                })?;
            if !trashed {
                home = Some(at);
                break;
            }
            above = parent;
        }
        if home.is_none() {
            home = first_notebook(tx)?;
        }
        if let Some(home) = home {
            move_note(tx, changes, &id, &home, board)?;
        }
    }
    Ok(())
}

fn parent_of(tx: &Connection, id: &str) -> Result<Option<String>> {
    Ok(tx.query_row("SELECT parent_id FROM notes WHERE id = ?1", [id], |row| row.get(0))?)
}

/// A note that cannot be reached from a notebook, because it is in a loop
/// of notes each inside the next (two Macs each moved one of a pair into
/// the other), is moved to the end of the first notebook not in the trash.
/// Each note in the loop is moved; what hangs below the loop stays inside
/// what it is in. True if any note was moved.
fn notes_in_loops(tx: &Connection, changes: &mut Changes, board: Option<&str>) -> Result<bool> {
    let parents = parents(tx, "SELECT id, parent_id FROM notes WHERE id IS NOT ?1", board)?;
    let looped = in_loops(&parents);
    // There is always a notebook not in the trash: it was made first.
    let Some(home) = first_notebook(tx)?.filter(|_| !looped.is_empty()) else { return Ok(false) };
    let order = in_order(tx, "notes", &looped)?;
    for id in order {
        move_note(tx, changes, &id, &home, board)?;
    }
    Ok(true)
}

/// A task that cannot be reached from a column, because it is in a loop of
/// subtasks each under the next, becomes a card at the end of its list's
/// first column. Each task in the loop is moved; its own subtasks stay
/// under it. A list with no column has nowhere to put it, and it is left.
fn tasks_in_loops(tx: &Connection, changes: &mut Changes, board: Option<&str>) -> Result<()> {
    // A card is reached by its column, and is where a chain ends.
    let sql = "SELECT id, iif(column_id IS NULL, parent_task_id, NULL) FROM tasks WHERE todo_list_id IS NOT ?1";
    let looped = in_loops(&parents(tx, sql, board)?);
    for id in in_order(tx, "tasks", &looped)? {
        let list: String = tx.query_row("SELECT todo_list_id FROM tasks WHERE id = ?1", [&id], |row| row.get(0))?;
        let sql = "SELECT id FROM task_columns WHERE todo_list_id = ?1 ORDER BY position, id LIMIT 1";
        let Some(column) = query_optional::<String>(tx, sql, [&list], |row| row.get(0))? else { continue };
        tx.execute(
            "UPDATE tasks SET parent_task_id = NULL, column_id = ?2,
                 position = (SELECT COALESCE(MAX(position) + 1, 0) FROM tasks WHERE column_id = ?2)
             WHERE id = ?1",
            params![id, column],
        )?;
        changes.board(&list);
    }
    Ok(())
}

/// The GitHub board, not in the trash itself, in a notebook that is (one
/// trashed on another Mac), or in none, is moved to the end of the first
/// notebook not in the trash, so that it is shown, and is not emptied with
/// the trash. It is not stamped and does not travel: the move is this
/// Mac's alone.
fn board_out_of_the_trash(tx: &Connection, changes: &mut Changes, board: Option<&str>) -> Result<()> {
    let Some(board) = board else { return Ok(()) };
    let sql = "SELECT board.trashed, parent.trashed FROM notes board LEFT JOIN notes parent ON parent.id = board.parent_id
               WHERE board.id = ?1";
    let found: Option<(bool, Option<bool>)> = query_optional(tx, sql, [board], |row| Ok((row.get(0)?, row.get(1)?)))?;
    let Some((false, None | Some(true))) = found else { return Ok(()) };
    if let Some(home) = first_notebook(tx)? {
        move_note(tx, changes, board, &home, Some(board))?;
    }
    Ok(())
}

/// Each thing `sql` finds, by its id, and what it is inside, if anything.
fn parents(tx: &Connection, sql: &str, board: Option<&str>) -> Result<BTreeMap<String, Option<String>>> {
    let mut statement = tx.prepare(sql)?;
    let rows = statement.query_map([board], |row| Ok((row.get(0)?, row.get(1)?)))?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

/// The things that are in a loop: following what each is inside comes back
/// to it. What is inside a thing that is not listed is where a chain ends.
fn in_loops(parents: &BTreeMap<String, Option<String>>) -> BTreeSet<String> {
    #[derive(Clone, Copy, PartialEq)]
    enum Seen {
        OnThisChain,
        Done,
    }
    let mut seen: HashMap<&str, Seen> = HashMap::new();
    let mut looped = BTreeSet::new();
    for start in parents.keys() {
        let mut chain: Vec<&str> = Vec::new();
        let mut at = Some(start.as_str());
        while let Some(id) = at {
            match seen.get(id) {
                Some(Seen::Done) => break,
                Some(Seen::OnThisChain) => {
                    let from = chain.iter().position(|link| *link == id).unwrap_or(0);
                    looped.extend(chain[from..].iter().map(|link| link.to_string()));
                    break;
                }
                None => {}
            }
            let Some(parent) = parents.get(id) else { break };
            seen.insert(id, Seen::OnThisChain);
            chain.push(id);
            at = parent.as_deref();
        }
        for link in chain {
            seen.insert(link, Seen::Done);
        }
    }
    looped
}

/// The ids among `ids` of rows of `table`, first first: by position, then
/// id.
fn in_order(tx: &Connection, table: &str, ids: &BTreeSet<String>) -> Result<Vec<String>> {
    let mut positioned = Vec::with_capacity(ids.len());
    for id in ids {
        let sql = format!("SELECT position FROM {table} WHERE id = ?1");
        let position: i64 = tx.query_row(&sql, [id], |row| row.get(0))?;
        positioned.push((position, id.clone()));
    }
    positioned.sort();
    Ok(positioned.into_iter().map(|(_, id)| id).collect())
}

/// Siblings left sharing a position are given positions of their own,
/// `0…n-1` in order of position, then name or title, then id: notes by
/// their parent, columns by their list, tasks by their column or their
/// parent task. A group in which no two share a position is left as it is,
/// gaps and all, and so is the GitHub board and all that is in it.
fn places_of_their_own(tx: &Connection, changes: &mut Changes, board: Option<&str>) -> Result<()> {
    // Each query gives a thing's group, its id, its position, and what is
    // announced when it moves: a note itself, or a column's or task's list.
    let siblings = [
        (
            "SELECT parent_id, id, position, id FROM notes WHERE id IS NOT ?1
             ORDER BY position, title COLLATE NOCASE, id",
            "UPDATE notes SET position = ?2 WHERE id = ?1",
            Kind::Note,
        ),
        (
            "SELECT todo_list_id, id, position, todo_list_id FROM task_columns WHERE todo_list_id IS NOT ?1
             ORDER BY position, name COLLATE NOCASE, id",
            "UPDATE task_columns SET position = ?2 WHERE id = ?1",
            Kind::Column,
        ),
        (
            "SELECT coalesce('task ' || parent_task_id, 'column ' || column_id), id, position, todo_list_id
             FROM tasks WHERE todo_list_id IS NOT ?1
             ORDER BY position, title COLLATE NOCASE, id",
            "UPDATE tasks SET position = ?2 WHERE id = ?1",
            Kind::Task,
        ),
    ];
    for (select, update, kind) in siblings {
        // Rows come in the order wanted, so each group keeps it.
        let mut groups: BTreeMap<Option<String>, Vec<(String, i64, String)>> = BTreeMap::new();
        let mut statement = tx.prepare(select)?;
        let mut rows = statement.query([board])?;
        while let Some(row) = rows.next()? {
            groups.entry(row.get(0)?).or_default().push((row.get(1)?, row.get(2)?, row.get(3)?));
        }
        for siblings in groups.values() {
            let mut positions = HashSet::new();
            if siblings.iter().all(|(_, position, _)| positions.insert(*position)) {
                continue;
            }
            for (position, (id, old, announced)) in siblings.iter().enumerate() {
                let position = position as i64;
                if *old == position {
                    continue;
                }
                tx.execute(update, params![id, position])?;
                keep_fixed(tx, kind, id)?;
                match kind {
                    Kind::Note => changes.note(announced),
                    _ => changes.board(announced),
                }
            }
        }
    }
    Ok(())
}

/// A kept-twice copy nobody has moved by hand (its counts for where it
/// sits are still exactly the fixed ones) is recorded at the place of its
/// own it was just given, with the same counts and the same time. The
/// closing stamp then counts nothing for it, so every Mac that makes the
/// copy, or takes it, holds it with the fixed counts it was made with, and
/// a mark against it from a Mac that deleted it still holds.
fn keep_fixed(tx: &Connection, kind: Kind, id: &str) -> Result<()> {
    let sql = "SELECT sits_counts FROM folder_things WHERE kind = ?1 AND id = ?2 AND gone = 0";
    let counts: Option<String> = query_optional(tx, sql, params![kind.as_str(), id], |row| row.get(0))?;
    if counts != Some(Counts::kept().to_json()) {
        return Ok(());
    }
    if let Some(thing) = parts::thing(tx, kind, id)? {
        tx.execute(
            "UPDATE folder_things SET sits_hash = ?3 WHERE kind = ?1 AND id = ?2",
            params![kind.as_str(), id, thing.sits],
        )?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parents(links: &[(&str, Option<&str>)]) -> BTreeMap<String, Option<String>> {
        links.iter().map(|(id, parent)| (id.to_string(), parent.map(String::from))).collect()
    }

    fn ids(found: &BTreeSet<String>) -> Vec<&str> {
        found.iter().map(String::as_str).collect()
    }

    #[test]
    fn only_what_goes_round_is_in_a_loop() {
        let found = in_loops(&parents(&[
            ("notebook", None),
            ("shed", Some("notebook")),
            ("x", Some("y")),
            ("y", Some("x")),
            ("below", Some("x")),
            ("further", Some("below")),
            ("self", Some("self")),
            ("outside", Some("unlisted")),
        ]));
        assert_eq!(ids(&found), ["self", "x", "y"]);
    }

    #[test]
    fn a_long_loop_is_found_whichever_thing_is_read_first() {
        let found = in_loops(&parents(&[("a", Some("c")), ("b", Some("a")), ("c", Some("b")), ("d", Some("c"))]));
        assert_eq!(ids(&found), ["a", "b", "c"]);
        assert!(in_loops(&parents(&[("a", None), ("b", Some("a"))])).is_empty());
    }
}
