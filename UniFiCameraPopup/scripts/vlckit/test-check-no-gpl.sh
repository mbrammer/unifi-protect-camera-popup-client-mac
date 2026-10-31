#!/bin/bash
# Self-test for check-no-gpl.sh: builds tiny universal dylibs that carry one
# GPL marker each (plugin name, symbol, string) and expects the check to fail
# on each of them and to pass on a clean one.
#
# Usage: test-check-no-gpl.sh [real VLCKit to expect FAIL] [real VLCKit to expect OK]
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CHECK="$SCRIPT_DIR/check-no-gpl.sh"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAILS=0

fixture() {
    local name="$1" code="$2"
    printf '%s\n' "$code" > "$TMP/$name.c"
    clang -dynamiclib -arch arm64 -arch x86_64 -o "$TMP/$name.dylib" "$TMP/$name.c"
    echo "$TMP/$name.dylib"
}

expect() {
    local want="$1" label="$2" target="$3" got=0
    "$CHECK" "$target" > "$TMP/out" 2>&1 || got=$?
    if [ "$want" = ok ] && [ "$got" -eq 0 ]; then
        PASS=$((PASS + 1)); echo "ok   - $label"
    elif [ "$want" = fail ] && [ "$got" -eq 1 ]; then
        PASS=$((PASS + 1)); echo "ok   - $label ($(grep -c '^GPL:' "$TMP/out") finding(s))"
    else
        FAILS=$((FAILS + 1)); echo "FAIL - $label (exit $got)"; sed 's/^/       /' "$TMP/out"
    fi
}

CLEAN='int vlc_entry__codec_avcodec_libavcodec(void) { return 0; }
const char *lic(void) { return "libavcodec license: LGPL version 2.1 or later"; }
const char *x264sei(void) { return "x264 - core %d"; }'

expect ok   "clean plugin, LGPL FFmpeg, FFmpeg x264 SEI string" "$(fixture clean "$CLEAN")"
expect fail "GPL plugin name" "$(fixture plugin "$CLEAN
int vlc_entry__codec_x264(void) { return 0; }")"
expect fail "plugin not in allow list" "$(fixture unknown "$CLEAN
int vlc_entry__codec_somethingnew(void) { return 0; }")"
expect fail "x264 encoder symbol" "$(fixture x264 "$CLEAN
int x264_encoder_open_164(void) { return 0; }")"
expect fail "libpostproc symbol" "$(fixture pp "$CLEAN
int pp_postprocess(void) { return 0; }")"
expect fail "faad2 symbol" "$(fixture faad "$CLEAN
int NeAACDecOpen(void) { return 0; }")"
expect fail "VLC GPL license macro" "$(fixture macro "$CLEAN
const char *l2(void) { return \"Licensed under the terms of the GNU General Public License, version 2 or later.\"; }")"
expect fail "GPL FFmpeg" "$(fixture ffgpl "$CLEAN
const char *l3(void) { return \"libavcodec license: GPL version 2 or later\"; }")"
expect fail "x264 encoder banner" "$(fixture banner "$CLEAN
const char *b(void) { return \"x264 - core %d%s - H.264/MPEG-4 AVC codec - Copyleft 2003-2024\"; }")"
expect fail "no VLC plugins at all" "$(fixture empty 'int nothing(void) { return 0; }')"

# A framework inside an app whose name has spaces ("UniFi Camera Popup.app"), as build-release.sh checks it.
FW="$TMP/With Space.app/Contents/Frameworks/VLCKit.framework"
mkdir -p "$FW"
cp "$(fixture spaced "$CLEAN
int vlc_entry__codec_x264(void) { return 0; }")" "$FW/VLCKit"
expect fail "framework in a path with spaces" "$FW"

[ -n "${1:-}" ] && expect fail "real build expected to fail: $1" "$1"
[ -n "${2:-}" ] && expect ok "real build expected to pass: $2" "$2"

echo "$PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
