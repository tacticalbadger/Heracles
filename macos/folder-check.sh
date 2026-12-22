#!/usr/bin/env bash
# Two real copies of the app on one library folder, with nothing real in
# it: a copy of the current build given a bundle identifier of its own,
# started twice, each with a library of its own and the same throwaway
# library folder. Not the real library, not the app's own preferences, not
# a folder of the person's, not iCloud.
#
#   macos/folder-check.sh [work-dir]      default: build/folder-check
#
# The work folder must be inside build/. Everything the check uses is in
# it: both data folders, the library folder, the files the two copies take
# turns through, and their logs. Copy A ("Study MacBook") starts first and
# writes its library to the folder; copy B ("Kitchen MacBook"), whose
# library was never used, starts once the folder holds that file, and takes
# it. Each is started with --folder-check (macos/Sources/HeraclesApp/
# FolderCheck.swift) and works the app's own model, each step within a
# minute:
#   1. A makes a page "Garden plan" with text; B waits until it has it, by itself.
#   2. B edits it; A waits until it has B's text.
#   3. Both edit it within one second of a signal; both wait until each has
#      two notes, one titled "Garden plan (from …)", holding both texts
#      between them.
#   4. A makes a list and two tasks; B ticks one while A ticks the other,
#      on a signal; both wait until both are ticked and there is one list.
#   5. A deletes a section for good while B edits a page in it, on a
#      signal; both wait until both have the section back holding that page.
#   6. A stores a picture in a page; B waits until imagePath gives a file.
#   7. B quits by the app's own quit path with a page made in the same
#      run-loop turn; A waits until it has that page.
# Then A checks its database with PRAGMA integrity_check and
# foreign_key_check, and a third start of the copy, on B's library and with
# no folder, finds the page B made as it quit and checks B's database.
#
# Needs build/Heracles.app (macos/build-app.sh). The copies' windows show on
# the screen, behind whatever is in front; neither takes the keyboard. A run
# that passes removes its work folder (KEEP=1 keeps it), one that fails keeps
# it for reading; either way what the copy kept under its own bundle
# identifier in ~/Library is removed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
APP="$ROOT/build/Heracles.app"
WORK="${1:-$ROOT/build/folder-check}"
BUNDLE_ID="com.heracles.notes.native.folder-check"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
step() { printf '\n==> %s\n' "$*"; }

