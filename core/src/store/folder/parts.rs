//! The four kinds of thing a library holds, and their two parts: what a
//! thing says and where it sits, each as a hash, and what it is inside.
//!
//! The hash is part of the library file's format. Two Macs must work out
//! the same hash from the same rows, so the fields and their order here
//! are never changed.

use super::super::notes::NOTE_KIND;
use super::identity::board_id;
use crate::error::Result;
use rusqlite::types::ValueRef;
use rusqlite::{Connection, Row};
use sha2::{Digest, Sha256};

/// A kind of thing. A library stores it as `note`, `column`, `task` or
/// `comment`.
#[doc(hidden)]
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord)]
pub enum Kind {
    Note,
    Column,
    Task,
    Comment,
}

impl Kind {
    /// The kind as a library stores it.
    pub fn as_str(self) -> &'static str {
        match self {
            Kind::Note => "note",
            Kind::Column => "column",
            Kind::Task => "task",
            Kind::Comment => "comment",
        }
    }
}

/// A thing as a database holds it, read from the working database or from
/// a copy of a library file.
#[doc(hidden)]
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Thing {
    pub kind: Kind,
    pub id: String,
    /// The hash of what it says.
    pub says: String,
    /// The hash of where it sits. Empty for a comment, which sits nowhere
    /// of its own.
    pub sits: String,
    /// What it is inside: what, deleted, would take it too. `None` for a
    /// notebook.
    pub inside: Option<(Kind, String)>,
}

/// Every thing that travels in the database `connection` holds. The GitHub
/// board, its columns, their tasks and those tasks' comments are left out.
///
/// It uses the connection alone, so it reads a copy of another Mac's
/// library file as it reads the working database.
#[doc(hidden)]
pub fn things(connection: &Connection) -> Result<Vec<Thing>> {
    let board = board_id(connection)?;
    let mut things = notes(connection, board.as_deref())?;
    things.extend(columns(connection, board.as_deref())?);
    things.extend(tasks(connection, board.as_deref())?);
    things.extend(comments(connection, board.as_deref())?);
    Ok(things)
}

/// The hash of a part: SHA-256, in lowercase hex, over each field in turn.
/// A field is its name, 0x1F, then `N` for NULL or `V`, the value's length
/// in bytes in decimal, 0x1F and the value; then 0x1E.
#[doc(hidden)]
pub fn hash(fields: &[(&str, Option<&str>)]) -> String {
    let mut hasher = Sha256::new();
    for (name, value) in fields {
        hasher.update(name.as_bytes());
        hasher.update([0x1F]);
        match value {
            None => hasher.update(b"N"),
            Some(value) => {
                hasher.update(format!("V{}", value.len()).as_bytes());
                hasher.update([0x1F]);
                hasher.update(value.as_bytes());
            }
        }
        hasher.update([0x1E]);
    }
    hasher.finalize().iter().map(|byte| format!("{byte:02x}")).collect()
}

fn notes(connection: &Connection, board: Option<&str>) -> Result<Vec<Thing>> {
    // A note with no stored document hashes its document as NULL.
    let sql = format!(
        "SELECT notes.id, notes.title, notes.icon, {NOTE_KIND}, note_files.hash, note_files.copyable,
                documents.content,
                notes.parent_id, notes.position, notes.favorited, notes.archived, notes.trashed
         FROM notes
         LEFT JOIN note_files ON note_files.note_id = notes.id
         LEFT JOIN documents ON documents.note_id = notes.id
         WHERE notes.id IS NOT ?1
         ORDER BY notes.id"
    );
    read(connection, &sql, board, |row| {
        let parent = field(row, 7)?;
        Ok(Thing {
            kind: Kind::Note,
            id: row.get(0)?,
            says: hash(&[
                ("title", field(row, 1)?.as_deref()),
                ("icon", field(row, 2)?.as_deref()),
                ("kind", field(row, 3)?.as_deref()),
                ("file", field(row, 4)?.as_deref()),
                ("copyable", field(row, 5)?.as_deref()),
                ("document", field(row, 6)?.as_deref()),
            ]),
            sits: hash(&[
                ("parent", parent.as_deref()),
                ("position", field(row, 8)?.as_deref()),
                ("favorited", field(row, 9)?.as_deref()),
                ("archived", field(row, 10)?.as_deref()),
                ("trashed", field(row, 11)?.as_deref()),
            ]),
            inside: parent.map(|parent| (Kind::Note, parent)),
        })
    })
}

