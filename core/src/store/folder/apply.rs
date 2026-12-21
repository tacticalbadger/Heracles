//! Storing what a join decided: a thing taken whole, or one part of it,
//! written here as the library file holds it, with what follows from it.
//!
//! What is taken is stored byte for byte. It is never read and written out
//! again, so two versions of the core cannot disagree about whether a thing
//! changed. And what is stored is recorded as stamped, so that taking a
//! thing in is never itself counted as a change.

use super::super::images::referenced_images;
use super::super::{Changes, query_optional};
use super::counts::Counts;
use super::join::{Decision, Key, Row, Side, Verdict};
use super::parts::{self, Kind};
use crate::doc::Document;
use crate::error::{CoreError, Result};
use rusqlite::types::Value;
use rusqlite::{Connection, OptionalExtension, params, params_from_iter};
use std::collections::HashMap;

/// Where a kind of thing is stored: its table, and the columns of each of
/// its two parts. What a note says has more to it than its row: its
/// document, and the rows that make it a PDF, a whiteboard or a mind map.
struct Table {
    name: &'static str,
    says: &'static [&'static str],
    sits: &'static [&'static str],
}

fn table(kind: Kind) -> Table {
    match kind {
        Kind::Note => Table {
            name: "notes",
            says: &["title", "icon", "kind"],
            sits: &["parent_id", "position", "favorited", "archived", "trashed"],
        },
        Kind::Column => Table { name: "task_columns", says: &["todo_list_id", "name"], sits: &["position"] },
        Kind::Task => Table {
            name: "tasks",
            says: &[
                "todo_list_id",
                "title",
                "description",
                "completed",
                "due_date",
                "deadline",
                "priority",
                "labels",
                "reminders",
                "location",
            ],
            sits: &["column_id", "parent_task_id", "position"],
        },
        Kind::Comment => Table { name: "task_comments", says: &["task_id", "body"], sits: &[] },
    }
}

/// A thing as a library file holds it, read whole before anything is
/// stored: each column as the file has it, text as text and a number as a
/// number.
pub(super) struct Held {
    /// The columns of what it says, in the order `table` lists them.
    says: Vec<Value>,
    /// The columns of where it sits, in that order.
    sits: Vec<Value>,
    created_at: String,
    updated_at: String,
    /// What a note has beside its row.
    beside: Option<Beside>,
}

/// What a note says beside its row in `notes`.
struct Beside {
    document: Option<Written>,
    /// The file a PDF shows: its hash and whether its text may be copied,
    /// then the file's own record, its type, size and time.
    shown: Option<Vec<Value>>,
    whiteboard: bool,
    mind_map: bool,
}

/// A document as the file stores it, and what follows from it.
struct Written {
    content: String,
    /// The pictures it uses, each with its record in the file if the file
    /// has one: its type, size and time.
    pictures: Vec<(String, Option<Vec<Value>>)>,
    /// Its text, for the search.
    text: String,
}

impl Held {
    /// The things this one will name once `decision` is carried out: what
    /// it is in. Each must be here for it to be stored.
    pub(super) fn names(&self, decision: &Decision) -> Vec<Key> {
        let named = |kind: Kind, value: &Value| match value {
            Value::Text(id) => Some((kind, id.clone())),
            _ => None,
        };
        let says = decision.says == Verdict::Take;
        let sits = decision.sits == Verdict::Take;
        // By their places in `table`: a note's parent, the list of a column
        // or a task, a task's column and its parent task, a comment's task.
        let names = match decision.kind {
            Kind::Note => vec![sits.then(|| named(Kind::Note, &self.sits[0]))],
            Kind::Column => vec![says.then(|| named(Kind::Note, &self.says[0]))],
            Kind::Task => vec![
                says.then(|| named(Kind::Note, &self.says[0])),
                sits.then(|| named(Kind::Column, &self.sits[0])),
                sits.then(|| named(Kind::Task, &self.sits[1])),
            ],
            Kind::Comment => vec![says.then(|| named(Kind::Task, &self.says[0]))],
        };
        names.into_iter().flatten().flatten().collect()
    }
}