# The work folder, as an absolute path, and inside build/: nothing outside
# it is ever touched. It is judged before anything is made.
case "$WORK" in /*) ;; *) WORK="$PWD/$WORK" ;; esac
WORK="${WORK%/}"
case "$WORK/" in */../* | */./* | *//*) fail "the work folder must be named without . , .. or //: $WORK" ;; esac
case "$WORK" in
  "$ROOT/build/"?*) ;;
  *) fail "the work folder must be inside build/: $WORK is not" ;;
esac

[[ -d "$APP" ]] || fail "no app bundle at build/Heracles.app; run macos/build-app.sh first"

COPY="$WORK/Heracles.app"
EXE="$COPY/Contents/MacOS/Heracles"
FOLDER="$WORK/library"
PIDS=()

# What the copy keeps outside the work folder, under its own bundle
# identifier. Only ever for an identifier below the app's own.
forget_copy() {
  [[ "$BUNDLE_ID" == com.heracles.notes.native.?* ]] || return 0
  defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
  rm -f "$HOME/Library/Preferences/$BUNDLE_ID.plist"
  rm -rf "$HOME/Library/Caches/$BUNDLE_ID" "$HOME/Library/HTTPStorages/$BUNDLE_ID" \
    "$HOME/Library/Saved Application State/$BUNDLE_ID.savedState"
}

cleanup() {
  for pid in ${PIDS[@]+"${PIDS[@]}"}; do kill "$pid" 2>/dev/null || true; done
  forget_copy
  [[ -n "${KEEP:-}" ]] || rm -rf "$WORK"
}
trap cleanup EXIT

# Say what each copy said, and stop, keeping the work folder.
failed() {
  for role in a b check; do
    if [[ -s "$WORK/$role.log" ]]; then
      printf '\n    copy %s said:\n' "$role" >&2
      sed 's/^/    /' "$WORK/$role.log" >&2
    fi
    if [[ -s "$WORK/$role.err" ]]; then
      printf '    and on its standard error, last:\n' >&2
      tail -10 "$WORK/$role.err" | sed 's/^/      /' >&2
    fi
  done
  KEEP=1
  fail "$* (the work folder is kept at $WORK)"
}

# start <role> <data folder> <device> [library folder]
start() {
  local role=$1 data=$2 device=$3 folder=${4:-}
  # HERACLES_GITHUB is left out, so a run on a library of its own does not
  # connect to GitHub; -ApplePersistenceIgnoreState: no windows from an
  # earlier run are put back.
  local given=(HERACLES_DATA_DIR="$data" HERACLES_DEVICE="$device")
  if [[ -n "$folder" ]]; then given+=(HERACLES_LIBRARY_FOLDER="$folder"); fi
  env -u HERACLES_GITHUB -u HERACLES_LIBRARY_FOLDER "${given[@]}" \
    "$EXE" --folder-check "$role" "$WORK" -ApplePersistenceIgnoreState YES \
    >"$WORK/$role.log" 2>"$WORK/$role.err" &
  PIDS+=($!)
}

# wait_for <pid> <seconds>: its exit status, or 124 if it is still running then.
wait_for() {
  local pid=$1 seconds=$2 waited=0
  while kill -0 "$pid" 2>/dev/null; do
    if (( waited >= seconds * 10 )); then return 124; fi
    sleep 0.1
    waited=$((waited + 1))
  done
  local status=0
  wait "$pid" || status=$?
  return "$status"
}

rm -rf "$WORK"
mkdir -p "$WORK" "$FOLDER" "$WORK/a-data" "$WORK/b-data"
chmod 700 "$WORK"
forget_copy

step "Making a copy of the build with an identifier of its own"
ditto "$APP" "$COPY"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$COPY/Contents/Info.plist"
macos/sign-app.sh "$COPY" - >/dev/null 2>&1
codesign --verify --deep --strict "$COPY" || fail "the copy does not verify after signing"

step "Copy A starts, and writes its library to the folder"
STARTED=$SECONDS
start a "$WORK/a-data" "check-a|Study MacBook" "$FOLDER"
A=${PIDS[0]}
waited=0
until [[ -f "$FOLDER/library.heracles" ]]; do
  kill -0 "$A" 2>/dev/null || failed "launch, copy a: it ended before the folder held a library file"
  (( waited < 600 )) || failed "launch, copy a: waited 60 s for library.heracles in the folder; saw: $(ls -A "$FOLDER" | tr '\n' ' ')"
  sleep 0.1
  waited=$((waited + 1))
done
printf 'The folder holds library.heracles after %d s.\n' $((SECONDS - STARTED))

step "Copy B starts, takes the folder's library, and the two take turns"
start b "$WORK/b-data" "check-b|Kitchen MacBook" "$FOLDER"
B=${PIDS[1]}
# Seven steps of at most a minute each, and the turns between them.
STATUS_B=0
wait_for "$B" 900 || STATUS_B=$?
STATUS_A=0
wait_for "$A" 120 || STATUS_A=$?
sed 's/^/    /' "$WORK/a.log"
sed 's/^/    /' "$WORK/b.log"
(( STATUS_A != 124 )) || failed "copy a was still running after the steps' time"
(( STATUS_B != 124 )) || failed "copy b was still running after the steps' time"
grep -q '^\[a .*COPY A PASSED$' "$WORK/a.log" && (( STATUS_A == 0 )) || failed "copy a did not pass (exit $STATUS_A)"
grep -q '^\[b .*COPY B PASSED$' "$WORK/b.log" && (( STATUS_B == 0 )) || failed "copy b did not pass, or did not quit cleanly (exit $STATUS_B)"

step "B's library, opened again with no folder, after B quit"
start check "$WORK/b-data" "check-b|Kitchen MacBook"
STATUS_CHECK=0
wait_for "${PIDS[2]}" 120 || STATUS_CHECK=$?
sed 's/^/    /' "$WORK/check.log"
grep -q 'COPY B AFTER QUITTING PASSED$' "$WORK/check.log" && (( STATUS_CHECK == 0 )) ||
  failed "B's library after quitting did not pass (exit $STATUS_CHECK)"

printf '\nFOLDER CHECK PASSED\n'
