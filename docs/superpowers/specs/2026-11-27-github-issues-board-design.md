# A GitHub issues board for the Mac app

Approved by the owner on 2026-11-27, who asked for it to be built from
this design without a written plan. This is a project, not a small
change, so the design is written out in full.

## Why

The owner wants to run feature development from Heracles: the issues of
every repository in one place, each worked as a card with what a Heracles
task already has (notes, subtasks, priority, dates, reminders), and GitHub
kept as the public record of where each issue stands. It is for everyone
who downloads Heracles, not only for the owner.

## What it looks like

The board, in a pane like any note:

```
 GitHub Issues
 [ All repositories ▾ ]                      Updated 2 min ago  ↻   @you ▾

 New 3      Backlog 5   Todo 2   In progress 1   In review 0 ║ Done 4   Not planned 1   Duplicate 0
 ┌─────────────┐ ┌─────────────┐
 │☐ Crash when │ │☐ Export as  │                              closed in the
 │  a tab is   │ │  HTML       │                              last 30 days
 │  dragged out│ │ app #9      │
 │ app #12     │ └─────────────┘
 │ bug    ⚑ P2 │
 └─────────────┘
 Add an issue    Add an issue
```

A card's window:

```
 ☐  Crash when a tab is dragged out of the window
    app #12 · Open on GitHub ↗                    Status [ In progress ▾ ]

 ON GITHUB
 Description                    Draft, not sent   [ Discard ] [ Send to GitHub ]
 ┌───────────────────────────────────────────────────────────────────────────┐
 │ Steps: 1. Open two tabs …                                                 │
 └───────────────────────────────────────────────────────────────────────────┘
 Labels     bug ✕   ui ✕   Add a label
 Comments   @octocat · 3 Nov, 14:02
            Happens on macOS 15 as well.
            Add a comment

 ONLY IN HERACLES
 Notes · Priority · Due · Deadline · Location · Reminders · Subtasks
 (each as on any other task)
```

The board before anyone has connected:

```
 Connect Heracles to GitHub

 1  Sign in        Your code:  WDJB-MJHT     [ Copy Code and Open GitHub ]
                   Waiting for GitHub…                          [ Cancel ]
 2  Choose which repositories Heracles may see   [ Choose on GitHub… ]
```

## Goals

- Connect Heracles to a GitHub account from inside the app. It costs
  nobody anything and needs no server of the owner's.
- One board that holds the issues of every repository the person lets
  Heracles see, with a menu to show all of them or one.
- Columns that are GitHub's own issue statuses, and one more, New, where
  issues land.
- Each issue is a card like any other in Heracles: a window of its own,
  notes, subtasks, priority, dates, reminders. Those stay on the Mac.
- Both ways for what is public: status, closing with a reason and
  reopening, title, description, labels, comments. New issues can be
  filed from the board.
- The to-do boards that exist today do not change.

## Not goals, in this version

- The Windows app. The rules go into the shared core so that it can
  follow.
- Pull requests, Projects, milestones, assignees, issue types, sub-issues,
  issue fields, reactions, locking.
- Columns of one's own on this board, and renaming, moving or deleting its
  columns.
- Making a new label for a repository. Labels are chosen from the ones the
  repository has.
- Drawing Markdown. A description or a comment is shown and edited as the
  text GitHub stores.
- A queue of changes to send later. A public change needs a connection at
  the time.
- More than one GitHub account at once, GitHub Enterprise Server, and
  GitHub's data-residency hosts.
- Looking at GitHub while the board is on no screen, and notifications
  about issues.
- Deleting issues, and searching them.
- A release. Version and release are decided apart from this.

## What would make this a failure even if it works

- A to-do board that behaves differently from today, or a library whose
  existing notes, boards or tasks were altered by the new schema.
- Heracles changing something on GitHub that nobody asked it to: a refresh
  that writes, a change made twice, a status set on first contact.
- A card showing as fact something GitHub never confirmed.
- The sign-in anywhere but the Mac's keychain: in the library file, a log,
  an error message, an address, an export or a backup.
- A secret of the owner's in the repository or inside the app.
- Something that happened on GitHub destroying what is only in Heracles: a
  card's notes, subtasks or reminders lost because its issue was deleted or
  moved, a repository was taken away, or the person signed out.
- A test, the self-test, the snapshot, the window check or a trial run
  reaching GitHub or the everyday app's keychain item without being told
  to.
- A web view, an entitlement, a hardened-runtime exception, or a server.
- A made-up status.
- The name of anybody's private repository, or a real name, in the code,
  the tests, the fixtures or the history.

## Constraints

### GitHub, as its documentation stood on 2026-11-27

