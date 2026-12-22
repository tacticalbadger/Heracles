# A library folder

The person chooses a folder, in OneDrive, in iCloud Drive or anywhere else
on the Mac, and Heracles keeps the library there. A second Mac pointed at
the same folder shows the same notes. There is no sign-in to any service
and no export step: the service's own Mac app carries the folder, as it
carries everything else in it.

Agreed with the owner on 2026-12-21, in outline. This document is that
outline made exact. It was then read by two others, one asking what a
builder would have to guess and one trying to lose a note on paper. What
they found is built in, and listed in
[Found by a second reading](#found-by-a-second-reading).

## Why

The owner's things live in OneDrive and iCloud Drive. Notes that sit there
too are backed up with everything else and reach the other MacBook without
anything being done. Today the library has one fixed home, in the Mac's
Library folder, and nothing in the app can change it.

## Goals

- One choice, made once: **File ▸ Library Location…**, a folder.
- The folder holds the whole library, current to within a few seconds of
  the last thing typed.
- Two Macs on one folder show the same notes, and changes made on one
  appear on the other while it is running.
- Nothing typed is lost, and nothing is silently replaced by something
  older, whatever order the service delivers files in, and when both Macs
  changed things while apart.
- The app never waits on the folder: it opens, types and quits at the
  speed it does today, online or off.
- An ordinary local folder works the same way as a cloud one.

## Not goals

- Signing in to OneDrive, Google Drive, Box, Dropbox or iCloud from inside
  Heracles.
- Sharing a library with another person, or two people typing in one note.
- Joining two versions of one note's text into one. Two versions are kept
  as two notes.
- A history of old versions to go back to.
- Encrypting the library file.
- Carrying the GitHub board, window layouts or the app's preferences
  between Macs.
- More than one library on a Mac, or switching between libraries.
- An iPhone or iPad app. The Windows app is a later step (see
  [Other machines](#other-machines-and-older-versions)).

## What would make this a failure even if it works

- A note that vanishes, or that comes back as an older version, with
  nothing said.
- Something deleted that nobody deleted.
- A library the service damaged because Heracles wrote into the folder
  while the service was copying.
- A launch, a keystroke or a quit that waits for the folder.
- The person having to know which Mac "has" the library, or to remember
  to quit on one before opening the other.
- A cloud folder that fills with copies and leftovers.
- A dialog about the folder that appears while the person is working.

## Approaches

**1. Put the database itself in the folder.** The least to build: the
fixed home becomes a setting. Not taken. The database is written many
times a minute, with a log file beside it, and a service copies files one
at a time, when it chooses. Another Mac can receive half a change. With
the app open on two Macs, or left open on one with the lid shut, each
overwrites the other's file. This is the known way to damage a database.

**2. A working copy on each Mac, whole files in the folder, and a joining
of the two, thing by thing. Taken.** Heracles does its moment-to-moment
writing in a private working copy, as today. The folder holds one library
file that is only ever replaced whole, and one file for each picture and
each PDF. When the folder's file changes, the Mac takes in what it lacks.
Costs: a second copy of the database on each Mac, and a joining rule that
has to be right.

**3. Every note its own file in the folder.** What the service does to one
file then touches one note, and both Macs can write at once. Not taken:
the whole library's storage would be remade around files, with the
database reduced to an index, for every kind of note. It is also not the
one library file the owner was shown.

**4. As 2, with a library file for each Mac.** No two Macs would ever
write the same file, so a service could never make a conflict copy. Not
taken: the folder would hold several whole libraries, and the owner was
shown one. What approach 2 does about conflict copies is below.

## What the person sees

### Choosing

**File ▸ Library Location…** opens a sheet. It says where the library is
kept, and has **Choose Folder…**. With a folder chosen it also shows the
state (below), **Show in Finder**, and **Stop Using This Folder**.

What happens on choosing depends on what the folder holds. A library has
**never been used** when it holds one notebook named "Notebook", with
nothing typed in it, and nothing else (the GitHub board aside).

| The folder | What Heracles does |
|---|---|
| Empty, or new | Uses it. The library is written into it. |
| Holds this same library | Uses it, and takes in what it lacks. No question. |
| Holds another library, and this Mac's has never been used | Uses the folder's library. No question. |
| Holds another library that has never been used, and this Mac has notes | Writes this Mac's library over it. No question. |
| Holds another library, and both have notes | Asks: **Add This Mac's Notes to It** (the default: both sets of notes, in one library, nothing lost), **Use That Library** (this Mac's notes are set aside in a file that is kept, and the folder's library takes their place), or **Cancel**. |
| Holds other things and no library | Makes a folder named `Heracles` inside it and uses that, and says so. If a `Heracles` folder is already there, this table is applied to it. If that one too holds other things and no library, nothing is changed and the sheet asks for an empty folder. |

The same table is applied whenever the folder's library turns out to be
another one, which is what happens if two Macs are pointed at an empty
folder before either has seen the other's file. Until a question is
answered, this Mac writes nothing to the folder and takes nothing in.

**Stop Using This Folder** leaves the folder and everything in it as it
is. This Mac carries on with its working copy alone.

The choice belongs to the Mac, not to the library: it is kept in the
app's preferences, as a bookmark that follows the folder if it is renamed
or moved, with the path beside it. A bookmark that leads into the Trash is
not followed.

### Day to day

Nothing. Notes typed on one Mac are in the folder a few seconds after the
typing stops, and appear on the other Mac when the service has delivered
them, in whatever is open there, the way a change made in a second window
appears today.

The sheet always shows one line of state:

| State | Line |
|---|---|
| In step | "Up to date. Last saved to the folder at 10:42." |
| Working | "Saving to the folder…" or "Taking in changes…" |
| The folder cannot be reached | "The folder can't be reached. Your notes are safe on this Mac and will be saved to the folder when it is back." |
| The folder's library was written by a newer Heracles | "The folder's library was written by a newer version of Heracles. Update Heracles on this Mac to carry on sharing it." |
| The folder holds a different library | The question from the table above. |
| The folder's library file cannot be read | "The library file in the folder couldn't be read. It has been set aside, and this Mac's library saved in its place." |
| The folder's library could not be joined | "The folder's library couldn't be taken in. Nothing was changed on this Mac or in the folder." |

All but the first two also show as one quiet line at the foot of the
sidebar, where "Importing…" shows today, and a click on it opens the
sheet. Nothing about the folder is ever shown as an alert or a sheet the
person did not ask for.

### Something changed on both Macs

If the same page, whiteboard or mind map was changed on both Macs before
either saw the other's change, both versions are kept. The note keeps the
later version. The earlier one becomes a note beside it, titled with the
Mac it came from: "Garden plan (from Study MacBook)". The person reads
both and deletes one. The same is done for one task whose title or notes
were changed on both.

Everything else is settled without a copy, the later change winning: a
title or an icon changed on both, a note or a task moved to two places, a
task ticked on one Mac and given a date on the other. Ticking different
tasks of one list on two Macs is not a clash at all.

### Something deleted on one Mac

A delete is carried to the other Mac only if the Mac that deleted had
seen everything the other has done to that thing: its text, its title,
where it sits, whether it is in the trash. Otherwise it stays. And
something deleted comes back if the other Mac had put or changed
something inside it: a section deleted here, with a page in it that was
edited there, comes back holding that page.

### When the folder cannot be reached

Offline with the folder's files not on the disk, signed out of the
service, a drive unplugged: Heracles works from its working copy and says
so in the sheet and at the foot of the sidebar. It tries again every
minute and catches up by itself.

## In the folder

```
<the folder>/
    library.heracles      the library: notes, boards, and what joins two Macs
    images/ab/abcdef…     pictures, one file each, named by their content
    files/ab/abcdef…      PDFs, one file each, named by their content
```

- `library.heracles` is a whole Heracles database in one file, with no
  log beside it. It is never written in place. A new one is made
  somewhere private and moved over the old one in a single step, so
  whoever reads it, the service included, reads a whole file.
- A picture or a PDF is written the same way, once, and never changed:
  its name is the hash of its bytes, as in the working copy.
- Heracles never opens a database inside the folder. To read the library
  file it copies it out to a private place and reads the copy. Nothing
  SQLite makes beside a database it has open ever appears in the folder.
- Nothing here depends on what a service does with half-written or
  oddly named files. A temporary file is made outside the folder when
  the folder is on the same disk as the working copy. Otherwise it is
  made in the folder under a name that begins with a dot and carries the
  working copy's id, and is renamed. A round removes its own working
  copy's leftovers of that kind once they are an hour old.

## The working copy

The library in `~/Library/Application Support/Heracles/` stays exactly
what it is today: the database, its log, `images/` and `files/`. Every
window reads and writes it as now. It is complete by itself, pictures and
PDFs included, so the app shows everything with the folder out of reach.

Where the working copy and the folder are on one disk, a picture or PDF
copied between them takes no extra room (the Mac's file system shares the
bytes).

## How two Macs agree

The joining is done by the core, from what the library file itself
records about each thing in it.

### What is joined

Four kinds of thing, each by its id. Each has up to two parts, joined
separately.

| Thing | What it says | Where it sits |
|---|---|---|
| A note | title, icon, kind (and for a PDF which file, and whether its text may be copied), document | parent, position, favourite, archived, in the trash |
| A to-do list's column | name | position |
| A task or subtask | title, notes, done, due date, deadline, priority, labels, reminders, location | column or parent task, position |
| A task's comment | body | (none) |

A to-do list is a note. Its own "what it says" is its title and icon: its
columns, tasks and comments are things of their own, so two Macs can each
change different tasks of one list.

A thing is **inside** another when deleting the other would take it too: a
note inside its parent, a column inside its list, a task inside its
column or its parent task, a comment inside its task.

Times of creation and of last change travel with a thing, the later of
the two last-change times being kept. They are not part of either part.

### Counts

Each working copy has an id of its own (below). For each part of each
thing the library keeps:

- **a count per working copy:** how many times that copy has changed the
  part;
- **a hash** of the part as it was when last counted;
- **the time** it was last counted as changed, by the clock of the Mac
  that counted it.

Comparing two sets of counts says one of four things: the same; this one
is ahead (it has everything the other has, and more); the other is ahead;
or they are **apart** (each has a change the other has not seen). No
clock is read to decide this. Counts that are the same while the hashes
differ, or while one side is gone and the other is not, should never
happen, and are treated as apart.

A thing deleted for good leaves its counts behind with a mark that it is
**gone**, and its "what it says" count for the working copy that deleted
it goes up by one. The mark is what tells another Mac the thing was
deleted, and not merely missing. Marks are kept for good. They are a line
each.

### Noticing changes

Before anything is taken in or written out, the core **stamps**: it looks
at every thing, and where a part's hash is not the one recorded, that
part's count for this working copy goes up by one and its time is set. A
thing with no counts yet is given them. Counts whose thing is no longer
there are marked gone.

Changes are found by comparing what is stored, not by trusting each place
in the code that writes to say so. A way of changing a note added later
cannot be forgotten.

The first time a library is stamped, siblings that share a position are
first given positions of their own, in the order they are shown today.

### Taking in the folder's library

For each thing in either library, the part "what it says":

| This Mac | The folder | What is done |
|---|---|---|
| has it | has never heard of it | Kept. This Mac is ahead. |
| has never heard of it | has it | Taken whole, with where it sits. |
| has never heard of it | gone | The mark is recorded. |
| gone | has never heard of it | Stays gone. This Mac is ahead. |
| same | same | Nothing. |
| behind, both there | ahead | The folder's version is taken. |
| ahead, both there | behind | Kept. This Mac is ahead. |
| apart, both gone | | Gone. |
| apart, both there, same hash | | Nothing but the counts. |
| apart, both there, a note's document differs, or a task's title or notes differ | | Kept twice (below). |
| apart, both there, anything else differs | | The later one wins. |
| one gone, one there, in any of the four cases | | See "Gone against there". |

Then, for a thing that is there on both, the part "where it sits": the
same four cases, and when apart the later one wins. No copy is made for a
place.

**Later** is the part's recorded time. If the times are equal, the part
whose hash is greater wins. Both Macs see both times and both hashes, so
both choose the same one. A clock that is wrong can therefore make an
older title, icon, place or small field of a task win over a newer one.
It cannot lose a document or a task's notes, which are kept twice.

After a case where the two were apart, the counts become the greater of
each, so the next Mac to look sees the matter as settled.

What is taken is stored **byte for byte** as the folder's library has it.
It is not read and written out again, so two versions of the core can
never disagree about whether a thing changed. What a join stores is
recorded as the stamped state, so taking something in is never itself
counted as a change. A document that is taken gets this Mac's next
revision number for that note, not the folder's, so every window and
editor sees it as newer. What follows from a note is rebuilt for what is
taken: which pictures it uses, its PDF's record, its place in the search
index.

### Gone against there

A gone mark deletes the thing on the other side only when both of these
hold:

1. the mark's counts are ahead of the other side's on what the thing
   says, and ahead of or the same as them on where it sits (**both
   parts**): the Mac that deleted had seen every change, to what the
   thing says and to where it sits; and
2. **nothing that will be inside it after this join is staying.** A
   thing inside it with no mark against it stays: one that both sides
   have, or one the side with the mark has never heard of. A thing inside
   it with a mark against it stays if that mark fails either of these two
   rules in its turn.

Otherwise the thing stays, or is brought back from the folder's library,
and its "what it says" count for this working copy goes up by one, so
that its staying outranks the mark on every Mac. A thing whose counts
already outrank the mark is not counted again, so joining the same file
twice counts nothing twice. A library file is a whole database, so
anything in it that is there has everything it is inside there too:
what has to be brought back can always be.

A join deletes exactly the things it has decided to delete, lowest first,
and names them. If the database's own cascade would take anything else,
the join is undone and fails.

### Kept twice

The version that loses becomes a new thing:

- Its id is worked out from the original's id and the losing hash, and
  its counts are fixed ones that belong to no working copy. Two Macs that
  settle the same case at the same moment therefore make the same thing,
  not two, and a copy the person has since deleted is not made again: it
  is joined against its own gone mark like anything else.
- Its title is the losing title and " (from *name*)", the name of the
  working copy whose change the winner lacked (the one with the smallest
  id, if several). A working copy's name is the Mac's name when its id
  was made, recorded once and never changed, so both Macs write the same
  title.
- It sits beside the original: same parent or column, not a favourite,
  made at the same position and then given the place just after it.
  Its times are the losing version's.
- A copy of a note has no notes inside it. A copy of a task has no
  subtasks and no comments. Those stay with the original.

### Putting things right after a join

A join can leave things no one Mac would have made. Each of these is a
change this Mac makes, and the join ends by stamping what it changed
itself:

- If no notebook the sidebar shows is left (one not in the Trash and not
  archived), one is made first, titled `Notebook`, with an id worked out
  from the library's id, so two Macs make the same one. It sits after
  everything at the top of the library. If it is there already, in the
  Trash or archived, it alone is brought out. This comes first so that
  the steps below always have a notebook to put things in.
- A note not in the trash whose parent is in the trash (a page added on
  one Mac to a section trashed on the other) is moved up to the nearest
  note above it that is not, or to the first notebook the sidebar shows,
  as bringing a note back from the trash does today.
- A note that cannot be reached from a notebook (two Macs each moved one
  of a pair into the other) is moved to the first notebook. A task that
  cannot be reached from a column becomes a card at the end of its list's
  first column.
- Siblings left sharing a position are given positions of their own, for
  notes, columns and tasks, moving as few as it can: in order of
  position, then a kept-twice copy no working copy has moved last among
  those at its position, then title, then id, each takes the greater of
  its own position and one more than the last given. Gaps stay, and only
  what shares a place or is pushed by one moves.
  A kept-twice copy that no working copy has moved is the one exception
  to "a change this Mac makes": it is recorded in its new place with its
  fixed counts, so a delete of it made elsewhere still holds.

"First" here is by position and then by id, among notebooks not in the
Trash and not archived, never by anything only one Mac has.

### What does not travel

- **The GitHub board.** Each Mac's board is its own, filled from GitHub
  by that Mac's sign-in. The board, its columns, cards and comments are
  not stamped and not taken in, from this Mac or from the folder's file.
  Its last-seen issues are inside the library file all the same, because
  the file is the whole database. The board never counts as something
  staying inside a notebook: when a join deletes its notebook, the board
  is first moved to the first notebook that is staying, and when its
  notebook is in the Trash after a join, this Mac moves it out to the
  first notebook the sidebar shows.
- **The search index** is built on each Mac from what it takes in.
- **Numbers that mean something only on one Mac:** a document's revision
  number, a note's row number.

### A working copy's id, and copies that go wrong

The id is a short hash of the Mac's hardware id, a dash, and a random
part made with the library. Three things are guarded against:

- **A working copy carried to another Mac** (by Migration Assistant, or by
  hand). The hardware part no longer matches, so on opening it takes a
  fresh random part and is a new working copy from then on.
- **A working copy in another file:** put back from an old backup, a data
  folder copied to make a second one, a safety copy put back by hand. Its
  counts may be lower than ones it has already sent, or the same as
  another copy's. The working copy records the number of the file it
  lives in (`home`), and before it counts anything it checks it: in
  another file, it takes a fresh random part first. What it then changes
  is apart from what the other Macs hold, and both are kept; what it did
  not change catches up. Windows has no such number here, and nothing is
  checked there.
- **A working copy that went back in the same file** (written over in
  place, a whole disk rolled back), or one that lost its last moments to
  a power cut. When a join finds that the folder's library has a higher
  count for this very id than this copy holds, the copy takes a fresh
  random part. What it then stamps is apart from the folder's version,
  not behind it, so nothing it holds is overruled. A part it had already
  stamped under the old id before that join is set apart in the same way,
  unless this Mac's own clock shows it is simply older.

The id of the working copy that wrote a library file is in the file. A
reader uses it only to say who wrote the file.

### A different library

Every library has an id, made the first time it is given a folder. A
library file with another id is never joined except as the table in
[Choosing](#choosing) says.

- **Add This Mac's Notes to It** takes the folder's id and joins.
- **Use That Library** sets this Mac's database aside whole, as
  `backups/set-aside-<date and time>.db`, with its pictures and PDFs in a
  folder of the same name beside it, which is never removed by
  Heracles and whose place the sheet then shows. It clears this Mac's
  library without marking anything gone, takes the folder's id, forgets
  every id this library had before (so no late file of the library set
  aside is ever joined in), and takes everything in. A note both
  libraries hold keeps its document's revisions going on from where they
  were here. This Mac's GitHub board is kept as it is, and put in the
  first notebook of the library that was taken, one not in the Trash
  before one that is and one not archived before one that is, and after
  the join moved to the first notebook the sidebar shows.
- Either way the windows follow through the change feed. Nothing is
  restarted.
- A stray library file in the folder that carries the id this Mac had
  before is joined into this Mac's library before the answer is carried
  out, and then moved to the Trash, so the answer covers it too.

## While something is being typed

A change from the other Mac arrives the way a change from a second window
does today. Two things in today's editors would let old text overwrite it,
and both are closed.

- **A save says what it was made from.** A page's editor that holds
  unsaved typing does not give way to a change from elsewhere, and saves
  over it a moment later. Between two windows of one Mac that is the
  rule and stays so. But a save of a page, whiteboard or mind map now
  names the revision it began from, and if a version from the folder has
  been stored since, the core first keeps that stored version as a copy
  beside the note ("… (from *name*)", as in Kept twice) and then stores
  the save. What was being typed carries on undisturbed, and what came
  from the other Mac is not lost.
- **A field writes only what the person changed in it.** A note's title,
  a task's title, notes and location, a column's name: today each writes
  its text back when the caret leaves it, if it differs from what is
  stored. With the caret resting in a field that was never typed in, a
  change from elsewhere is undone when the person clicks away. A field
  now remembers what it showed when the caret arrived, writes only if its
  text differs from that, and follows the store while it is unchanged.

Before a join, every open editor hands over what it is holding, as before
the app quits, so that what is typed is stamped before it is compared.
The first rule above does not rely on it.

Not closed, and recorded as a limit: a title, or a task's title or notes,
typed on both Macs within the same half minute. The later typing wins.

## When things happen

One round, always in this order: **look, take in, write, carry**.

1. **Look** (off the main thread). If the folder's library file is not
   the one last seen, copy it out and check it: a whole database, with a
   library id, of a schema this build knows. An older schema is brought
   forward in the copy. Other `*.heracles` files in the folder are looked
   at too (below).
2. **Take in** (on the main thread, in one transaction). The editors
   hand over. Then stamp, then join, then put right, then stamp what the
   join itself changed. One transaction: all of it or none, and the
   windows hear of it in one batch.
3. **Write** (off the main thread), when this Mac is ahead of the folder
   or the folder has no library file. Pictures and PDFs the folder lacks
   are copied in first. Then, in one hold of the store so that nothing
   can be written in between: stamp, put the stamp on the disk, and make
   a whole copy of the database in a private place. The copy is given an
   id of its own. Just before it is moved into the folder, the folder's
   file is looked at again. If it changed meanwhile, the round goes back
   to step 1 and takes it in. After three such turns the writing is left
   to the next round. A file this Mac has not joined is never replaced
   knowingly.
4. **Carry** (off the main thread), both ways, every round. A picture or
   PDF that a note here uses, that this Mac has and the folder lacks, is
   copied in. One this Mac lacks is copied from the folder, and accepted
   only if its bytes hash to its name. A PDF this Mac has let go is
   removed from the folder, unless a note here uses it again by then.

A reader takes nothing on trust. A thing in the file with no counts,
counts in the file with neither a thing nor a gone mark, and a thing
whose content does not hash to what its counts record are each left for
the next file.

Whether the folder's file is the one last seen is told by the id inside
it. The file is read whenever its size, date or file number has changed,
and every ten minutes whether or not they have.

A round is started by:

- the folder's contents changing (watched), and every 60 seconds besides;
- 5 seconds after the last change made on this Mac;
- the app being left for another app, and the Mac going to sleep: at once;
- the app coming forward, and the Mac waking: at once;
- quitting, after the editors have handed over and before the database's
  log is folded in. Quitting waits at most 10 seconds for it. If it takes
  longer the app quits: the working copy is whole, and the next launch
  carries on.

Only one round runs at a time. Launch does not wait for one. A round
stamps even when the folder cannot be reached, so that times are right.

### What a failed round leaves

Every step can fail (the folder gone mid-way, the disk full, a file the
service has not brought down). A failed round changes nothing it has not
finished: the join is one transaction, and a file is only moved into
place whole. The state says the folder cannot be reached, and the next
round starts from the beginning.

A join that fails for a reason of its own (a rule of the database it
would break, a cascade it did not name) is a different state, said in its
own words. While it lasts this Mac writes nothing to the folder: it does
not replace what it could not take in.

### Conflict copies the service makes

When two Macs each replace `library.heracles` before the service has
carried either, the service keeps both in its own way: OneDrive and
Dropbox as a second file with a changed name, iCloud as a hidden version
of the same file. No note depends on these, because each Mac still has
its own changes in its working copy and joins again when it next looks.
They are dealt with so that nothing is left behind and so that a Mac that
never runs again loses nothing either:

- Any other `*.heracles` file in the folder that is a library with this
  library's id is joined like the main file, and then moved to the Trash.
- iCloud's unresolved versions of the library file are each joined, and
  marked resolved only when every one of them was this library's and was
  joined. Otherwise none is resolved.
- A file that is not a library, or has an id this Mac has never had, is
  left alone.

### An unreadable or newer file

- **Newer schema:** nothing is taken and nothing is written until
  Heracles is updated. The working copy carries on.
- **Not a database, or damaged:** looked at again each round, in case the
  service was mid-delivery. Still unreadable ten minutes after it was
  first found so, it is renamed in the folder to
  `library (unreadable <date>).heracles` and this Mac's library is
  written in its place.

## Pictures and PDFs

- A note can arrive before its picture. The note shows the picture's
  empty place, as a missing picture shows today. In a page, on a
  whiteboard's card and on a mind map's topic the picture appears by
  itself once a round has carried it, without the note being reopened.
- A PDF whose file has not arrived says so in its pane, and shows itself
  when the file has.
- A PDF leaves the folder when the last note showing it is deleted for
  good on any Mac: that Mac removes the file from the folder as it removes
  its own. Pictures are never removed, in the folder as in the working
  copy today.
- A file in the folder that no note this Mac knows of uses is left alone.
  It may belong to a note still on its way.

## A safety copy

A mistake in the joining would be carried to every Mac. So, once on each
day that anything is taken in, and before the first of it, this Mac's
database is copied whole into its `backups/` folder as
`before-folder-<date>.db`, with a folder of the same name beside it that
holds its pictures and PDFs (links to the same bytes where the disk
allows, copies where it does not). The newest five are kept, each with
its folder. A copy of the same day that is found damaged is renamed
aside with `.incomplete` added and made again; it is never deleted.

Going back to one is done by hand and is not a feature here. How is
written in `docs/status.md` with the rest: the library put back is given
a new id and a new folder, so that the other Macs are asked, and answer
"Use That Library".

## The library's format

A sixth schema. It adds tables and alters none: the counts, hashes, times
and gone marks; the names of the working copies; the library's and
this working copy's ids, and the number of the file it lives in; and
the PDFs this Mac has let go. It
also adds one index, on a document's note and revision, so that a stamp
reads revisions without reading documents. A
library this version has opened is refused by 0.7.0 and everything
before it, as each earlier step was. Nothing that
was in the library is altered, which is tested against a library made by
each earlier schema, as before.

## Trials and tests

A run with `HERACLES_DATA_DIR` set is a trial or a test and uses no
folder, whatever the preferences say. `HERACLES_LIBRARY_FOLDER` names one
for such a run. Two runs with two data folders and one library folder are
two Macs on one machine, and that is how this is tried.

A test that makes changes of every kind on three libraries in a random
order and passes library files between them in a random order was
designed and, at the owner's word on 2026-12-21, not built: the owner
tries the joining by hand. Each rule of the joining has its own tests,
with the order of every exchange set by the test.

## How big

Measured in a release build with a library of 2,000 notes, and recorded:

- a round with nothing to do keeps the main thread under 20 ms;
- stamping, and joining a library in which 20 notes changed, under 50 ms;
- making the library file under 250 ms. The app's own reads and writes
  wait while it is made.

The library file is written whole each time, so the cost of a save grows
with the library. A library of some tens of megabytes is uploaded whole
after each pause in typing. That is a limit of this design, and it is
written down as one.

## Other machines and older versions

- Stamping, joining, making and checking the library file, and carrying
  pictures and PDFs are all in the core, with nothing of the Mac in them.
  The Windows app gets them by taking this core. What it must build is
  what the Mac app builds around them: the choice of folder, the watching,
  the timing, the state shown, and the two rules for its own editors.
- 0.7.0 on another Mac knows nothing of folders and is untouched until it
  is updated. Once updated and pointed at the folder, it joins.

## What cannot be checked here

- A real OneDrive or iCloud Drive folder: how late files arrive, what a
  conflict copy is named, files taken off the disk to save room, being
  offline. The design does not depend on any of it, but none of it is
  tried.
- A second Mac, sleep and wake with the lid, Migration Assistant, a
  restore from a backup.
- iCloud's hidden versions: the code that reads them is behind a seam and
  tested with a stand-in.

What is tried: two and three libraries joined in the orders each test
sets, in the core's tests (random orders are not tried); two copies of the app's model on one
folder in the app's tests; and two real copies of the app on one ordinary
folder.

## Found by a second reading

Each of these was a way the first draft went wrong, and is now a rule
above. They are kept here because each must have a test.

| What went wrong | The rule now |
|---|---|
| A note restored from the trash, or moved, on one Mac was still deleted by the other's "Empty Trash" | A gone mark must be ahead on both parts |
| A page added to a notebook the other Mac deleted was moved into that same notebook and deleted with it | Something with a thing staying inside it stays; a join deletes only what it names |
| A page added to a section the other Mac trashed was shown nowhere, and went with the trash | Moved up out of the trash after a join |
| A title field with the caret resting in it wrote its old text over a rename from the other Mac | A field writes only what the person changed |
| A page being typed in refused the other Mac's version and then saved over it | A save says what it was made from |
| A second Mac pointed at the folder too early left the first with a question whose wrong answer emptied it | A library never used gives way, on either side; "Add" is the default; nothing is written until the question is answered |
| Two Macs reordering the same notes had no winner | A time for each part, then the hash |
| The two Macs put a rescued page in two different places | One rule, by position and id, and it is stamped |
| A page made between the stamp and the copy travelled with no counts, and came back as a copy | Stamp and copy in one hold; a reader leaves what has no counts |
| A "kept twice" copy the person deleted came back | A copy's counts are fixed, as its id is |
| A PDF was removed from the folder under a note still showing it | Carried both ways every round; checked again before removing |
| Two Macs ticking different tasks of one list duplicated the list | Columns, tasks and comments are joined one by one |
| The copy made by "Use That Library" would have been pruned in days | Kept, under its own name |
| "Use That Library" would have cleared unsent GitHub drafts | The board is left as it is |
| Three turns of the write step could replace a file nobody had joined | Left to the next round instead |

## Calls made here that are the owner's to overturn

1. A copy is made only when a document, or a task's title or notes,
   differ. Anything else changed on both Macs is settled by the later
   change.
2. A delete is undone by any change the deleting Mac had not seen, a move
   included, and by anything put or changed inside what was deleted.
   Only what changed comes back, with what holds it.
3. The GitHub board does not travel, and its last-seen issues are in the
   library file.
4. Conflict copies the service makes are joined and moved to the Trash.
5. A folder that holds other things gets a `Heracles` folder made in it.
6. A library that has never been used gives way without a question, and
   "Add This Mac's Notes to It" is the default of the question.
7. The safety copy: one a day, five kept. The set-aside copy: kept.
8. The times: 5 seconds after a change, every 60 seconds, 10 seconds at
   most on quitting.
9. The state is shown outside the sheet only when something is wrong.
10. The library file's name, `library.heracles`.
11. A title, or a task's title or notes, typed on both Macs within half
    a minute: the later typing wins, and no copy is made.

## Left to the builder

- How the tables of the sixth schema are laid out, and how a stamp avoids
  reading a document that has not changed (its revision number says so).
- How the copy of the database is made (SQLite's `VACUUM INTO`, or its
  backup interface), so long as it is made in the same hold of the store
  as the stamp it carries.
- The order in which a join stores things so that no rule of the database
  is broken on the way (parents before children, or the checks put off to
  the end of the transaction).
- How the folder is watched, and how a read that hangs on a file the
  service has not delivered is given up on.
- Where the private copies are kept inside the working copy's folder.
- The functions the core offers the app, and how the app's part is
  divided among its files.
- The exact words of anything not quoted here.

## Settled while it was built

Each of these was decided while the design was being built, where the
text above was silent, loose or wrong. The text above has been brought
into line with them. The record of the build has the reason for each.

### The folder

- A file Heracles set aside itself, `library (unreadable <date>).heracles`,
  is not a stray. It is never copied, read or joined again.
- A stray that goes between the listing of the folder and its copy (a
  service removing its own conflict copy) is skipped.
- The private file is put on the disk before it is renamed into the
  folder.
- A folder that went away in the middle of a round is never made again.
  Only the folder the person chose is ever made, once, when it is chosen.
- A file put where none was expected is placed only if none is there, in
  one step: a link to the final name, which refuses one that is there.
  Where no link can be made at all, it is a check and then a rename.
- A good library file of this library that carries no file id is joined,
  not skipped.
- A bookmark that leads into the Trash is not followed. The saved path is
  used instead, so the folder is treated as one that cannot be reached.
- A folder of other things that also holds a `library.heracles` that is
  newer or cannot be read is used itself, and the round judges that file.
- A bookmark that still leads somewhere but is out of date is followed,
  and saved afresh.

### The joining

- This Mac is **ahead** of the file when it holds something the file
  lacks: the file has no row for a thing, or this Mac's counts for a part
  are ahead of or apart from the file's, or the counts are the same while
  a hash or the gone mark differs. A part the file is ahead on that could
  not be taken does not make this Mac ahead, so two Macs never write back
  and forth over a thing neither can take.
- A join never deletes a document row. Where the file's note has no
  document and this Mac's has one, an empty document is stored at the
  next revision, and it counts as this Mac's own change.
- A join that would plan for ever is stopped and fails in its own words.
- A file that contradicts itself (a row not gone with no thing behind it,
  or a gone mark against a thing the same file holds) counts as not
  having that thing. A row whose counts cannot be read is left like any
  other thing the file does not account for, and the rest is joined.
- The time a thing was made becomes the earlier of the two, so two Macs
  that make the same thing end with the same time.
- A join takes the names of working copies the file has and this library
  lacks.
- On what a thing says, a gone mark must be strictly ahead: the same
  counts with one side gone are apart, as "Counts" says. On where it
  sits, ahead or the same is enough.
- A thing that stays against a mark is counted again only if its counts
  do not already outrank the mark. A thing brought back keeps the greater
  of the mark's and the file's counts for where it sits.
- A working copy records the number of the file it lives in, the file's
  number alone and not the disk's, which a Mac gives afresh at start-up.
  Finding itself in another file, it takes a fresh id before it counts
  anything, so a restore, a copied data folder or a safety copy put back
  by hand loses nothing, and a page it did not change simply catches up.
  A needless fresh id costs a line and loses nothing.
- The check made in a join stays, for a working copy that went back in
  the same file. Such a copy that had already stamped under its old id
  keeps what it typed: each part the file holds a greater old-id count for
  is left to catch up only if the two differ in that count alone and this
  Mac's own time for it is the earlier. Otherwise it is set apart, and
  both versions are settled by the ordinary rules. Where the Mac cannot
  tell, both are kept.
- A kept-twice copy that no working copy has moved keeps its fixed counts
  when putting things right gives it the place after its original, so
  that a delete of it made elsewhere still holds. Everything else putting
  things right moves is this Mac's change. A copy never takes its
  original's place, whatever its title.
- "A notebook is left" means one the sidebar shows: not in the Trash and
  not archived. With none, the notebook worked out from the library's id
  is made, or brought out of the Trash or the archive, as the first step
  of putting things right, and hidden pages go into it. It sits one place
  after everything at the top, so nothing else there moves. A person who
  archives or trashes every notebook therefore finds a `Notebook` at the
  next join.
- If a delete would leave no such notebook and the notebook worked out
  from the library's id is itself to be deleted, it stays.
- The GitHub board is never left in a notebook in the Trash: after a
  join, this Mac moves it to the first notebook the sidebar shows.
  Wherever it is given a new home, a notebook not in the Trash comes
  before one that is, and one not archived before one that is.
- Renumbering moves as little as it can: gaps stay, and only what shares
  a place or is pushed by one moves. What it moves is still this Mac's
  change, so a place given here outranks a delete or a trashing made on
  another Mac that had not seen it, as any move does. A page deleted on
  one Mac can then come back when the other had added or reordered pages
  in the same notebook before the two had synced. Nothing is lost, and
  deleting it again settles it. Telling a join's move from a person's
  would need a change to the rules too late to prove.
- The same counts and hashes with different times take the later time,
  so two Macs that make the same copy end with one row.
- A save makes a copy of the stored version only while the stored
  revision is the one a join took from the folder, so this Mac's own later
  save is never copied. A page left empty by this Mac's own join is not
  recorded as taken from the folder.
- A task's copy takes its list from the losing version and its column
  from its original's place.

### Choosing and the sheet

- A folder that could not be looked at when it was chosen is not used:
  nothing is kept or written, and the folder in use before, if any, goes
  on as it was.
- "Never used" is checked again at the last moment before **Use That
  Library** is carried out for a Mac that has never been used. If a note
  was made meanwhile, the question is asked instead.
- "Never used" also means nothing was typed into the one notebook: it has
  no stored document, not even an empty one. A notebook shows the page
  editor, so a first note typed on a new Mac lives in that notebook's own
  document, and choosing the shared folder must not replace it unasked.
  An answer of **Add This Mac's Notes to It** is always carried out as
  adding, even when the table, applied again, would now take the
  folder's library.
- **Stop Using This Folder** also stops a round that is under way: it
  joins, writes, carries and moves nothing more.
- An answer that fails leaves the question waiting, and says so. With no
  folder in use the state goes back to none.
- A choice or an answer that comes to nothing leaves the folder in use
  owed this Mac's changes, so the next round writes them.
- Before an answer is carried out the folder is looked at again, and the
  table applied to what is there now. Stray files an answer joined are
  moved to the Trash only once the folder's file holds what they had.
- While a choice is looked into, the sheet says so and its buttons wait.
  **Done** stays, and closing the sheet then forgets a question nobody is
  there to answer, as **Cancel** does. The question itself always has
  **Done**, so it can be put away while an answer runs; the answer goes
  on.
- Writing this Mac's library over a never-used one carries pictures and
  PDFs into the folder only after the library file is in place.
- Sentences the design did not give: "That folder can't be reached.
  Nothing was changed."; "That couldn't be done. The folder was left as
  it was."; "This is a trial run. It uses only the folder it was started
  with."; "Looking at the folder…"; with no folder, "The library is kept
  on this Mac only."; and for a folder holding another library, at the
  foot of the sidebar, "This folder already holds a Heracles library."
- A trial run (`HERACLES_DATA_DIR` set) applies the table to the one
  folder `HERACLES_LIBRARY_FOLDER` names, at launch, and can choose no
  other. If that folder cannot be reached at launch, it keeps trying it as
  a folder in use. Its question is not forgotten when the sheet closes,
  and has no **Cancel**.

### The round

- iCloud's hidden versions are resolved only when every one was this
  library's and was joined. One that cannot be copied is skipped.
- The state says "Up to date" only when the folder's file holds what this
  Mac has: not while an unreadable file waits, and not after the write
  step has turned back three times.
- What the round's own stamp found counts as a change still owed to the
  folder.
- A change that a service's conflict copy brought makes the round write
  the folder's file.
- A round that stops (a newer file, another library, a join that failed,
  an unreadable file waiting) carries and sweeps nothing.
- Every round records how the folder stood when it ended, and a change
  the watcher reports that is only that is not a reason for another
  round. While the folder cannot be reached the watcher starts no round:
  the minute's tick, and the app or the Mac coming back, do.
- Each error other than a join that failed is shown as a folder that
  cannot be reached.
- Launch starts a round at once, and does not wait for it.
- A picture that arrives late shows by itself in a page, on a whiteboard's
  card and on a mind map's topic. A PDF that arrives late opens at its
  first page, and Make a Page of Its Text is offered once it has come.
- A field remembers what it showed when the caret arrived, writes only
  what differs from that (on leaving, and on Return, the down arrow and a
  task's notes' own pause), and follows the store while it is unchanged.
  A field that wrote nothing shows what the store holds, and a write that
  did not take is tried again.
- A save that fails keeps the revision the editor showed and stays to be
  saved, so the next save cannot write over a version it never showed.
- After a round that joined, the exact stamp is made once more, so a
  change saved in the background just as the join ended still starts a
  round.
- Two Macs writing the folder's file at the same moment: a round keeps the
  mark a put returns as its own only if it is the mark of the file it
  wrote, and a round that ends with another file in the folder than the
  one it last saw starts another.

### Safety copies

- Both the daily safety copy and the copy set aside by **Use That
  Library** have beside them a folder of the same name holding their
  pictures and PDFs, laid out as in the data folder: links to the same
  bytes where the disk allows, copies where it does not. A picture that
  has not arrived yet is left out. A daily copy that is pruned takes its
  folder with it. If that folder cannot be made whole, the copy has
  failed and the join or the answer does not go ahead. A folder left
  without its copy is removed at the next pruning.
- A copy of the same day that is already there is completed before the
  join goes on. It is made again only when it is found definitely
  damaged, and the damaged one is then renamed aside with `.incomplete`
  added, never deleted. Any other error in checking it stops the join.
  Checking a copy opens it read-only and leaves nothing beside it.
- **Use That Library** forgets every library id this library had, so a
  late file of the library set aside is refused for good.
- A note both libraries hold keeps its document's revisions going on
  from where they were, so an open editor sees the taken version as newer.

### Speed

- The sixth schema gains one index, on a document's note and revision,
  so that a stamp reads revisions without reading each document.
- A join does not check a whole private copy again that this run has
  just found good, by its size, time and file number. Every check of
  each thing in it still runs.
- A round still stamps three times: once by itself, and twice in the
  join, at its start and its end; and once more after a round that
  joined, off the main thread.