/// Read a thing whole from a library file. `None` if the file does not
/// hold it, or holds a document that cannot be read as one: what follows
/// from a document cannot be worked out, so the thing is left for a file
/// whose document can be read.
pub(super) fn held(file: &Connection, kind: Kind, id: &str) -> Result<Option<Held>> {
    let table = table(kind);
    let parts: Vec<&str> = table.says.iter().chain(table.sits).copied().collect();
    let sql = format!("SELECT created_at, updated_at, {} FROM {} WHERE id = ?1", parts.join(", "), table.name);
    let row = file
        .query_row(&sql, [id], |row| {
            let values: Vec<Value> = (0..parts.len()).map(|part| row.get(part + 2)).collect::<rusqlite::Result<_>>()?;
            Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?, values))
        })
        .optional()?;
    let Some((created_at, updated_at, mut says)) = row else { return Ok(None) };
    let sits = says.split_off(table.says.len());
    let beside = match kind {
        Kind::Note => match beside(file, id)? {
            Some(beside) => Some(beside),
            None => return Ok(None),
        },
        _ => None,
    };
    Ok(Some(Held { says, sits, created_at, updated_at, beside }))
}

/// What a note in a library file says beside its row. `None` if its
/// document cannot be read as one.
fn beside(file: &Connection, id: &str) -> Result<Option<Beside>> {
    let values = |row: &rusqlite::Row<'_>| -> rusqlite::Result<Vec<Value>> {
        (0..row.as_ref().column_count()).map(|column| row.get(column)).collect()
    };
    let content: Option<String> =
        query_optional(file, "SELECT content FROM documents WHERE note_id = ?1", [id], |row| row.get(0))?;
    let document = match content {
        None => None,
        Some(content) => {
            // Read only to work out what follows from it. What is stored is
            // the string, as the file has it.
            let Ok(document) = Document::from_json(&content) else { return Ok(None) };
            let mut used = Vec::new();
            referenced_images(&document.root, &mut used);
            let mut pictures = Vec::new();
            for hash in used {
                let record = query_optional(
                    file,
                    "SELECT mime, byte_count, created_at FROM images WHERE hash = ?1",
                    [&hash],
                    values,
                )?;
                pictures.push((hash, record));
            }
            Some(Written { text: document.plain_text(), content, pictures })
        }
    };
    let shown = query_optional(
        file,
        "SELECT note_files.hash, note_files.copyable, files.mime, files.byte_count, files.created_at
         FROM note_files JOIN files ON files.hash = note_files.hash
         WHERE note_files.note_id = ?1",
        [id],
        values,
    )?;
    let is = |table: &str| -> Result<bool> {
        Ok(file
            .query_row(&format!("SELECT EXISTS (SELECT 1 FROM {table} WHERE note_id = ?1)"), [id], |row| row.get(0))?)
    };
    Ok(Some(Beside { document, shown, whiteboard: is("whiteboards")?, mind_map: is("mind_maps")? }))
}

/// Carry out the decisions: store every part that is taken, as `held` has
/// it, and record it as the file's row does. Returns how many things were
/// stored from the file.
pub(super) fn store(
    tx: &Connection,
    decisions: &[Decision],
    held: &HashMap<Key, Held>,
    mine: &Side,
    theirs: &Side,
    changes: &mut Changes,
) -> Result<u32> {
    let mut taken = 0;
    for decision in decisions {
        let key = decision.key();
        if decision.takes() {
            let revision = thing(tx, decision, &held[&key], changes)?;
            record(tx, decision, &theirs.rows[&key], mine.rows.get(&key), revision)?;
            taken += 1;
        }
        if let Some(later) = &decision.later {
            let sql = format!("UPDATE {} SET updated_at = ?2 WHERE id = ?1", table(decision.kind).name);
            tx.execute(&sql, params![decision.id, later])?;
        }
    }

    // Once everything is in its place: say what changed, and check that
    // what was stored is what the file holds.
    for decision in decisions.iter().filter(|decision| decision.takes() || decision.later.is_some()) {
        announce(tx, decision, changes)?;
    }
    for decision in decisions.iter().filter(|decision| decision.takes()) {
        faithful(tx, decision, &theirs.rows[&decision.key()])?;
    }
    Ok(taken)
}

