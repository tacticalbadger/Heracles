#!/usr/bin/env bash
# Checks what only the running app has, its menu bar and its windows, with
# nothing real in it: a copy of the current build given a bundle identifier
# of its own, and a library in the work folder. Not the real library, not
# the app's own preferences, not the windows it remembers.
#
#   macos/window-check.sh [work-dir]      default: build/window-check
#
# The copy is started with --window-check. It then checks itself
# (macos/Sources/HeraclesApp/WindowCheck.swift), prints one line per check
# and ends: that File has New Window and it opens another window on the
# library, that Format has Divider, and that a task opens in a window of
# its own, one for each task, which follows the task's name and closes when
# the task is deleted or its list goes to the trash. Then that File has
# GitHub Issues, that the library's one GitHub board opens in a window, and
# that this run, being on a library of its own, asks GitHub nothing. Then
# that a row of the sidebar, and a pane and a tab of a window, go where a
# drag puts them: the drag is put to the views that take one. Last, that
# a right-click on a note's text offers Insert Emoji…, that an emoji
# chosen from the panel it opens lands where the click was, and that the
# same panel sets the note's icon. Then tables and files: that Format has
# Table with every table command, that a CSV file is imported as a page
# which opens showing a table, that a cell of it is typed in and a row
# added, and that a file dropped on a section of the sidebar is imported
# into it. Then PDFs: that File has Export PDF…, Note has Make a Page of
# Its Text and Edit has Find in PDF…, that a PDF drawn for the purpose is
# imported and opens showing its pages, that a word is found in it and a
# page made of its text, and that a PDF dropped on a section of the sidebar
# is imported into it. Then the whiteboard: that File has New Whiteboard
# and its two exports, that there is a Whiteboard menu and View has the
# four zooms, that a new whiteboard opens in a pane with its origin in the
# middle, that a card made with the tool is typed in and saved, and that a
# note dropped on the canvas becomes a link. Last, the mind map: that File
# has New Mind Map and its three exports, that the Mind Map menu has its
# items in order, with Relationship on Command-L and Fold on Command-/,
# that Command-D and Command-F are the note's and Find in PDF's with a page
# in the pane and the map's with a map there (read from the rules the menu
# bar follows: the copy is never the active app, and the menu bar takes its
# keys from the key window, which it then has none of), that a new map opens with its
# centre in the middle at its true size and the caret in it, that a centre
# and a topic are typed, saved, found and name the map, and that the map
# goes to an outline and back.
#
# Needs build/Heracles.app (macos/build-app.sh, or a release build). The
# copy's windows show on the screen for a few seconds. It does not take the
# keyboard. Every run removes its work folder and what the copy kept under
# its own bundle identifier in ~/Library (KEEP=1 keeps the work folder).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
APP="$ROOT/build/Heracles.app"
WORK="${1:-$ROOT/build/window-check}"
BUNDLE_ID="com.heracles.notes.native.window-check"
COPY="$WORK/Heracles.app"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

[[ -d "$APP" ]] || fail "no app bundle at build/Heracles.app; run macos/build-app.sh first"

# What the copy keeps outside the work folder, under its own bundle
# identifier: preferences, and the windows it had open. Removed before a
# run, so that nothing an earlier one left decides this one, and after it.
# Only ever for an identifier below the app's own, never for the app's.
forget_copy() {
  [[ "$BUNDLE_ID" == com.heracles.notes.native.?* ]] || return 0
  defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
  rm -f "$HOME/Library/Preferences/$BUNDLE_ID.plist"
  rm -rf "$HOME/Library/Caches/$BUNDLE_ID" "$HOME/Library/HTTPStorages/$BUNDLE_ID" \
    "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"
}

cleanup() {
  pkill -f "$COPY/Contents/MacOS/Heracles" 2>/dev/null || true
  forget_copy
  [[ -n "${KEEP:-}" ]] || rm -rf "$WORK"
}
trap cleanup EXIT

rm -rf "$WORK"
mkdir -p "$WORK"
chmod 700 "$WORK"
forget_copy

step "Making a copy of the build with an identifier of its own"
ditto "$APP" "$COPY"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$COPY/Contents/Info.plist"
# The copy is signed again, since its Info.plist changed: ad hoc is enough
# to run on this Mac.
macos/sign-app.sh "$COPY" - >/dev/null 2>&1
codesign --verify --deep --strict "$COPY" || fail "the copy does not verify after signing"

step "The copy checks its menus and windows"
STATUS=0
# -ApplePersistenceIgnoreState: no windows from an earlier run are put back.
# A library folder or a device named in the caller's shell is not handed on:
# the copy keeps its library in its own data folder alone.
env -u HERACLES_LIBRARY_FOLDER -u HERACLES_DEVICE \
  HERACLES_DATA_DIR="$WORK/library" "$COPY/Contents/MacOS/Heracles" --window-check \
  -ApplePersistenceIgnoreState YES 2>"$WORK/stderr.log" | tee "$WORK/check.log" || STATUS=$?

if [[ "$STATUS" -ne 0 ]] || ! grep -q '^WINDOW CHECK PASSED$' "$WORK/check.log"; then
  sed 's/^/    /' "$WORK/stderr.log" | tail -20 >&2
  KEEP=1
  fail "the window check did not pass (exit $STATUS); the work folder is kept at $WORK"
fi
printf '\nThe window check passed.\n'
