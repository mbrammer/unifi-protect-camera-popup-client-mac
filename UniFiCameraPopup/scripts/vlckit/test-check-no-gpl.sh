#!/bin/bash
# Self-test for check-no-gpl.sh: builds tiny universal dylibs that carry one
# GPL marker each (plugin name, symbol, string) and expects the check to fail
# on each of them and to pass on a clean one.
#
# Usage: test-check-no-gpl.sh [real VLCKit to expect FAIL] [real VLCKit to expect OK]
#                             [source pack to expect FAIL] [source pack to expect OK]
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
    local want="$1" label="$2" got=0
    shift 2
    "$CHECK" "$@" > "$TMP/out" 2>&1 || got=$?
    if [ "$want" = ok ] && [ "$got" -eq 0 ]; then
        PASS=$((PASS + 1)); echo "ok   - $label"
    elif [ "$want" = fail ] && [ "$got" -eq 1 ]; then
        PASS=$((PASS + 1)); echo "ok   - $label ($(grep -c '^GPL' "$TMP/out") finding(s))"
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
# Heuristic only: a real build drops this string (avcodec_license() is unused), so
# this fixture shows the regex works, not that a GPL FFmpeg would be caught by it.
expect fail "FFmpeg GPL license string (heuristic, unstripped binaries only)" "$(fixture ffgpl "$CLEAN
const char *l3(void) { return \"libavcodec license: GPL version 2 or later\"; }")"
expect fail "libzvbi plugin" "$(fixture zvbiplugin "$CLEAN
int vlc_entry__codec_libzvbi(void) { return 0; }")"
expect fail "libzvbi GPL-2 symbol (pdc.c)" "$(fixture zvbi "$CLEAN
int vbi_decode_vps_pdc(void) { return 0; }")"
expect fail "FFmpeg GPL filter symbol" "$(fixture ffvf "$CLEAN
int ff_vf_hqdn3d;")"
expect fail "FFmpeg GPL aarch64 crc32 symbol" "$(fixture ffcrc "$CLEAN
int ff_crc32_aarch64(void) { return 0; }")"
expect ok   "FFmpeg LGPL symbol with a similar name" "$(fixture fflgpl "$CLEAN
int ff_vf_eq2_lgpl_lookalike;
int ff_crc32_generic(void) { return 0; }")"
expect fail "x264 encoder banner" "$(fixture banner "$CLEAN
const char *b(void) { return \"x264 - core %d%s - H.264/MPEG-4 AVC codec - Copyleft 2003-2024\"; }")"
expect fail "no VLC plugins at all" "$(fixture empty 'int nothing(void) { return 0; }')"

# A framework inside an app whose name has spaces ("UniFi Camera Popup.app"), as build-release.sh checks it.
FW="$TMP/With Space.app/Contents/Frameworks/VLCKit.framework"
mkdir -p "$FW"
cp "$(fixture spaced "$CLEAN
int vlc_entry__codec_x264(void) { return 0; }")" "$FW/VLCKit"
expect fail "framework in a path with spaces" "$FW"

# --source: contrib tarballs against contrib-licenses.txt.
srcpack() {   # srcpack <name> <tarball name> <path in tarball> <header text> -> source dir
    local dir="$TMP/src-$1" top="${2%%.tar.*}"
    mkdir -p "$dir/contrib" "$TMP/tree-$1/$top/$(dirname "$3")"
    printf '/*\n * %s\n */\nint x;\n' "$4" > "$TMP/tree-$1/$top/$3"
    tar -cJf "$dir/contrib/$2" -C "$TMP/tree-$1" "$top"
    echo "$dir"
}
GPL_HDR='This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License as published by the Free Software Foundation'
LGPL_HDR='This library is free software; you can redistribute it and/or modify it under the terms of the GNU Lesser General Public License as published by the Free Software Foundation'
expect ok   "source: listed contrib, LGPL header" --source "$(srcpack lgpl zlib-1.3.2.tar.xz lib.c "$LGPL_HDR")"
expect fail "source: GPL header in library source" --source "$(srcpack gpl zlib-1.3.2.tar.xz lib.c "$GPL_HDR")"
expect fail "source: contrib not in contrib-licenses.txt" --source "$(srcpack unknown foo-1.0.tar.xz lib.c "$LGPL_HDR")"
expect ok   "source: GPL file on an allowed path (fribidi bin/)" --source "$(srcpack allowed fribidi-1.0.12.tar.xz bin/fribidi-main.c "$GPL_HDR")"
expect ok   "source: SPDX dual license with a non-GPL option" --source "$(srcpack dual zlib-1.3.2.tar.xz lib.c 'SPDX-License-Identifier: GPL-2.0-or-later OR MIT')"
expect fail "source: SPDX GPL only" --source "$(srcpack spdx zlib-1.3.2.tar.xz lib.c 'SPDX-License-Identifier: GPL-2.0-only')"
expect fail "source: GPL header in a yacc grammar (.y)" --source "$(srcpack yacc zlib-1.3.2.tar.xz parse.y "$GPL_HDR")"
mkdir -p "$TMP/src-zip/contrib"
python3 -I -c 'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "w").writestr("zlib/lib.c", "int x;\n")' "$TMP/src-zip/contrib/zlib-1.3.2.zip"
expect fail "source: zip archive gets a readable error, no traceback" --source "$TMP/src-zip"
if grep -q Traceback "$TMP/out" || ! grep -q "zip archive" "$TMP/out"; then
    FAILS=$((FAILS + 1)); echo "FAIL - zip error message"; sed 's/^/       /' "$TMP/out"
fi
expect fail "source: libzvbi (GPL-2 pdc.c)" --source "$(srcpack zvbi zvbi-0.2.45.tar.gz src/pdc.c 'This program is free software; you can redistribute it and/or modify it under the terms of the GNU General Public License version 2 as published by the Free Software Foundation.')"

[ -n "${1:-}" ] && expect fail "real build expected to fail: $1" "$1"
[ -n "${2:-}" ] && expect ok "real build expected to pass: $2" "$2"
[ -n "${3:-}" ] && expect fail "real sources expected to fail: $3" --source "$3"
[ -n "${4:-}" ] && expect ok "real sources expected to pass: $4" --source "$4"

echo "$PASS passed, $FAILS failed"
[ "$FAILS" -eq 0 ]