/// Store what is taken of one thing. Returns the revision its document was
/// stored at, if a document was stored.
fn thing(tx: &Connection, decision: &Decision, held: &Held, changes: &mut Changes) -> Result<Option<i64>> {
    let table = table(decision.kind);
    let says = decision.says == Verdict::Take;
    let sits = decision.sits == Verdict::Take;
    let mut columns: Vec<&str> = Vec::new();
    let mut values: Vec<Value> = vec![Value::Text(decision.id.clone()), Value::Text(held.created_at.clone())];
    if says {
        columns.extend(table.says);
        values.extend(held.says.iter().cloned());
    }
    if sits {
        columns.extend(table.sits);
        values.extend(held.sits.iter().cloned());
    }

    if decision.here {
        // The time it was made is the file's. The time it was last changed
        // is the later of the two, which the decision carries.
        let set: Vec<String> =
            columns.iter().enumerate().map(|(index, column)| format!(", {column} = ?{}", index + 3)).collect();
        let sql = format!("UPDATE {} SET created_at = ?2{} WHERE id = ?1", table.name, set.concat());
        tx.execute(&sql, params_from_iter(values))?;
    } else {
        // A note's key is this database's own, and is given as it is stored.
        values.push(Value::Text(held.updated_at.clone()));
        let places: Vec<String> = (1..=values.len()).map(|place| format!("?{place}")).collect();
        let named: String = columns.iter().map(|column| format!("{column}, ")).collect();
        let sql =
            format!("INSERT INTO {} (id, created_at, {named}updated_at) VALUES ({})", table.name, places.join(", "));
        tx.execute(&sql, params_from_iter(values))?;
    }

    match &held.beside {
        Some(beside) if says => note_says(tx, &decision.id, beside, changes),
        _ => Ok(None),
    }
}

/// Store what a note says beside its row: the rows that make it what it
/// is, and its document.
fn note_says(tx: &Connection, id: &str, beside: &Beside, changes: &mut Changes) -> Result<Option<i64>> {
    match &beside.shown {
        Some(shown) => {
            tx.execute(
                "INSERT OR IGNORE INTO files (hash, mime, byte_count, created_at) VALUES (?1, ?2, ?3, ?4)",
                params![shown[0], shown[2], shown[3], shown[4]],
            )?;
            tx.execute(
                "INSERT INTO note_files (note_id, hash, copyable) VALUES (?1, ?2, ?3)
                 ON CONFLICT(note_id) DO UPDATE SET hash = excluded.hash, copyable = excluded.copyable",
                params![id, shown[0], shown[1]],
            )?;
        }
        None => {
            tx.execute("DELETE FROM note_files WHERE note_id = ?1", [id])?;
        }
    }
    for (table, is) in [("whiteboards", beside.whiteboard), ("mind_maps", beside.mind_map)] {
        let sql = if is {
            format!("INSERT OR IGNORE INTO {table} (note_id) VALUES (?1)")
        } else {
            format!("DELETE FROM {table} WHERE note_id = ?1")
        };
        tx.execute(&sql, [id])?;
    }
    document(tx, id, beside.document.as_ref(), changes)
}