fn columns(connection: &Connection, board: Option<&str>) -> Result<Vec<Thing>> {
    let sql = "SELECT id, todo_list_id, name, position FROM task_columns
               WHERE todo_list_id IS NOT ?1
               ORDER BY id";
    read(connection, sql, board, |row| {
        let list: String = row.get(1)?;
        Ok(Thing {
            kind: Kind::Column,
            id: row.get(0)?,
            says: hash(&[("list", Some(&list)), ("name", field(row, 2)?.as_deref())]),
            sits: hash(&[("position", field(row, 3)?.as_deref())]),
            inside: Some((Kind::Note, list)),
        })
    })
}

fn tasks(connection: &Connection, board: Option<&str>) -> Result<Vec<Thing>> {
    let sql = "SELECT id, todo_list_id, title, description, completed, due_date, deadline, priority,
                      labels, reminders, location,
                      column_id, parent_task_id, position
               FROM tasks
               WHERE todo_list_id IS NOT ?1
               ORDER BY id";
    read(connection, sql, board, |row| {
        let column = field(row, 11)?;
        let parent = field(row, 12)?;
        let inside = match (&parent, &column) {
            (Some(parent), _) => Some((Kind::Task, parent.clone())),
            (None, Some(column)) => Some((Kind::Column, column.clone())),
            (None, None) => None,
        };
        Ok(Thing {
            kind: Kind::Task,
            id: row.get(0)?,
            says: hash(&[
                ("list", field(row, 1)?.as_deref()),
                ("title", field(row, 2)?.as_deref()),
                ("description", field(row, 3)?.as_deref()),
                ("completed", field(row, 4)?.as_deref()),
                ("due_date", field(row, 5)?.as_deref()),
                ("deadline", field(row, 6)?.as_deref()),
                ("priority", field(row, 7)?.as_deref()),
                ("labels", field(row, 8)?.as_deref()),
                ("reminders", field(row, 9)?.as_deref()),
                ("location", field(row, 10)?.as_deref()),
            ]),
            sits: hash(&[
                ("column", column.as_deref()),
                ("parent", parent.as_deref()),
                ("position", field(row, 13)?.as_deref()),
            ]),
            inside,
        })
    })
}

fn comments(connection: &Connection, board: Option<&str>) -> Result<Vec<Thing>> {
    let sql = "SELECT task_comments.id, task_comments.task_id, task_comments.body
               FROM task_comments
               JOIN tasks ON tasks.id = task_comments.task_id
               WHERE tasks.todo_list_id IS NOT ?1
               ORDER BY task_comments.id";
    read(connection, sql, board, |row| {
        let task: String = row.get(1)?;
        Ok(Thing {
            kind: Kind::Comment,
            id: row.get(0)?,
            says: hash(&[("task", Some(&task)), ("body", field(row, 2)?.as_deref())]),
            sits: String::new(),
            inside: Some((Kind::Task, task)),
        })
    })
}

/// Run `sql`, whose one parameter is the GitHub board's id, and make a
/// thing of each row.
fn read(
    connection: &Connection,
    sql: &str,
    board: Option<&str>,
    thing: impl FnMut(&Row<'_>) -> rusqlite::Result<Thing>,
) -> Result<Vec<Thing>> {
    let mut statement = connection.prepare(sql)?;
    let things = statement.query_map([board], thing)?.collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(things)
}

/// A column's value as a field of a hash: NULL as `None`, an integer as its
/// decimal text, text as it is. A real number or a blob is no value a
/// thing holds, and is refused rather than hashed one way on one Mac and
/// another way on the next.
fn field(row: &Row<'_>, index: usize) -> rusqlite::Result<Option<String>> {
    match row.get_ref(index)? {
        ValueRef::Null => Ok(None),
        ValueRef::Integer(number) => Ok(Some(number.to_string())),
        ValueRef::Text(_) => row.get(index).map(Some),
        other => Err(rusqlite::Error::InvalidColumnType(
            index,
            row.as_ref().column_name(index)?.to_string(),
            other.data_type(),
        )),
    }
}
