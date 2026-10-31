#!/bin/bash
# Removes VLC plugins with GPL-licensed code from a VLCKit libvlc install.
#
# Called by buildMobileVLCKit.sh (see patches/0001-*.patch) once per arch,
# right after VLCKit's own module blacklist and before the static module
# list is generated. A plugin counts as GPL when
#   - it exports VLC's GPL license string (VLC_LICENSE_GPL_2_PLUS), or
#   - any VLC source file it was compiled from, including every VLC header it
#     pulled in (from the compiler's .deps files, which list absolute
#     paths), carries a GPL grant
#     ("under the terms of the GNU General Public License"). Example: the
#     deinterlace plugin is LGPL but includes the GPL yadif headers.
#
# Usage: gpl-plugin-filter.sh <plugins-dir> <vlc-build-dir> <vlc-source-dir>
set -euo pipefail

PLUGINS="$1"
BUILDDIR="$(cd "$2" && pwd -P)"
SRCDIR="$(cd "$3" && pwd -P)"
LOG="${PLUGINS}/../removed-gpl-plugins.txt"
GPL_LICENSE_MACRO="Licensed under the terms of the GNU General Public License"
SOH=$'\001'
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

: > "$LOG"

# True when the license header grants the GPL (not LGPL). Many LGPL headers
# say "You should have received a copy of the GNU General Public License",
# so only the grant sentence counts; comment markers and line breaks are
# folded first because the sentence often wraps.
is_gpl_source() {
    head -n 40 "$1" | tr -d '*#/' | tr -s ' \t\n' ' ' > "$TMP/head"
    grep -q "terms of the GNU General Public License" "$TMP/head"
}

# All GPL files in the VLC tree (relative paths), computed once.
( cd "$SRCDIR" && find modules src include compat lib \
      \( -name '*.c' -o -name '*.h' -o -name '*.cpp' -o -name '*.hpp' \
         -o -name '*.m' -o -name '*.cc' \) -type f ) > "$TMP/all"
: > "$TMP/gpl"
while IFS= read -r f; do
    if is_gpl_source "$SRCDIR/$f"; then echo "$f" >> "$TMP/gpl"; fi
done < "$TMP/all"

# Absolute paths of the GPL files, for matching against .deps entries.
sed "s|^|$SRCDIR/|" "$TMP/gpl" > "$TMP/gpl-abs"

# Index of all module objects of this build, computed once.
find "$BUILDDIR/modules" -name '*.o' -not -path '*/.libs/*' > "$TMP/objects"

# Prints the dependency files (.deps/*.Plo|Po) of the objects in plugin $1.
# Archive members are often plain "m3u.o" (or "lt1-ttml.o" when libtool
# renamed a duplicate), and several modules have a file of that name, so an
# ambiguous name is resolved by comparing the member's bytes with each
# candidate object.
dep_files_of_plugin() {
    local member name objpath base dir cand
    rm -rf "$TMP/x" && mkdir "$TMP/x"
    ( cd "$TMP/x" && ar x "$1" )
    for member in "$TMP/x"/*.o; do
        [ -e "$member" ] || continue
        name="$(basename "$member" | sed 's/^lt[0-9]*-//')"
        grep -F "/$name" "$TMP/objects" | grep "/$name\$" > "$TMP/cands" || true
        objpath=""
        if [ "$(wc -l < "$TMP/cands")" -eq 1 ]; then
            objpath="$(cat "$TMP/cands")"
        else
            while IFS= read -r cand; do
                if cmp -s "$member" "$cand"; then objpath="$cand"; break; fi
            done < "$TMP/cands"
        fi
        # An object we cannot map would leave its sources unchecked: stop instead of guessing.
        if [ -z "$objpath" ]; then
            echo "gpl-plugin-filter: object $(basename "$member") of $(basename "$1") not found in $BUILDDIR" >&2
            exit 1
        fi
        dir="$(dirname "$objpath")"
        base="$(basename "$objpath" .o)"
        if [ -f "$dir/.deps/$base.Plo" ]; then echo "$dir/.deps/$base.Plo"
        elif [ -f "$dir/.deps/$base.Po" ]; then echo "$dir/.deps/$base.Po"
        else
            echo "gpl-plugin-filter: no .deps for $objpath" >&2
            exit 1
        fi
    done
}

for lib in "$PLUGINS"/*.a; do
    [ -e "$lib" ] || continue
    name="$(basename "$lib" .a)"
    reason=""

    strings -a "$lib" > "$TMP/strings"
    if grep -qF "$GPL_LICENSE_MACRO" "$TMP/strings"; then
        reason="license macro"
    fi

    if [ -z "$reason" ]; then
        # The compiler writes absolute paths for VLC sources and headers.
        dep_files_of_plugin "$lib" > "$TMP/depfiles"
        : > "$TMP/deps"
        # make escapes a space in a path as "\ ": keep those (as \001) while the
        # dependency lines are split into one path per line, then restore them.
        while IFS= read -r depfile; do
            cat "$depfile"
        done < "$TMP/depfiles" \
            | sed "s/\\\\ /${SOH}/g" | tr ' \\:' '\n\n\n' | tr "$SOH" ' ' \
            | grep -F "$SRCDIR/" | sort -u > "$TMP/deps" || true
        hits="$(grep -Fxf "$TMP/gpl-abs" "$TMP/deps" | sed "s|^$SRCDIR/||" | tr '\n' ' ' || true)"
        [ -n "$hits" ] && reason="GPL source: $hits"
    fi

    if [ -n "$reason" ]; then
        find "$PLUGINS" -name "${name}.a" -type f -delete
        echo "${name}: ${reason}" | tee -a "$LOG"
    fi
done

echo "GPL plugin filter: $(wc -l < "$LOG" | tr -d ' ') plugin(s) removed (${LOG})"