/// Store a note's document as the file has it, unless that is what is
/// stored already. Returns the revision it was stored at.
fn document(tx: &Connection, id: &str, written: Option<&Written>, changes: &mut Changes) -> Result<Option<i64>> {
    let content = written.map(|written| written.content.as_str());
    let stored: Option<(i64, bool)> = query_optional(
        tx,
        "SELECT revision, content IS ?2 FROM documents WHERE note_id = ?1",
        params![id, content],
        |row| Ok((row.get(0)?, row.get(1)?)),
    )?;
    match (written, stored) {
        (None, None) | (Some(_), Some((_, true))) => Ok(None),
        (Some(written), stored) => {
            // This Mac's next revision for the note, never the file's: every
            // window sees it as newer, and the next stamp reads it again.
            let revision = stored.map_or(1, |(revision, _)| revision + 1);
            tx.execute(
                "INSERT INTO documents (note_id, content, revision) VALUES (?1, ?2, ?3)
                 ON CONFLICT(note_id) DO UPDATE SET content = excluded.content, revision = excluded.revision",
                params![id, written.content, revision],
            )?;
            follows(tx, id, &written.pictures, &written.text)?;
            changes.document(id, revision, None);
            Ok(Some(revision))
        }
        (None, Some(_)) => {
            // The file's note has no document stored, so this one has none.
            // A note with none reads as an empty one at revision 0.
            tx.execute("DELETE FROM documents WHERE note_id = ?1", [id])?;
            follows(tx, id, &[], "")?;
            changes.document(id, 0, None);
            Ok(None)
        }
    }
}

/// What follows from a note's document: which pictures it uses, each
/// picture's record if this library has none, and its text in the search
/// index. The index's title is kept by the triggers on `notes`.
fn follows(tx: &Connection, id: &str, pictures: &[(String, Option<Vec<Value>>)], text: &str) -> Result<()> {
    tx.execute("DELETE FROM document_images WHERE note_id = ?1", [id])?;
    for (hash, record) in pictures {
        tx.execute("INSERT INTO document_images (note_id, hash) VALUES (?1, ?2)", params![id, hash])?;
        if let Some(record) = record {
            tx.execute(
                "INSERT OR IGNORE INTO images (hash, mime, byte_count, created_at) VALUES (?1, ?2, ?3, ?4)",
                params![hash, record[0], record[1], record[2]],
            )?;
        }
    }
    tx.execute(
        "UPDATE notes_fts SET body = ?2 WHERE rowid = (SELECT key FROM notes WHERE id = ?1)",
        params![id, text],
    )?;
    Ok(())
}

/// Record what was taken as the file's row has it, so that the next stamp
/// counts nothing: the counts, the hash and the time of each part taken.
/// The last three columns are this working copy's own: the revision the
/// note's document is at, and, when a document was stored, the revision it
/// was stored at and the working copy it came from.
fn record(tx: &Connection, decision: &Decision, theirs: &Row, mine: Option<&Row>, stored: Option<i64>) -> Result<()> {
    let (kind, id) = (decision.kind.as_str(), &decision.id);
    if !decision.here {
        tx.execute(
            "INSERT INTO folder_things (kind, id, gone, says_counts, says_hash, says_at,
                                        sits_counts, sits_hash, sits_at)
             VALUES (?1, ?2, 0, ?3, ?4, ?5, ?6, ?7, ?8)",
            params![
                kind,
                id,
                theirs.says.written,
                theirs.says.hash,
                theirs.says.at,
                theirs.sits.written,
                theirs.sits.hash,
                theirs.sits.at
            ],
        )?;
    } else {
        for (part, taken) in [("says", decision.says), ("sits", decision.sits)] {
            if taken != Verdict::Take {
                continue;
            }
            let theirs = if part == "says" { &theirs.says } else { &theirs.sits };
            let sql = format!(
                "UPDATE folder_things SET {part}_counts = ?3, {part}_hash = ?4, {part}_at = ?5
                 WHERE kind = ?1 AND id = ?2"
            );
            tx.execute(&sql, params![kind, id, theirs.written, theirs.hash, theirs.at])?;
        }
    }

    if decision.kind == Kind::Note {
        tx.execute(
            "UPDATE folder_things SET seen_revision = (SELECT revision FROM documents WHERE note_id = ?1)
             WHERE kind = 'note' AND id = ?1",
            [id],
        )?;
    }
    if let Some(revision) = stored {
        // The working copy whose change this Mac lacked: the smallest, if
        // there are several.
        let nothing = Counts::default();
        let from = theirs.says.counts.beyond(mine.map_or(&nothing, |mine| &mine.says.counts));
        tx.execute(
            "UPDATE folder_things SET taken_revision = ?2, taken_from = ?3 WHERE kind = 'note' AND id = ?1",
            params![id, revision, from],
        )?;
    }
    Ok(())
}

