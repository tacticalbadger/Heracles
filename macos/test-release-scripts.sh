#!/bin/sh
# Checks of the release scripts' own safeguards. Needs no build, no
# certificate and no network, and changes nothing outside a temporary
# folder but a stand-in folder and a link under build/, removed again.
#
# Usage: macos/test-release-scripts.sh
#
#   verify-update.sh        accepts an archive only with a signature made
#                           by the key it is given
#   check-build-number.sh   stops a release whose build number is not
#                           higher than the one in the published feed
#   release.sh              stops before building when the update key is
#                           not to be had
#   folder-check.sh         takes no work folder but build/folder-check
#                           or a folder below it
#   window-check.sh and     start their copies with no library folder
#   update-rehearsal.sh     or device from the caller's shell
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
FAILED=0

# expect <what> <wanted exit status> <command…>
# The command's output is left in $WORK/out for a look at what it said.
expect() {
    WHAT=$1
    WANTED=$2
    shift 2
    "$@" >"$WORK/out" 2>&1
    GOT=$?
    if [ "$GOT" = "$WANTED" ]; then
        echo "PASS: $WHAT"
    else
        echo "FAIL: $WHAT (exit $GOT, wanted $WANTED)"
        sed 's/^/      /' "$WORK/out"
        FAILED=1
    fi
}
# said <what> <text>: the last command's output contains the text.
said() {
    if grep -q -F -- "$2" "$WORK/out"; then
        echo "PASS: $1"
    else
        echo "FAIL: $1 (nothing said \"$2\")"
        FAILED=1
    fi
}