REST API version `2026-03-10`. The pages are listed under
[Sources](#sources).

- **Issues have a status**, in public preview, "only available to accounts
  enrolled in the preview". The list is fixed:

  | Status | Category | The issue is |
  |---|---|---|
  | Backlog | `backlog` | open |
  | Todo | `planned` | open |
  | In progress | `started` | open |
  | In review | `started` | open |
  | Done | `completed` | closed as completed |
  | Not planned | `not_planned` | closed as not planned |
  | Duplicate | `duplicate` | closed as a duplicate |

  Choosing a closed status closes an open issue, and choosing an open one
  reopens a closed issue. Duplicate needs the issue it duplicates. A new
  or reopened issue gets Backlog. An issue made before its repository had
  statuses has none until one is set. A status can be changed but not
  removed. Clients "should expect new keys to be added".
- **GitHub changes statuses itself.** Assigning a person moves an issue
  from no status or Backlog to Todo. Linking a draft pull request moves it
  to In progress, and one ready for review to In review. An issue In
  review goes back to In progress when its last ready pull request leaves
  review.
- **Who may set one:** people with triage access or more. Others can still
  close and reopen their own issues, which sets the status that goes with
  the state.
- **Over the API** an issue carries `status` (`id`, `name`, `category`, or
  null), `state` and `state_reason`. Creating one takes `status` (an open
  one). Updating one takes `title`, `body`, `state`, `state_reason`,
  `status`, `duplicate_issue_id` (the other issue's id, not its number)
  and `labels`. Of `status`: "If provided, state and state_reason must be
  consistent with the requested status", and "Ignored when issue statuses
  aren't available in the repository". Of `state_reason`: "Ignored unless
  state is changed." Label changes by someone without push access "are
  silently dropped".
- **Listing a repository's issues** takes `state`, `since` (changed after a
  time), `sort`, `per_page` up to 100, and returns pull requests too,
  which carry a `pull_request` key.
- **Signing in.** A GitHub App can sign a person in with a code typed at
  `github.com/login/device`, once that is switched on in the app's
  settings. It needs the app's Client ID, which is public, and no secret.
  The resulting token can do only what both the app and the person may
  do, and reaches only repositories where the app is installed and the
  person has access. It lasts 8 hours and comes with a refresh token that
  lasts 6 months and is replaced each time it is used. A token got this
  way is refreshed without a secret.
- **Authorizing is not installing.** Signing in lets the app act for the
  person. Separately, the person (or an organization's owner) installs the
  app on an account and chooses which repositories it may reach, at
  `https://github.com/apps/<name>/installations/new`.
- **What it costs: nothing.** Registering an app is free, up to 100 for an
  account. Each person's requests count against their own 5,000 an hour. A
  conditional request answered `304` does not count.
- **Manners.** Requests one at a time, conditional where possible, at
  least a second between changes, and when GitHub says to wait
  (`retry-after`, `x-ratelimit-reset`), wait. A request that makes
  something is not conditional and must not be repeated blindly.
- **Activity is attributed.** What Heracles does for a person shows on
  GitHub as that person, with the app's badge beside their picture.
- GitHub's own advice on the sign-in is split. See
  [Signing in](#signing-in) under Approaches.

On that day both cases were live in the owner's own public repositories:
issues in one carried a status, and older issues in another carried none.

### Heracles

- The app is not sandboxed, has no entitlements and shows no web view.
  Those stay.
- The core (`core/`, Rust) owns the data. Every user action is one write
  transaction, and each committed write is announced on the change feed.
  The core has no network code and no HTTP library, and gets none.
- The schema moves forward through `MIGRATIONS` in
  `core/src/store/schema.rs`: "Never edit an entry that has shipped: add
  one." This is the first entry added since the native app shipped. A
  library opened by a build with it can no longer be opened by an older
  build, which already refuses a newer schema.
- `notes.kind` has a `CHECK` naming four kinds. Changing it means
  rebuilding the table every other table points at.
- A board today is a `todolist` note that owns `task_columns` and `tasks`.
  The task window, reminders and the change feed all work on those.
- A run with `HERACLES_DATA_DIR` set, `--self-test`, `--snapshot` and
  `--window-check` are trials and tests. They already look for no updates
  and hand no reminders to the system.
- The repository is public and proprietary. No real names, and nobody's
  private repository names, in code, tests, fixtures or commits.
- The Windows app has its own copy of the core. It does not get this
  until it takes it, and its copy will lag behind in the meantime.

## Approaches

### Signing in

1. **A GitHub App the owner registers once, and a code typed at
   github.com (chosen by the owner).** The app asks for Issues (read and
   write) and Metadata (read) and nothing else. Nothing secret is in the
   app or the repository. GitHub's page on user tokens says "desktop
   applications should use the device flow".
2. **The same GitHub App, with a sign-in in the browser that returns to
   the app.** GitHub's best-practices page prefers this, because with a
   typed code "an attacker can use the device flow to remotely impersonate
   your app as part of a phishing attack", and says to switch the code
   sign-in on only for "CLIs, IoT devices, or headless systems". But it
   needs the app's client secret, and for an app on people's own
   computers the same page says: "You do have to ship the client secret
   in the application's code". Here that means in a public repository, or
   put in at release and readable out of every copy. It also needs a
   handler for the link back, and is more to build and check.
3. **An OAuth app.** Rejected. The only scope that reaches issues in
   private repositories is `repo`, which GitHub describes as "full access
   to public and private repositories including read and write access to
   code".
4. **A personal access token pasted in.** Rejected. Each person would make
   and renew a token by hand, which is not "for everyone who downloads
   Heracles".

The owner chose the first when the question was what it costs. GitHub's
caution about it was found after that and is put to the owner with this
draft. The exposure, in plain terms: someone could start a sign-in under
Heracles's name and talk a person into typing the code at github.com. If
they did, that someone could read and change issues in the repositories
that person had connected to Heracles, and nothing else: no code. The
same trick already works with better-known apps that hold far more
access, GitHub's own command-line tool among them. The recommendation is
to stay with the first, and to move to the second later if the app's
reach grows. Both can be switched on for one registered app, so moving is
an app update, not a new start for anyone.

### Where the rules live

1. **In the shared core, with the Mac app doing the talking (chosen).**
   The core says which column an issue belongs in, what to ask GitHub for
   when a card is moved, and how an answer changes the library. It is
   given GitHub's answers as text and never sees the sign-in. Swift does
   the network, the sign-in and the keychain. The rules are then tested
   in Rust with made-up answers, and the Windows app can take them.
2. Everything in Swift. Rejected: the data and its rules would be split
   between two places, and Windows would write them again.
3. The network inside the core. Rejected: it adds an HTTP and TLS stack to
   a core that has none, and work that waits on the network across the
   binding.

### What a card is

1. **An ordinary task on an ordinary board, with a record beside it that
   ties it to its issue (chosen).** The board is stored as the to-do list
   it is underneath, and marked as the GitHub board. Notes, subtasks,
   reminders, the task window and the change feed work unchanged.
2. Tables and windows of its own. Rejected: it would rebuild what a card
   already is, which is what the owner asked not to have.

### How the board keeps up

1. **Asking GitHub while the board is on screen (chosen).** Conditional
   requests, so asking when nothing has changed costs nothing.
2. Webhooks. Rejected: they need a server to receive them.

## Decisions

The owner's:

- A board of its own. The to-do boards do not change.
- One board for every repository, with a menu to choose all or one.
- Issues land in a column called New. The other columns are GitHub's
  statuses, with nothing invented.
- An issue that GitHub already has at Todo or further goes straight to
  that column. Only an issue at Backlog, or with no status, lands in New.
- A card is a card like any other.
- Heracles closes an issue with a reason. With statuses, that is the
  three closed columns.
- Heracles files new issues, and edits go both ways: title, description,
  labels, comments.
- For everyone who downloads Heracles.
- A GitHub App and a typed code, if it costs nothing. It costs nothing.
- Played back and accepted:
  - Public, both ways: title, description, labels, comments, status, open
    or closed with its reason.
  - Only in Heracles: a card's place and order, notes, priority, due date,
    deadline, reminders, subtasks, location.
  - Notes stays private. The description is a field of its own, marked as
    being on GitHub.
  - Adding a card files an issue in the chosen repository.
  - No Delete on these cards.
  - Ticking a card closes the issue as completed, and unticking reopens
    it.
  - A public change needs a connection, and is refused with a message
    when there is none.
  - The latest edit wins, field by field.
  - Every repository the sign-in can see. Open issues, and those closed
    in the last 30 days. No pull requests.
  - The sign-in is kept in the keychain.
  - GitHub is asked when the board opens, every few minutes while it
    shows, and from a button. Never while it is closed.

Made while designing, for the owner to check. Each is easy to change
before it is built:

- **The eight columns are fixed.** No columns of one's own on this board
  in this version. The rule for where a card sits (below) leaves room for
  them later.
- **One board to a library.** It is opened from File ▸ GitHub Issues and
  from the sidebar's New menu, made on first use, and then lives in the
  sidebar like a note.
- **New is only where an issue is first seen.** One that GitHub sends back
  to Backlog later (reopened, say) goes to the Backlog column.
- **Dropping a card on Backlog sets Backlog on GitHub**, where the issue
  had no status. Dropping one on New changes nothing on GitHub unless the
  issue was further on, or closed.
- **A card that arrives in a column goes to the top of it.** After that
  the order is the person's.
- **A description is typed as a draft** that is kept on the Mac, and goes
  to GitHub when Send is pressed. Nothing half-written goes public, and
  nothing typed is lost when there is no connection or the app quits. A
  title is sent when Return is pressed or the keyboard leaves it, as a
  card's name is saved today.
- **Labels are chosen from the repository's own.**
- **Archived repositories, and ones with issues switched off, are left
  out.**
- **Nothing that happens on GitHub deletes a card.** See
  [What can disappear](#what-can-disappear).
- **Signing out keeps the cards**, shown as they last were.
- **Issue text is plain text everywhere.** No Markdown drawn, no pictures
  fetched, no links followed out of it.
- **Tokens that expire**, as GitHub recommends, so the app refreshes its
  sign-in every eight hours without anyone noticing.
- **Five minutes** between looks while the board shows, and no look within
  a minute of the last.
- **Built in five stages, reading before writing.** See
  [Order of building](#order-of-building).

## How it behaves

### The board in the library

There is at most one GitHub board in a library. File ▸ GitHub Issues (and
the same item in the sidebar's New menu) opens it. The first time, it is
made at the top level of the first notebook, named "GitHub Issues". After
that the command opens the one there is, wherever it has been moved.

It is a note of a kind of its own. It opens in panes and tabs, and can be
renamed, given an icon, made a favorite, archived, moved to another
notebook, sent to the trash, put back, and deleted for good. In the trash
it is shown and cannot be changed, as a to-do list is. Deleting it for
good removes what was only in Heracles for its cards, and touches nothing
on GitHub: opening GitHub Issues again starts a fresh board. It cannot be
duplicated, and nothing can be made inside it.

### Connecting

Until someone is signed in, the board shows the two steps in place of its
columns.

1. **Sign in.** Connect to GitHub asks GitHub for a code and shows it. One
   button puts the code on the clipboard and opens GitHub's page for
   typing it, in the person's browser. Heracles then asks GitHub, no
   faster than GitHub allows (every 5 seconds, and 5 more each time it
   says to slow down), whether the code has been used, until it has, the
   person cancels in Heracles or on GitHub, or the code runs out after 15
   minutes. Each ending says what happened and offers to start again.
2. **Choose repositories.** Signed in, Heracles asks GitHub who it is
   signed in as, to show the name and to know which comments are the
   person's own, and which installations and repositories it can reach.
   If there are none it says so, with a button that opens the app's
   installation page on GitHub. It looks again when the app comes back to
   the front, and from a button.

Signing in is for the whole app: every window's board shows the same
state. The sign-in is kept in the login keychain, in one item that only
the everyday app uses. Before it runs out (and on a `401`) Heracles
refreshes it once, and stores the new one before using it. If GitHub will
not refresh it, the board says GitHub wants the person to sign in again,
and keeps its cards.

A build that was made without the app's Client ID says that it cannot
connect, and why. Everything else in Heracles is as usual.

GitHub's pages for signing in and for choosing repositories open in the
person's browser. They are GitHub's, and nothing of them is inside the
app.

### The board

- **The repository menu** lists All repositories and then each one
  Heracles can see that has issues switched on and is not archived, as
  `owner/name`, in alphabetical order. A window remembers its choice.
- **Beside it:** when GitHub was last asked, a button to ask now, and a
  menu under the person's name with Choose Repositories on GitHub… and
  Sign Out….
- **Eight columns, always in this order:** New, Backlog, Todo, In
  progress, In review, Done, Not planned, Duplicate, named as GitHub
  writes them. Each shows how many cards it has. The three closed ones
  are set apart from the five open ones.
- **A card** shows its title, the repository's name and the issue's number
  (the number alone when one repository is chosen, and `owner/name` when
  two repositories shown share a name), its labels, and what any card
  shows that is only in Heracles: priority, due date, subtasks done. Its
  checkbox is ticked when the issue is closed.
- **The closed columns** show issues closed in the last 30 days, by
  GitHub's own time of closing. Older ones stay in the library and are
  not shown.
- **Order within a column** is the person's, by dragging, and is not sent
  anywhere. A card that arrives in a column, first seen or moved there by
  GitHub, goes to the top. On the first fetch the issue made most
  recently is at the top.
- A column with a thousand cards must still scroll and drag well.

### Where a card sits

A card is always in a column that agrees with GitHub:

| On GitHub the issue is | Its card is in |
|---|---|
| open, with status Backlog | New or Backlog, whichever the person put it in |
| open, with status Todo | Todo |
| open, with status In progress | In progress |
| open, with status In review | In review |
| open, with no status | any of the five open columns, as the person chose. This is kept in Heracles only |
| closed as completed | Done |
| closed as not planned | Not planned |
| closed as a duplicate | Duplicate |

An issue closed with no reason given, as old ones are, counts as
completed. A status Heracles does not know is placed by its category
(`backlog` as Backlog, `planned` as Todo, `started` as In progress,
`completed`, `not_planned` and `duplicate` as their columns), or by open
and closed if the category is unknown too, and its own name is shown on
the card.

When GitHub is asked and answers:

- A card whose column still agrees with the table stays where it is.
- A card whose column no longer agrees moves to the column the table
  gives. Where the table gives a choice, it moves to Backlog.
- An issue seen for the first time lands in New if it is open with status
  Backlog or none. Otherwise it goes straight to the column the table
  gives.

So in a repository without statuses, the three closed columns mean what
they say on GitHub, and the five open ones are the person's own
arrangement.

### Moving a card

Dragging a card to another column, choosing a status in its window, and
ticking or unticking it are one thing. Ticking is a move to Done, and
unticking a move to Backlog.

| Moved to | Heracles asks GitHub to |
|---|---|
| New | do nothing, if the issue is open with status Backlog or none. Otherwise set Backlog, which reopens a closed issue |
| Backlog | set Backlog, which reopens a closed issue. Nothing, if it is Backlog already |
| Todo, In progress, In review | set that status, which reopens a closed issue |
| Done | set Done: close as completed |
| Not planned | set Not planned: close as not planned |
| Duplicate | set Duplicate: close as a duplicate of an issue the person picks first, from the same repository's cards. Cancelling the choice leaves the card where it was |

Each request names the status together with the state and reason that go
with it, since GitHub requires them to agree. Where a repository has no
statuses GitHub ignores the status and applies the rest, which is what
makes the closed columns work everywhere.

While GitHub has not answered, the card shows in the column it was moved
to, dimmed, and cannot be moved again. Then:

- **GitHub answers.** The library takes what the answer says, and the card
  is placed by the table above. That is the column it was moved to,
  unless GitHub did otherwise (it ignored a status the person may not
  set, say). Then the card goes back where it was, or where the table
  puts it if that no longer agrees either, and a message says that GitHub
  kept the issue as it was.
- **GitHub refuses, or does not answer.** The card goes back, and a
  message says why in GitHub's words where it gave any.

The library never records a public change that GitHub has not confirmed.
That is also why nothing needs reconciling after a crash or a lost
connection: the next look at GitHub is the truth.

Reordering within a column asks GitHub nothing.

### A card's window

It is the task window that exists, with its public part set apart from
its private part.

- **Title.** Sent to GitHub on Return or when the keyboard leaves it.
  Refused, it goes back to what GitHub has.
- **Under it:** the repository and number, Open on GitHub (in the
  browser), and the status as a menu of the eight columns.
- **Description.** What is typed is kept on the Mac as a draft, saved as
  notes are. While there is a draft the window says it is not on GitHub
  yet, and offers Send to GitHub and Discard. If sending fails, the draft
  stays. If the description changed on GitHub since the draft was
  started, the window says so. Sending still replaces it: the latest edit
  wins.
- **Labels.** Removing one, and adding one from those the repository has.
  Adding or removing a label does not undo a label change made on GitHub
  since Heracles last looked.
- **Comments.** GitHub's, oldest first, each with who wrote it and when.
  Adding one posts it as the person. Their own comments can be edited and
  deleted. Comments are fetched when the window opens and at each look
  while it stays open, and kept in the library, so they show at once the
  next time.
- **Only in Heracles:** notes, priority, due date, deadline, location,
  reminders and subtasks, exactly as on any task. A subtask stays a
  subtask: it is not an issue, and cannot be made a card here.
- **No Delete** for the card. Its subtasks can be deleted as always.

Every one of these public changes is sent as that one change, so that it
does not carry an old copy of some other field with it.

### Filing an issue

Each open column ends with Add an issue. A title typed there and entered
is filed in the chosen repository, with that column's status (Backlog,
from New). With All repositories showing, the field asks which repository
first, and remembers the last one used. The card appears when GitHub has
answered. Its description, labels and the rest are added in its window.

A request that makes something (an issue, a comment) is never sent a
second time by Heracles. If GitHub does not answer, the message says the
issue may or may not have been filed, and Heracles looks.

### Refreshing

- **When.** As the board comes on screen, if the last look was more than a
  minute ago. Every five minutes while it is on screen in any window.
  When the app comes back to the front with the board showing, on the
  same one-minute rule. From the button. A window on one of the board's
  cards counts as the board being on screen. Never while neither shows,
  and never for a board in the trash.
- **What.** The installations and their repositories. For each repository
  with issues switched on that is not archived, the issues changed since
  the last look. The comments of each card whose window is open.
- **The first look at a repository** fetches every open issue, and those
  closed in the last 30 days.
- **A look at a repository counts as done only when every page of it was
  read.** Until then the next look asks for the same again.
- **It only reads.**
- **Limits.** One request at a time, conditional wherever GitHub allows,
  so a look that finds nothing changed costs the person nothing. When
  GitHub says to wait, Heracles waits, and the board says until when.
- **An answer older than what the library has for an issue is ignored.**
  GitHub's own time of last change says which is newer.

### When a look fails

A look that fails (no network, GitHub down) says so in one quiet line by
the refresh button, with the time and a way to try again. It raises no
alert, and it changes nothing: no card moves, and none is hidden, because
GitHub could not be reached. A change the person made that fails is said
in the app's ordinary alert.

### Quitting

Quitting hands over what is being typed, as it does today, which for a
card's title sends it. The app then waits for GitHub to answer what has
been sent, for a few seconds at most, and quits. What GitHub had not
answered by then is seen at the next look. A description's draft is
already saved.

### What can disappear

- **An issue deleted on GitHub, or moved to another repository.** Its card
  stays, marked as no longer on GitHub, with everything that was only in
  Heracles. Its public fields can no longer be changed, and only then can
  the card be removed by hand.
- **A repository Heracles can no longer see** (taken out of the
  installation, access lost, archived, issues switched off). Its cards
  are hidden, not deleted, and come back if it does.
- **Signed out, or a sign-in GitHub no longer honours.** The board shows
  what it last had, with a line saying it is not connected. What is only
  in Heracles can still be changed, a move that asks GitHub nothing
  included. Public fields, and moves that would change something on
  GitHub, are refused with a message.
- **A different account signs in.** The board shows the cards of the
  repositories that account can see. The others are hidden, not deleted.

A reminder set on a card that is hidden still arrives. One on a card
whose issue is closed does not, as with any ticked task.

### Signing out

Sign Out… removes the sign-in from the keychain and nothing else. The
cards stay. Heracles cannot withdraw its authorization on GitHub, which
needs the app's secret, so the confirmation says where the person can:
the list of authorized apps in their GitHub settings.

## What is kept, and where

| What | Where |
|---|---|
| The sign-in: the token, the refresh token, when each runs out | The Mac's login keychain, and nowhere else |
| Issues as last seen: title, description, labels, state, status, comments and who wrote them, dates, addresses | The library, as plain text like notes. That includes issues of private repositories |
| What is only Heracles's: a card's column where the table leaves a choice, its order, notes, priority, dates, reminders, location, subtasks, description drafts | The library. It is sent nowhere |
| The registered app's Client ID and name | The repository and every copy of the app. They are public |
| Anything at all | Not on any server of the owner's. There is none |

## The parts

**The core**

- A second schema entry that adds tables and alters none: which note is
  the GitHub board (one at most, held by the schema), which of the eight
  each of its columns is, the repositories, the record that ties a card
  to its issue, and the comments. An issue and a repository are known by
  GitHub's own `id`, which survives a rename, and an issue has one card.
- The board is stored as a to-do list and reported as a kind of its own,
  so every place that asks what kind a note is has to answer for it.
- The rules, as plain functions: where an issue's card sits, what to ask
  GitHub for a given change or for a look at a repository, and how an
  answer changes the library. Each answer is applied in one transaction
  and announced as a board change. Applying the same answer twice changes
  and announces nothing.
- A card's ticked state is its issue being closed, whatever the reason.
- The calls a to-do board uses refuse what would break the tie to GitHub:
  making or deleting a card directly, changing a card's title, labels or
  ticked state directly, moving a card to another column directly, making
  a subtask a card or a card a subtask, changing its columns, changing
  its comments directly, duplicating the board. Subtasks, and a card's
  private fields and order, go through the calls there are.

**The app**

- Whether this run may talk to GitHub at all, and with which keychain
  item, decided in one place the way updates and reminders are.
- The sign-in: the code, the waiting, the refreshing, and a keychain store
  behind a protocol so that tests use one in memory.
- A client for GitHub's API over the system's own networking, which keeps
  nothing on disk, follows pages, makes conditional requests, spaces out
  changes, and backs off when told. It talks to `api.github.com` and
  `github.com` only, and follows no redirect to anywhere else.
- The model the views read: connected or not, looking or not, when it
  last looked, what is waiting on GitHub, what went wrong.
- The board view, the connecting panel, the public part of the task
  window, and the picker for a duplicate.
- The menu item, the sidebar's symbol and menus, and every place that
  treats a to-do list specially.

**Scripts and settings**

- `macos/github-config.sh`: the registered app's Client ID and its name
  on GitHub. `macos/build-app.sh` writes them into the bundle's
  Info.plist, as it does the update feed's address.
- `macos/release.sh` stops if a release build lacks them.

**Documents**

- README (the feature, and what Heracles sends where), BUILDING (the
  settings, and how to run a trial against GitHub), CHANGELOG (the
  feature, and that a library opened by this version cannot be opened by
  an earlier one), and `docs/status.md` (built, choices, not verified,
  and the line about the two cores being alike).

## Risks, and how each is ruled out

| Risk | How it is ruled out |
|---|---|
| The to-do boards change | The schema adds tables only. Their calls behave as before on a to-do list, and their tests pass untouched. A test opens a library made by the first schema and reads everything back the same |
| A card shows what GitHub never agreed to | The library records a public change only from GitHub's answer |
| Heracles changes issues by itself | A look only reads. Each change is one request for one thing the person did. Nothing that makes something is sent twice |
| The sign-in leaks | Keychain only. Never in the library, a log, a message or an address. Sent to two hosts over TLS, and no redirect elsewhere is followed. Nothing GitHub sends is cached on disk |
| Issue text does something | It is data, shown as plain text. Nothing in it is drawn, fetched or followed. Open on GitHub goes to an address Heracles builds itself |
| GitHub destroys private work | Nothing that happens on GitHub deletes a card |
| A test reaches GitHub or the real keychain | One decision per run. A trial or a test gets no network and no keychain unless it is told to, and then a keychain item of its own |
| An issue filed twice | A request that makes something is never repeated by Heracles |
| GitHub's limits | One request at a time, conditional, a second between changes, waiting when told |
| An old answer undoes a newer change | Requests are in a line, and an answer older than what the library has is ignored |

## Checking it

- **The core's rules**, test first, with made-up answers: the table of
  where a card sits, every row of it; first sight; what each move asks
  for; an answer that disagrees with the move; unknown statuses; pull
  requests left out; the 30 days; the same answer applied twice; an older
  answer ignored; every refused call; the board made once; a library from
  the first schema brought forward intact.
- **The app's rules**, test first, against a transport and a keychain
  that are not the real ones: every ending of the sign-in, slowing down
  when told, refreshing once and storing before use, pages, conditional
  requests, waiting when told, no second sending of a request that makes
  something, the decision of whether a run may talk to GitHub.
- **The fixtures are invented**: owners, repositories, people and text
  that do not exist. None is copied from an answer about a private
  repository.
- **`--snapshot`** draws the board and a card's window from invented
  issues, to be looked at in light and dark.
- **`macos/window-check.sh`**: File has GitHub Issues, choosing it opens
  the one board, and on a library of its own it shows the connecting
  panel and has no network to ask.
- **A trial against GitHub**, by hand, each step with the owner's
  go-ahead: first reading only, then changes in a repository made for the
  purpose, before any real issue is touched. A trial runs on a library of
  its own with a keychain item of its own.

What cannot be checked without a person is written into `docs/status.md`
as not verified, as the project does.

## What the owner does, once

Needed before the first trial against GitHub, not before building starts.

1. Register a GitHub App under the account that publishes Heracles:
   - a name nobody else on GitHub has, up to 34 characters. It is what
     people see when they sign in and beside what Heracles does for them.
     "Heracles" alone cannot be used: an account has that name. "Heracles
     Notes" was free on 2026-11-27;
   - the repository as its homepage, and no callback address;
   - tokens that expire: left on;
   - asking for authorization during installation: off;
   - **Enable Device Flow: on**;
   - webhook: not active;
   - repository permissions: Issues, read and write. Metadata, read only,
     which GitHub adds itself. No others;
   - installable by any account.

   GitHub has no way to register an app without a click in a signed-in
   browser. A link to `https://github.com/settings/apps/new` with
   parameters fills in everything above except Enable Device Flow, which
   is ticked by hand. Registering from a manifest is not used: it makes a
   private key, a client secret and a webhook secret and hands them back.

   No client secret is made. A private key is made only if GitHub will
   not let the app be installed without one. Its documentation asks for
   one only to act as the app itself, which Heracles never does. If one
   has to be made, the file GitHub downloads is deleted at once: whoever
   holds it can act for every installation, and nothing here uses it.
2. The app's Client ID and its public link go into the repository. The
   builder can read both from GitHub's public lookup of an app
   (`GET /apps/<name>`), which also shows its owner, permissions and
   events, to check them against the list above.
3. Say which repository the first trial of changes may use.

The name is hard to change once a version has shipped: the link for
choosing repositories is built from it into every copy of the app.

**Registered on 2026-11-27**, by the owner, from a filled-in link:

| | |
|---|---|
| Name | Heracles Notes |
| Public link | `https://github.com/apps/heracles-notes` |
| Client ID | `Iv23liGJ0qUUlE1FKYHT` |

Read back from GitHub that day: it belongs to the account that publishes
Heracles, it has Issues (read and write) and Metadata (read) and no other
permission, it subscribes to no events, and it answers a request to sign
in by typed code. GitHub gives its details to someone who is not signed
in. Not confirmed from outside: that any account can install it, which
its settings show. Steps 1 and 2 are done. Step 3 is still to come.

## Order of building

Each stage ends with every test passing and something that can be looked
at.

1. **The core.** The schema, the board, the rules, the refusals. No
   network anywhere.
2. **Signing in.** The decision of whether a run may talk to GitHub, the
   sign-in, the keychain store, the client.
3. **A board that reads.** Connecting, the repositories, looking, the
   board, the repository menu, a card's window with its public part read
   only. The first trial against GitHub is here, and can change nothing.
4. **Changes.** Moving, closing and reopening, the title, the description
   and its draft, labels, comments, filing an issue, picking a duplicate.
5. **The rest.** The snapshot, the window check, the documents, and the
   trial of changes.

## Left to the builder

- The tables and their names, and the shape of the calls across the
  binding.
- Whether the new board view shares code with the to-do board's, so long
  as the to-do board's behaviour and tests do not change.
- How an issue that has gone from GitHub is noticed. A full listing of a
  repository's open issues once a run, and one request for each open card
  that is missing from it, would do.
- Whether one request across all repositories (`GET /issues` with
  `filter=all`, which GitHub lists as open to this kind of sign-in) can
  stand in for one request per repository. Try it with the real app
  before relying on it.
- The look: spacing, symbols, how the closed columns are set apart, how a
  waiting card is dimmed. Follow the board that exists.
- The words of every message: plain, saying what happened and what the
  person can do.
- How a trial run is told that it may talk to GitHub (an argument or a
  variable in the environment), and what its keychain item is called.
  The everyday item is used only by the app under its own bundle
  identifier, in a run with no `HERACLES_DATA_DIR`.
- The keychain item's attributes, and what a development build signed ad
  hoc does about the system asking for permission each time it is
  rebuilt.
- Whether GitHub's page can send the person back to Heracles after they
  choose repositories. The app looks again when it comes to the front in
  any case.

## To find out with the real thing

The documentation does not say, and a wrong guess is caught by the rule
that the answer is the truth:

- What GitHub answers when a person who may not set a status asks for
  one: an error, or the issue unchanged.
- Whether the reason of a closed issue can be changed in one request
  where the repository has no statuses, given that `state_reason` is
  "Ignored unless state is changed". If not: two requests, or a refusal
  with a message.
- Whether a version of the app signed with the same identity reads the
  keychain item of the version before it without the system asking.
- Whether GitHub lets the registered app be installed while it has no
  private key.

## Sources

GitHub's documentation, read on 2026-11-27. Each page can be fetched as
Markdown from `https://docs.github.com/api/article/body?pathname=` and
the path.

- `/en/issues/tracking-your-work-with-issues/learning-about-issues/about-issue-statuses`
- `/en/apps/oauth-apps/building-oauth-apps/scopes-for-oauth-apps`
- `/en/rest/issues/issues`, `/en/rest/issues/comments`,
  `/en/rest/issues/labels`, `/en/rest/repos/planning-statuses`
- `/en/rest/apps/installations`
- `/en/rest/authentication/endpoints-available-for-github-app-user-access-tokens`
- `/en/apps/creating-github-apps/authenticating-with-a-github-app/generating-a-user-access-token-for-a-github-app`
- `/en/apps/creating-github-apps/authenticating-with-a-github-app/refreshing-user-access-tokens`
- `/en/apps/creating-github-apps/about-creating-github-apps/best-practices-for-creating-a-github-app`
- `/en/apps/creating-github-apps/registering-a-github-app/registering-a-github-app`
- `/en/apps/sharing-github-apps/registering-a-github-app-using-url-parameters`
- `/en/apps/sharing-github-apps/registering-a-github-app-from-a-manifest`
- `/en/apps/creating-github-apps/authenticating-with-a-github-app/managing-private-keys-for-github-apps`
- `/en/rest/apps/apps`
- `/en/apps/using-github-apps/installing-a-github-app-from-a-third-party`
- `/en/apps/using-github-apps/authorizing-github-apps`
- `/en/rest/using-the-rest-api/rate-limits-for-the-rest-api`
- `/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api`