/// Tell the windows of a thing that was stored, or whose time moved: a
/// note by its id, anything else by the list it belongs to.
fn announce(tx: &Connection, decision: &Decision, changes: &mut Changes) -> Result<()> {
    let list = match decision.kind {
        Kind::Note => {
            changes.note(&decision.id);
            return Ok(());
        }
        Kind::Column => "SELECT todo_list_id FROM task_columns WHERE id = ?1",
        Kind::Task => "SELECT todo_list_id FROM tasks WHERE id = ?1",
        Kind::Comment => {
            "SELECT tasks.todo_list_id FROM task_comments
             JOIN tasks ON tasks.id = task_comments.task_id
             WHERE task_comments.id = ?1"
        }
    };
    if let Some(list) = query_optional(tx, list, [&decision.id], |row| row.get::<_, String>(0))? {
        changes.board(&list);
    }
    Ok(())
}

/// Check that what was stored of a thing is what the file holds: read back
/// and hashed as a stamp would, each part taken must hash to the file's
/// row. Anything else would be counted by the next stamp as a change made
/// here, and sent to every Mac as one. The join fails instead.
fn faithful(tx: &Connection, decision: &Decision, theirs: &Row) -> Result<()> {
    let stored = parts::thing(tx, decision.kind, &decision.id)?;
    let agrees = stored.is_some_and(|stored| {
        (decision.says != Verdict::Take || theirs.says.hash.as_deref() == Some(stored.says.as_str()))
            && (decision.sits != Verdict::Take || theirs.sits.hash.as_deref() == Some(stored.sits.as_str()))
    });
    if agrees {
        return Ok(());
    }
    Err(CoreError::Join(format!(
        "what was stored of the {} {} is not what the file holds",
        decision.kind.as_str(),
        decision.id
    )))
}

#[cfg(test)]
mod tests {
    use super::super::join::Part;
    use super::*;
    use crate::model::NewNote;
    use crate::store::Store;

    #[test]
    fn what_was_stored_must_hash_to_the_files_row() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let page = store.create_note(NewNote { title: Some("Garden plan".to_string()), ..NewNote::default() }).unwrap();
        let part = |hash: &str| Part {
            counts: Counts::default(),
            written: "{}".to_string(),
            hash: Some(hash.to_string()),
            at: "2026-12-21T10:00:00.000Z".to_string(),
        };
        let row = |says: &str, sits: &str| Row { gone: false, says: part(says), sits: part(sits) };
        let whole = Decision {
            kind: Kind::Note,
            id: page.id,
            here: true,
            says: Verdict::Take,
            sits: Verdict::Take,
            later: None,
        };
        let says_only = Decision { sits: Verdict::Keep, ..whole.clone() };
        let nowhere = Decision { id: "no such note".to_string(), ..whole.clone() };

        store
            .read(|connection| {
                let stored = parts::thing(connection, Kind::Note, &whole.id)?.expect("the page is there");
                assert!(faithful(connection, &whole, &row(&stored.says, &stored.sits)).is_ok());
                // A part that was not taken is this Mac's own, and is not checked.
                assert!(faithful(connection, &says_only, &row(&stored.says, "another hash")).is_ok());
                for (decision, file) in [
                    (&whole, row("another hash", &stored.sits)),
                    (&whole, row(&stored.says, "another hash")),
                    (&says_only, row("another hash", &stored.sits)),
                    (&nowhere, row(&stored.says, &stored.sits)),
                ] {
                    let refused = faithful(connection, decision, &file);
                    assert!(matches!(refused, Err(CoreError::Join(_))), "{decision:?}: {refused:?}");
                }
                Ok(())
            })
            .unwrap();
    }
}
