# Building Heracles

Heracles is a native Mac app: a Swift interface over a Rust core. It is a
preview, and its current version is the newest on the
[releases page](https://github.com/tacticalbadger/Heracles/releases). For
what works and what has not been checked, see
[`docs/status.md`](./docs/status.md).

## Prerequisites

You need Rust (via [rustup](https://rustup.rs), with the `aarch64-apple-darwin`
and `x86_64-apple-darwin` targets), Xcode, and Git.

```bash
git clone https://github.com/tacticalbadger/Heracles.git
cd Heracles
git config core.hooksPath .githooks
```

The last line turns on the repository's one hook, which stops a commit
that adds a file of more than 10 MB. Git does not turn a clone's hooks on
by itself, so it is done once in each clone.

## Building

```bash
macos/build-app.sh              # universal build → build/Heracles.app
macos/build-app.sh --host-only  # this Mac's processor only, faster
```

The script runs two steps, which you can also run one at a time:

| Step | Command | Produces |
| --- | --- | --- |
| Rust core | `macos/build-core.sh` | `macos/Frameworks/HeraclesCoreFFI.xcframework` and the Swift bindings in `macos/Sources/HeraclesCore/Generated/` |
| App | `swift build --package-path macos` | the `Heracles` executable |

Both outputs are git-ignored. After changing Rust code, run
`macos/build-core.sh` again before building or testing the Swift package.

The app has one dependency that is not built here: Sparkle, which installs
updates. SwiftPM downloads it the first time, at the version pinned in
`macos/Package.swift`, and `build-app.sh` copies it into the bundle.

`build-app.sh` signs the app ad hoc, which runs on the Mac that built it. For
a build to give to someone else, see [Releasing](#releasing).

### Tests

```bash
cargo test                           # the core: storage, documents, search, import
swift test --package-path macos      # the bindings, the app's model, the editor
build/Heracles.app/Contents/MacOS/Heracles --self-test
macos/window-check.sh                # the running app's menus and windows
macos/folder-check.sh                # two copies of the app on one library folder
```

The editor's tests drive the real text views in a window that is never
shown: they type, press Return and Backspace, move with the arrow keys, and
paste, and check what the document holds afterwards.

`--self-test` does the same in the built app against a throwaway library: it
opens a note, types into it, and checks that the edit reaches the core, is
searchable, and survives a save from elsewhere. Then it imports a CSV file
and types in a cell of the table that makes, and imports a PDF it draws
itself: it finds it by a word, shows it in the PDF view, makes a page of
its text, exports it and deletes it. Last it makes a whiteboard, makes a
card on it with the tool, types in the card, sees the board saved and
found by search, moves the card and undoes the move, and exports a PDF
whose text holds what was typed. It prints one line per check and
exits 0 if all pass.

`Heracles --snapshot <folder>` draws the app's window and the editor, filled
with a sample note that has one of every kind of block, into PNG files. It is
a way to look at the interface from a script. It draws the GitHub board too,
from invented issues answered by a stand-in for GitHub, the panel emoji
are chosen from, a note with a table in it (`table`, `table-dark`), and a
PDF note (`pdf`, `pdf-dark`), and a whiteboard in the light, in the dark
with a card being typed in, and at twice its size (`whiteboard`,
`whiteboard-dark`, `whiteboard-zoomed`). PDFKit draws a PDF's pages in tiles that a
picture of a window off the screen does not reach, so the pages in those
two pictures are what the PDF view draws when asked to print, laid over
where it sits.

`macos/window-check.sh` checks what only the running app has: its menu bar
and its windows. It starts a copy of `build/Heracles.app` that has a bundle
identifier and a library of its own, and the copy checks itself: that File
has New Window and it opens another window on the library, that Format has
Divider, and that a task opens in a window of its own, one for each task,
which is called what the task is called and closes when the task is deleted
or its list goes to the trash. Then that File has GitHub Issues, that the
library's one GitHub board opens in a window, and that the copy, being on a
library of its own, asks GitHub nothing. Then it drags: rows in the
sidebar, and a pane and a tab among the panes, by putting a drag to the
views that take one, and it checks where each thing ended up. Last it puts
a right-click to a note's text, chooses Insert Emoji… and an emoji from the
panel that opens, and checks where it landed, and sets the note's icon
from the same panel. Then it reads Format ▸ Table off the menu bar, imports
a CSV file and types in a cell of the table that opens, and puts a file to
the sidebar as a drop. Last, PDFs: it reads their three commands off the
menu bar, imports a PDF, finds a word in it, makes a page of its text, and
drops another on the sidebar. Then the whiteboard: it reads its menus
off the menu bar, makes one, makes a card with the tool and types in it,
duplicates the card, and puts a note to the canvas as a drop. This check
found that a new board opened at a corner of its canvas, which no test
had: in the app a board is given its document before its pane has a
window. Whether a menu item can be chosen is not
asked of the menu bar: the copy is never the app in front, so every item
that follows the front window is greyed in it. The copy's windows show on
the screen for a few seconds. It does not take the keyboard, and the app refuses
`--window-check` anywhere but in such a copy.

`macos/folder-check.sh` is two Macs on one machine. It copies
`build/Heracles.app` into its work folder with a bundle identifier of its
own, signs the copy, and starts it twice, each with a library of its own
and both pointed at one library folder, named as two Macs with
`HERACLES_DEVICE` ("Study MacBook" and "Kitchen MacBook"). The first
writes its library to the folder; the second, whose library was never
used, starts once the file is there and takes it. Then they take turns
through files in the work folder, each step within a minute: a page made
on one reaches the other; an edit made on the other comes back; a page
changed on both within a second is kept twice; two tasks of one list are
ticked one on each; a section deleted for good on one while a page in it
is edited on the other comes back holding it; a picture travels; and a
page made as the second copy quits reaches the first. The first then
checks its database with SQLite's integrity and foreign key checks, and a
third start, on the second's library with no folder, finds the page it
made as it quit and checks that database too. It prints
`FOLDER CHECK PASSED` and exits 0; on a failure it prints what each copy said and
exits 1. The work folder is `build/folder-check/`, or one named as the
argument, which must be `build/folder-check` or a folder inside it. With
`FOLDER_CHECK_JUDGE_ONLY=1` the script only says which work folder it
would use, and starts nothing. A run that passes removes it
(`KEEP=1` keeps it), one that fails keeps it for reading, and either way
what the copy kept under its own identifier in `~/Library` is removed.
Neither copy takes the keyboard, and the app refuses `--folder-check`
without `HERACLES_DATA_DIR`, in a copy without an identifier of its own,
or with folders outside the work folder. It uses no service: an ordinary
folder is what it tries.

The core's tests of the library folder are `core/tests/folder_*.rs`, and
the app's are the `LibraryFolder…Tests` suites. Each works in throwaway
folders, with invented Macs, a stand-in Trash, a stand-in clock and a
stand-in for iCloud's hidden versions.

The readers of Word, Excel and CSV files are tested against files the tests
make themselves (`core/tests/support/office.rs` writes a zip, and the
smallest workbook and document that are still one). No file from Word or
Excel is in the repository. The PDFs the app's tests read and show are
drawn by the app itself (`SamplePDF.swift`), and the core, which reads no
PDF, is tested with a PDF's first bytes.

One test measures instead of checking a rule: `EditorTableLimitTests` opens
a page holding a table of 10,000 cells, which is the most an import puts on
a page, and times a save and the keys typed in it. It prints the numbers.
Built for testing it only guards against something going badly wrong. To see
what the app does, run it built for release:

```bash
swift test -c release -Xswiftc -enable-testing --package-path macos --filter EditorTableLimitTests
```

The limit is `PAGE_CELLS` in `core/src/doc/table.rs`. The sentence a page
shows when a sheet is cut is made from it.

`WhiteboardLimitTests` does it for a whiteboard of 200 cards, 50 arrows
and 500 strokes: how long it takes to open, to save, to follow a dragged
card and to answer a key in a card.

`PDFTextLimitTests` does the same for the largest page a PDF's text can
make, 200 of its pages and 1 MB as stored, in seven shapes of text from a
book's long lines to an index's short ones, and is run the same way with its
name in place of the other.

`LibraryFolderLimitTests` does it for a round of the library folder with
nothing to do, on a library of 2,000 pages: how long the main thread is
held. The core's half of that measure, the stamp, the join and the
library file, is `core/tests/folder_size.rs`, which is ignored by a plain
`cargo test`:

```bash
cargo test --release --test folder_size -- --ignored --nocapture
```

The app's half runs only with `HERACLES_MEASURE=1`; in the ordinary suite
it is skipped:

```bash
HERACLES_MEASURE=1 swift test -c release -Xswiftc -enable-testing --package-path macos --filter LibraryFolderLimitTests
```

Two more checks belong to releases and are described under
[Releasing](#releasing): `macos/test-release-scripts.sh`
and `macos/update-rehearsal.sh`.

### The list of emoji

The emoji the app offers are Unicode's own list, kept in the core as
`core/src/emoji/data.tsv`. A script writes that file from three of
Unicode's, which are not kept in this repository. In a folder outside it:

```bash
curl -fsSLO https://unicode.org/Public/emoji/latest/emoji-test.txt
curl -fsSL -o annotations.xml https://raw.githubusercontent.com/unicode-org/cldr/release-49/common/annotations/en.xml
curl -fsSL -o derived.xml https://raw.githubusercontent.com/unicode-org/cldr/release-49/common/annotationsDerived/en.xml
python3 /path/to/Heracles/tools/emoji/generate.py emoji-test.txt annotations.xml derived.xml release-49 \
    > /path/to/Heracles/core/src/emoji/data.tsv
```

`emoji-test.txt` is the list: every emoji, its group, its name, and the
Emoji version it came in with. The two CLDR files give the other words each
is found by. Run the script again when Unicode publishes a new version,
with the CLDR release of the same season, then `cargo test --test emoji`:
the tests count what the file holds against what Unicode listed, and check
that every skin tone found the emoji it belongs to. The script stops, and
says why, where the list has taken a shape it does not expect.

The data is Unicode's, under the Unicode License v3. Its notice is beside
the data (`core/src/emoji/UNICODE-LICENSE.txt`), and `build-app.sh` copies
it into the app. If Unicode's `license.txt` changes, replace that file.

Nothing in the Mac app changes with the list. It asks the emoji font which
emoji it can draw and leaves out the rest, so a list newer than the system
shows no empty boxes.

### The app icon

The icon is a notebook page with a heading, a checklist and lines of text.
Its source is `macos/Icon/Heracles.icon`, an Icon Composer document: a
background, the page, and what is written on the page, as SVG layers, each
with its colours for the light and the dark style. Open it in Icon Composer,
which comes with Xcode, or edit `icon.json` and the SVG files in `Assets/` by
hand. Then compile it:

```bash
macos/make-icon.sh
```

This needs Xcode 26 or later. It writes three files into `macos/Icon/`. All
three are kept in the repository, so building the app does not need the
script.

| File | What it is |
| --- | --- |
| `Assets.car` | The layered icon, which macOS 26 and later draw in their light, dark, clear and tinted styles. It also holds pictures of the icon for macOS 14 and 15. |
| `Heracles.icns` | The plain icon file, for whatever still asks for one |
| `Heracles.png` | A picture of the icon, shown in the README |

`build-app.sh` copies the first two into the app, and `--self-test` checks
that they arrived.

## Releasing

```bash
macos/release.sh                  # build, sign, notarize, staple, make the disk image and the feed
macos/release.sh --skip-notarize  # stop after signing
macos/update-rehearsal.sh         # rehearse an update with the build just made
macos/publish.sh --check          # every check before publishing, and nothing else
macos/publish.sh                  # publish it on GitHub
```

`release.sh` builds the universal app, signs it with the Developer ID
certificate under the hardened runtime, runs the signed app's self-test, has
Apple notarize it, and staples the ticket. It then puts the app in a disk
image beside a link to the Applications folder, signs the image, and has
Apple notarize that too. Last, it signs the zip with the update key and
writes the update feed. The result, in `build/`:

| File | What it is |
| --- | --- |
| `Heracles.app` | The app |
| `Heracles-<version>-mac.dmg` | The disk image people download |
| `Heracles-<version>-mac.zip` | The same app, zipped. Installed copies download this one when they update |
| `appcast.xml` | The update feed: which version is the newest, where its zip is, and the signatures |

The image is a plain one: it opens as a window with the app and the
Applications folder in it, with no background picture or arranged icons.

The app needs no hardened-runtime exceptions and has no entitlements file.
It is one executable with the Rust core linked into it, plus Sparkle's
framework and its two helper programs, and it runs no JavaScript. The
script checks every executable in the bundle for a secure timestamp, the
hardened runtime, no entitlements, and no file path from the Mac it was
built on.

The signing certificate is found in the keychain: the first Developer ID
Application certificate there. Set `CODESIGN_IDENTITY` to a name or a SHA-1
to use a different one.

Notarizing needs credentials. An App Store Connect API key:

```bash
export APPLE_API_KEY=/path/to/AuthKey_XXXXXXXXXX.p8
export APPLE_API_KEY_ID=XXXXXXXXXX
export APPLE_API_ISSUER=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
macos/release.sh
```

An Apple ID with an app-specific password, made at account.apple.com, works
too:

```bash
export APPLE_ID=you@example.com
export APPLE_APP_SPECIFIC_PASSWORD=xxxx-xxxx-xxxx-xxxx
macos/release.sh
```

Or save either kind once with `xcrun notarytool store-credentials heracles`
and run `NOTARY_PROFILE=heracles macos/release.sh`.

The script checks the credentials with Apple before it builds, so a missing
or mistyped one fails at once.

To publish a version:

1. In `macos/Info.plist`, set `CFBundleShortVersionString` and raise
   `CFBundleVersion`, the build number. Add a section for the version to
   `CHANGELOG.md`, and write `docs/release-notes/<version>.md`: a few
   Markdown bullets, which the update window shows and the release page
   repeats.
2. Commit, and push the branch.
3. Run `macos/release.sh`.
4. Run `macos/update-rehearsal.sh`.
5. Run `macos/publish.sh`. It needs the GitHub CLI, signed in.

The build number matters as much as the version. Sparkle compares build
numbers to decide whether an update is newer, so a release that keeps the
old number is never offered to anyone. `release.sh` reads the published
feed first and stops if the number has not gone up.

`publish.sh` tags the commit, creates the release **as a draft**, attaches
the disk image, the zip and the feed, reads their sizes and SHA-256 back
from GitHub, and only then publishes the release as the latest one. The
order matters. This repository has immutable releases turned on: once a
release is published, files cannot be added to it, replaced or removed, and
its tag name can never be used again, even if the release is deleted. 0.2.0
was published before its file was attached, which is why the first preview
was 0.2.1.

Before it tags anything, `publish.sh` refuses a build that is not notarized,
a feed that was written for a different zip or build number, a zip whose
signature does not verify against the update key, uncommitted changes, and
a commit that is not on GitHub. Afterwards it checks that the address
installed copies read serves the new feed.

Releases before 0.4.0 are no longer published. Their pages were deleted on
2026-11-24, because those builds held file paths from the Mac they were made
on, and a published release here cannot have its files replaced. `release.sh`
checks every build for such paths now. 0.4.0 is the first release with a
feed, and the first that updates itself. The version numbers 0.2.0 to 0.3.3
cannot be used again.

### Updates

The app updates itself with [Sparkle](https://sparkle-project.org). Once a
day, and from **Heracles ▸ Check for Updates…**, it reads

```
https://github.com/tacticalbadger/Heracles/releases/latest/download/appcast.xml
```

which GitHub serves from the newest release, so there is no server to run.
If the feed names a build newer than the one running, the app shows the
release notes and, when the user agrees, downloads the zip, checks it, and
replaces itself when it quits. Quitting to install goes through the app's
ordinary quit, which waits for every editor to save.

Three things follow from that address being built into every copy:

- **Every release must carry the feed, and must be the latest release.** A
  release without `appcast.xml`, or one marked as a pre-release, stops
  updates for everyone until the next good one, and nothing reports it.
  `publish.sh` exists to make that mistake impossible.
- **The repository cannot be renamed or moved** without first shipping a
  build that knows the new address. Until then GitHub's redirect is all that
  keeps installed copies updating.
- **Versions before 0.4.0 have no updater.** They have to be replaced by
  hand once.

The release notes in the feed are Markdown, which Sparkle draws in a text
view. It shows HTML notes in a web view, and the app has none, so
`release.sh` refuses a feed whose notes are anything else.

A run started for a trial or a test does not look for updates: a library
named with `HERACLES_DATA_DIR`, `--self-test` and `--snapshot`. Otherwise a
trial copy would be offered the published app.

### The update key

An update is installed only if the feed and the zip both carry a signature
made with the update key. Its public half is in `macos/update-config.sh` and
so in every copy of the app. Its private half is in the login keychain of
the Mac that makes releases, under the account `heracles-update-key`, and
nowhere else: not in the repository and not in any file a script writes.
Whoever controls the GitHub account can therefore withhold an update, and
cannot supply one.

Sparkle's tools manage the key. SwiftPM unpacks them into
`macos/.build/artifacts/sparkle/Sparkle/bin`:

```bash
generate_keys --account heracles-update-key -p          # show the public half
generate_keys --account heracles-update-key -x <file>   # write the private half to a file
generate_keys --account heracles-update-key -f <file>   # take it from a file, on another Mac
```

- **Keep a copy of the private half somewhere safe**, such as a password
  manager: export it with `-x`, store the file's contents, and delete the
  file. If the key is lost, installed copies stop taking updates.
- A second Mac cannot make a release until the key has been brought over
  with `-x` and `-f`. `release.sh` compares the keychain's key with the one
  in `update-config.sh` and stops on a difference. `HERACLES_UPDATE_KEY_FILE`
  names a file that holds the key, for a Mac whose keychain should not.
- The first time `release.sh` signs with the key on a Mac, macOS asks
  whether `generate_appcast` may use it. Choose Always Allow, or an
  unattended release waits on that question.
- This is Heracles' own key. Toolbox, the owner's other app that updates
  the same way, has a different one.

Sparkle keeps two provisions for a developer who has lost the key, and they
are part of what the key protects. A copy that has seen no properly signed
feed for 20 days reads a badly signed one after all, with restrictions: no
notes, no links, and nothing downloaded before the user agrees. And an
archive that fails the key is still taken if the file itself is signed with
the app's Developer ID, which a disk image can be and a zip cannot. So the
Developer ID certificate's private key is a second key to updates, and
deserves the same care. Both rules were read from Sparkle 2.10.1's source
for Toolbox and are written up in that project's security review, in the
addendum on updates over the air. Do not restate them from memory.

### Checking updates without a release

```bash
macos/test-release-scripts.sh   # a few seconds; no build needed
macos/update-rehearsal.sh       # a few minutes; needs build/Heracles.app
```

`test-release-scripts.sh` checks the two safeguards that the release
scripts lean on: that `verify-update.sh` accepts a file only with a
signature made by the key it is given, and that `check-build-number.sh`
stops a build number that has not gone up.

`update-rehearsal.sh` rehearses a whole update with nothing real in it. It
makes a key for the run, two copies of the current build that claim to be
versions 9.9.1 and 9.9.2 under a bundle identifier of their own, a library
in its work folder, and a feed served from this Mac. It passes only if:

0. a copy with a library of its own and no feed named does not look at all,
   and its two menu items for updates are greyed out;
1. the old copy finds the new one, verifies it, and is the new version on
   disk once it has quit;
2. the updated copy is then offered nothing, its Check for Updates… item
   can be chosen, and Check for Updates Automatically is ticked;
3. a zip altered after signing is refused, for that reason;
4. a feed altered after signing is refused, for that reason, with nothing
   downloaded;
5. the same feed, 21 days on, is read under Sparkle's 20-day rule and still
   gets nothing downloaded.

The menu items are read the way the menu draws them. SwiftUI brings a
menu's items up to date when the menu is about to open, not when what they
show changes, so the copy tells its menu that first; looked at without it,
the items are as they were at launch, before the updater had started.

The copies start behind whatever is in front, though a window of theirs may
show. The run touches neither the real update key nor GitHub nor the real
library, and removes what its copies kept in `~/Library`.

## The GitHub board

The app signs people in as an app registered on GitHub,
[Heracles Notes](https://github.com/apps/heracles-notes).
`macos/github-config.sh` holds its Client ID and its name in GitHub's
addresses, `macos/build-app.sh` writes both into the bundle's Info.plist, and
`macos/release.sh` stops if a release build lacks them. Both are public, and
there is nothing secret to set up: a sign-in is a code typed at github.com,
which needs the Client ID alone. The registered app has no client secret.

Do not rename the app on GitHub once a version with the board has shipped.
The link for choosing repositories is built from its name into every copy.

Whether a run talks to GitHub is decided once, at launch
(`GitHubPolicy.swift`):

| Run | GitHub |
|---|---|
| The app, under its own bundle identifier | Connects. Its sign-in is the keychain item `com.heracles.notes.native.github` |
| A library named in `HERACLES_DATA_DIR` | Does not connect |
| The same, with `HERACLES_GITHUB=trial` | Connects, with a keychain item of its own: `com.heracles.notes.native.github.trial` |
| `--self-test`, `--snapshot`, `--window-check` | Do not connect, whatever else is set |
| A bundle without the two settings, or a bare executable | Does not connect, and the board says why |

To try the board against GitHub without touching your library or the
everyday sign-in:

```bash
HERACLES_DATA_DIR=/tmp/heracles-trial HERACLES_GITHUB=trial build/Heracles.app/Contents/MacOS/Heracles
```

A build signed ad hoc is a different program to the keychain each time it is
rebuilt, so macOS asks before a new build may read the trial sign-in.

No test reaches GitHub or the keychain. The core's tests apply invented
answers (`core/tests/github_*.rs`). The app's use a network, a clock and a
keychain that are not the real ones (`macos/Tests/HeraclesAppTests/GitHub*`).

## Trying it without touching your library

By default the app uses `~/Library/Application Support/Heracles/`. If the
original Heracles app (version 0.1) left a library there, `heracles.sqlite`,
the first launch imports it into a new `heracles.db`. The old database is
backed up and never modified. To use a different folder:

```bash
HERACLES_DATA_DIR=/tmp/heracles-trial build/Heracles.app/Contents/MacOS/Heracles
```

Such a run uses no library folder, whatever the preferences say. Two more
settings make it use one, and let one machine stand for two Macs:

| Setting | What it does |
|---|---|
| `HERACLES_LIBRARY_FOLDER` | The library folder this run uses, and the only one it can use. At launch the run applies the choosing table to it, as **File ▸ Library Location…** would. Without `HERACLES_DATA_DIR` it is ignored |
| `HERACLES_DEVICE` | Which Mac this run says it is, as a hardware id and a name with a bar between them, for example `trial-a` and `Study MacBook` (see below). The name is what a copy kept twice is titled with. Without it a run is this Mac, by its own hardware id and name |

```bash
HERACLES_DATA_DIR=/tmp/trial-a HERACLES_LIBRARY_FOLDER=/tmp/trial-folder HERACLES_DEVICE='trial-a|Study MacBook' build/Heracles.app/Contents/MacOS/Heracles
HERACLES_DATA_DIR=/tmp/trial-b HERACLES_LIBRARY_FOLDER=/tmp/trial-folder HERACLES_DEVICE='trial-b|Kitchen MacBook' build/Heracles.app/Contents/MacOS/Heracles
```

## If `xcodebuild` or `swift test` cannot find Xcode

When the command line tools are selected instead of Xcode, the build scripts
find `/Applications/Xcode.app` by themselves. For commands you run directly,
either select Xcode once with `sudo xcode-select -s /Applications/Xcode.app`,
or prefix the command:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path macos
```