echo "== verify-update.sh"
printf 'what an update would be' >"$WORK/archive"
# A key made for this run, a signature of the archive made with it, and
# the public half of a second key that signed nothing.
KEYS=$(
    swift - "$WORK/archive" <<'SWIFT'
import CryptoKit
import Foundation
let key = Curve25519.Signing.PrivateKey()
let stranger = Curve25519.Signing.PrivateKey()
let archive = FileManager.default.contents(atPath: CommandLine.arguments[1])!
print(
    key.publicKey.rawRepresentation.base64EncodedString(),
    try! key.signature(for: archive).base64EncodedString(),
    stranger.publicKey.rawRepresentation.base64EncodedString())
SWIFT
)
# shellcheck disable=SC2086  # three words: the key, the signature, the other key
set -- $KEYS
if [ $# -ne 3 ]; then
    echo "FAIL: could not make a key to test with"
    exit 1
fi
PUBLIC=$1
SIGNATURE=$2
STRANGER=$3

expect "an archive signed with the key is accepted" 0 macos/verify-update.sh "$PUBLIC" "$SIGNATURE" "$WORK/archive"
said "and called valid" "valid"
cp "$WORK/archive" "$WORK/altered"
printf '!' >>"$WORK/altered"
expect "the same signature on an altered archive is refused" 1 macos/verify-update.sh "$PUBLIC" "$SIGNATURE" "$WORK/altered"
expect "a signature made with another key is refused" 1 macos/verify-update.sh "$STRANGER" "$SIGNATURE" "$WORK/archive"
expect "a key that is not a key is refused" 1 macos/verify-update.sh "not-a-key" "$SIGNATURE" "$WORK/archive"
expect "an empty signature is refused" 1 macos/verify-update.sh "$PUBLIC" "" "$WORK/archive"
expect "an archive that is not there is refused" 1 macos/verify-update.sh "$PUBLIC" "$SIGNATURE" "$WORK/missing"

echo "== check-build-number.sh"
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' macos/Info.plist)
# A feed as generate_appcast writes it, as far as the build number goes.
published() {
    cat >"$WORK/feed.xml" <<FEED
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <item>
            <title>9.9.9</title>
            <sparkle:version>$1</sparkle:version>
            <sparkle:shortVersionString>9.9.9</sparkle:shortVersionString>
        </item>
    </channel>
</rss>
FEED
}
published $((BUILD - 1))
expect "a build number above the published one goes on" 0 macos/check-build-number.sh "$WORK/feed.xml"
published "$BUILD"
expect "the published build number again is refused" 1 macos/check-build-number.sh "$WORK/feed.xml"
said "and the refusal says what to change" "CFBundleVersion"
published $((BUILD + 1))
expect "a build number below the published one is refused" 1 macos/check-build-number.sh "$WORK/feed.xml"
published "7b"
expect "a feed whose build number is not a number cannot be judged" 3 macos/check-build-number.sh "$WORK/feed.xml"
: >"$WORK/feed.xml"
expect "an empty feed cannot be judged" 3 macos/check-build-number.sh "$WORK/feed.xml"
expect "a feed file that is not there cannot be judged" 3 macos/check-build-number.sh "$WORK/missing.xml"

echo "== release.sh"
# Without the update key there is nothing to publish, and that has to be
# said before the long build and the wait for Apple, not after. Run with an
# empty environment, so that no notary credentials from the caller's shell
# could carry a release past this point.
expect "a release whose update key cannot be read stops at once" 1 \
    env -i PATH="$PATH" HOME="$HOME" HERACLES_UPDATE_KEY_FILE="$WORK/no-such-key" macos/release.sh
said "and says it is about the update key" "update key"

echo "== folder-check.sh"
# The folder check deletes its work folder before it starts and again when
# it ends, so the only work folder it takes is build/folder-check or a
# folder below it. Asked for any other, it stops before it makes, deletes
# or starts anything.
expect "a work folder outside build/ is refused" 1 macos/folder-check.sh "$WORK/folder-check"
said "and the refusal says which folder it must be" "must be build/folder-check or inside it"
[ ! -e "$WORK/folder-check" ] && echo "PASS: and nothing was made there" || {
    echo "FAIL: the refused work folder was made"
    FAILED=1
}
# A folder under build/ that is not the check's own, standing in for the
# built app: refused, and left as it was. Made only if build/ has no such
# name, and removed afterwards.
mkdir -p build
[ -e build/folder-check ] && HAD_OWN=1 || HAD_OWN=0
STANDIN="build/not-folder-check-$$"
mkdir "$STANDIN" && printf 'kept' >"$STANDIN/inside"
expect "another folder under build/ is refused" 1 macos/folder-check.sh "$STANDIN"
said "and the refusal says which folder it must be" "must be build/folder-check or inside it"
[ "$(cat "$STANDIN/inside" 2>/dev/null)" = kept ] && echo "PASS: and that folder is left as it was" || {
    echo "FAIL: the refused folder under build/ was changed"
    FAILED=1
}
expect "the built app's place is refused" 1 macos/folder-check.sh build/Heracles.app
if [ -d build/Heracles.app ]; then
    [ -f build/Heracles.app/Contents/Info.plist ] && echo "PASS: and the built app is left as it was" || {
        echo "FAIL: the built app was changed"
        FAILED=1
    }
fi
# A link named like a folder below the check's own, leading to the
# stand-in: judged by where it leads, and refused.
mkdir -p build/folder-check
LINK="build/folder-check/link-$$"
ln -s "$ROOT/$STANDIN" "$LINK"
expect "a symbolic link below build/folder-check to another folder is refused" 1 macos/folder-check.sh "$LINK/again"
[ "$(cat "$STANDIN/inside" 2>/dev/null)" = kept ] && echo "PASS: and the folder it leads to is left as it was" || {
    echo "FAIL: the folder the link leads to was changed"
    FAILED=1
}
rm -f "$LINK"
rm -rf "$STANDIN"
[ "$HAD_OWN" = 1 ] || rmdir build/folder-check
expect "a folder below build/folder-check is accepted" 0 env FOLDER_CHECK_JUDGE_ONLY=1 macos/folder-check.sh build/folder-check/again
said "and it is that folder" "build/folder-check/again."
expect "build/folder-check itself is accepted" 0 env FOLDER_CHECK_JUDGE_ONLY=1 macos/folder-check.sh build/folder-check

echo "== window-check.sh and update-rehearsal.sh"
# Since the library folder, a copy started with HERACLES_LIBRARY_FOLDER set
# uses that folder at launch. The two other scripts that start copies clear
# it, and HERACLES_DEVICE, as folder-check.sh does. Read from the scripts:
# running them needs a built app.
for SCRIPT in macos/window-check.sh macos/update-rehearsal.sh; do
    if grep -q -F -- "env -u HERACLES_LIBRARY_FOLDER -u HERACLES_DEVICE" "$SCRIPT"; then
        echo "PASS: $SCRIPT starts its copies with no library folder or device of the caller's"
    else
        echo "FAIL: $SCRIPT may hand its copies the caller's library folder"
        FAILED=1
    fi
done

echo
if [ "$FAILED" = 0 ]; then
    echo "release scripts: every check passed"
else
    echo "release scripts: FAILED"
fi
exit "$FAILED"
