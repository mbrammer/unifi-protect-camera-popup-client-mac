#!/bin/bash
# Puts the LGPL VLCKit build (build-vlckit-lgpl.sh, no GPL modules) where the app's local Swift
# package expects it: Vendor/VLCKitLGPL/VLCKit.xcframework (git-ignored). The build is not in git
# (412 MB incl. dSYM); it is taken from $VLCKIT_LGPL_DIR (default ~/.snackbits/mac/vlckit):
#   VLCKit-3.7.5-lgpl.xcframework/         the build
#   VLCKit-3.7.5-lgpl.xcframework.sha256   sha256 of every file in it
#   VLCKit-3.7.5-source/ + .sha256         the matching source (pack-vlckit-source.sh)
# Each list is pinned by its own sha256 below, and every file is checked against it – in the
# source and again in the copy. Any difference aborts. An up-to-date copy is left as it is.
#
# Usage: fetch-vlckit.sh            installs/checks the xcframework, prints its path
#        fetch-vlckit.sh --source   checks the source archives, prints their directory
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC_DIR="${VLCKIT_LGPL_DIR:-$HOME/.snackbits/mac/vlckit}"
DEST="$(cd "$SCRIPT_DIR/../.." && pwd)/Vendor/VLCKitLGPL/VLCKit.xcframework"

FRAMEWORK_NAME="VLCKit-3.7.5-lgpl.xcframework"
FRAMEWORK_LIST_SHA256="36dca88792dcccf5a6f2bbef006f548fadf6b2199a40ef2e9a51fc388b68bec0"
# The symlinks of the framework bundle (not covered by the sha256 list): path -> target.
FRAMEWORK_LINKS="macos-arm64_x86_64/VLCKit.framework/Headers -> Versions/Current/Headers
macos-arm64_x86_64/VLCKit.framework/Modules -> Versions/Current/Modules
macos-arm64_x86_64/VLCKit.framework/PrivateHeaders -> Versions/Current/PrivateHeaders
macos-arm64_x86_64/VLCKit.framework/Resources -> Versions/Current/Resources
macos-arm64_x86_64/VLCKit.framework/VLCKit -> Versions/Current/VLCKit
macos-arm64_x86_64/VLCKit.framework/Versions/Current -> A"
SOURCE_NAME="VLCKit-3.7.5-source"
SOURCE_LIST_SHA256="93e27b76e20c5085ea834e56fd01ca93140752171233937dc67f32f9a5db9907"

fail() {
    echo "fetch-vlckit: $*" >&2
    exit 1
}

# check_list <list> <pinned sha256>
check_list() {
    [ -f "$1" ] || fail "$1 missing. Copy the LGPL VLCKit build (build-vlckit-lgpl.sh, pack-vlckit-source.sh) to $SRC_DIR or set VLCKIT_LGPL_DIR."
    local actual
    actual="$(shasum -a 256 "$1" | cut -d' ' -f1)"
    [ "$actual" = "$2" ] || fail "$1 has sha256 $actual, expected $2 (fetch-vlckit.sh pins it)."
}

# verify <dir> <list> <name in list>: every listed file matches, nothing else is there.
verify() {
    local dir="$1" list="$2" name="$3"
    [ -d "$dir" ] || return 1
    sed "s|  $name/|  |" "$list" | ( cd "$dir" && shasum -a 256 -c --quiet - ) >&2 || return 1
    local listed present
    listed="$(wc -l < "$list" | tr -d ' ')"
    present="$(find "$dir" -type f | wc -l | tr -d ' ')"
    [ "$listed" = "$present" ] || { echo "fetch-vlckit: $dir has $present files, the list $listed" >&2; return 1; }
    if [ "$name" = "$FRAMEWORK_NAME" ]; then
        local links
        links="$(cd "$dir" && find . -type l | sed 's|^\./||' | LC_ALL=C sort | while IFS= read -r l; do
            echo "$l -> $(readlink "$l")"; done)"
        [ "$links" = "$FRAMEWORK_LINKS" ] || { echo "fetch-vlckit: unexpected symlinks in $dir:" >&2; echo "$links" >&2; return 1; }
    fi
}

if [ "${1:-}" = "--source" ]; then
    check_list "$SRC_DIR/$SOURCE_NAME.sha256" "$SOURCE_LIST_SHA256"
    verify "$SRC_DIR/$SOURCE_NAME" "$SRC_DIR/$SOURCE_NAME.sha256" "$SOURCE_NAME" \
        || fail "$SRC_DIR/$SOURCE_NAME does not match its sha256 list."
    echo "$SRC_DIR/$SOURCE_NAME"
    exit 0
fi
[ -z "${1:-}" ] || fail "unknown option $1 (usage: fetch-vlckit.sh [--source])"

LIST="$SRC_DIR/$FRAMEWORK_NAME.sha256"
check_list "$LIST" "$FRAMEWORK_LIST_SHA256"

if verify "$DEST" "$LIST" "$FRAMEWORK_NAME" 2>/dev/null; then
    echo "fetch-vlckit: up to date: $DEST" >&2
    echo "$DEST"
    exit 0
fi

verify "$SRC_DIR/$FRAMEWORK_NAME" "$LIST" "$FRAMEWORK_NAME" \
    || fail "$SRC_DIR/$FRAMEWORK_NAME does not match its sha256 list."
TMP="$DEST.tmp"
rm -rf "$TMP"
trap 'rm -rf "$TMP"' EXIT
ditto "$SRC_DIR/$FRAMEWORK_NAME" "$TMP"
verify "$TMP" "$LIST" "$FRAMEWORK_NAME" || fail "the copy in $TMP does not match the sha256 list."
rm -rf "$DEST"
mv "$TMP" "$DEST"
echo "fetch-vlckit: installed $DEST" >&2
echo "$DEST"
