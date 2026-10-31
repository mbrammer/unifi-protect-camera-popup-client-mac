#!/bin/bash
# Packs the exact source a build-vlckit-lgpl.sh run compiled (LGPL source offer for the app):
#   VLCKit-3.7.5.tar.gz                 VLCKit at tag 3.7.5 (upstream, unpatched; our patch is in scripts/)
#   vlc-3.0.24-<hash>-vlckit.tar.gz     libvlc: vlc.git 3.0.x @ TESTEDHASH plus VLCKit's libvlc/patches,
#                                       as built (includes contrib/src: contrib build rules and patches)
#   contrib/*                           every contrib tarball the build downloaded
# into <outdir>/VLCKit-<tag>-source-<rev>/ and writes <outdir>/VLCKit-<tag>-source-<rev>.sha256 next
# to it. An existing pack is never overwritten (pass a new VLCKIT_REV).
# build-release.sh mirrors that directory next to app.zip (vlckit-source/<tag>/).
#
# Usage: VLCKIT_REV=<rev> pack-vlckit-source.sh <workdir of build-vlckit-lgpl.sh> [outdir]
#   outdir defaults to $VLCKIT_LGPL_DIR or ~/.snackbits/mac/vlckit
# After a rebuild, update SOURCE_LIST_SHA256 in fetch-vlckit.sh.
set -euo pipefail

WORKDIR="${1:?usage: pack-vlckit-source.sh <workdir> [outdir]}"
OUTDIR="${2:-${VLCKIT_LGPL_DIR:-$HOME/.snackbits/mac/vlckit}}"
VLCKIT_TAG="${VLCKIT_TAG:-3.7.5}"
VLCKIT_COMMIT="${VLCKIT_COMMIT:-a213fd113c5c014556b40765966e77d439f0ddf9}"
LIBVLC_VERSION="${LIBVLC_VERSION:-3.0.24}"
VLCKIT_REV="${VLCKIT_REV:?set VLCKIT_REV (e.g. r2), the rebuild this pack belongs to}"

VLCKIT="$WORKDIR/VLCKit"
VLC="$VLCKIT/libvlc/vlc"
[ -d "$VLCKIT/.git" ] && [ -d "$VLC/.git" ] || { echo "No VLCKit/libvlc build in $WORKDIR" >&2; exit 1; }
[ "$(git -C "$VLCKIT" rev-parse HEAD)" = "$VLCKIT_COMMIT" ] \
    || { echo "VLCKit in $WORKDIR is not $VLCKIT_TAG ($VLCKIT_COMMIT)" >&2; exit 1; }
tested="$(sed -nE 's/^TESTEDHASH="([0-9a-f]+)".*/\1/p' "$VLCKIT/buildMobileVLCKit.sh")"
git -C "$VLC" merge-base --is-ancestor "$tested" HEAD \
    || { echo "libvlc HEAD does not contain TESTEDHASH $tested" >&2; exit 1; }
# Exactly the commits VLCKit's script applied (git am of libvlc/patches/*.patch), nothing uncommitted.
applied="$(git -C "$VLC" rev-list --count "$tested..HEAD")"
expected="$(find "$VLCKIT/libvlc/patches" -name '*.patch' | wc -l | tr -d ' ')"
[ "$applied" = "$expected" ] \
    || { echo "libvlc has $applied commits on $tested, VLCKit ships $expected patches" >&2; exit 1; }
git -C "$VLC" diff --quiet HEAD || { echo "libvlc has uncommitted changes" >&2; exit 1; }

NAME="VLCKit-$VLCKIT_TAG-source-$VLCKIT_REV"
mkdir -p "$OUTDIR"
OUTDIR="$(cd "$OUTDIR" && pwd)"
[ ! -e "$OUTDIR/$NAME" ] && [ ! -e "$OUTDIR/$NAME.sha256" ] \
    || { echo "$OUTDIR/$NAME exists – use a new VLCKIT_REV" >&2; exit 1; }
TMP="$OUTDIR/$NAME.tmp"
rm -rf "$TMP"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/contrib"

git -C "$VLCKIT" archive --format=tar.gz --prefix="VLCKit-$VLCKIT_TAG/" -o "$TMP/VLCKit-$VLCKIT_TAG.tar.gz" "$VLCKIT_COMMIT"
vlc_name="vlc-$LIBVLC_VERSION-${tested}-vlckit-$VLCKIT_TAG"
git -C "$VLC" archive --format=tar.gz --prefix="$vlc_name/" -o "$TMP/$vlc_name.tar.gz" HEAD
find "$VLC/contrib/tarballs" -maxdepth 1 -type f \( -name '*.tar.*' -o -name '*.tgz' -o -name '*.zip' \) \
    -exec cp -p {} "$TMP/contrib/" \;
[ -n "$(ls "$TMP/contrib")" ] || { echo "No contrib tarballs in $VLC/contrib/tarballs" >&2; exit 1; }

mv "$TMP" "$OUTDIR/$NAME"
( cd "$OUTDIR" && find "$NAME" -type f -print0 | LC_ALL=C sort -z | xargs -0 shasum -a 256 ) > "$OUTDIR/$NAME.sha256"
echo "Packed: $OUTDIR/$NAME ($(du -sh "$OUTDIR/$NAME" | cut -f1))"
echo "List:   $OUTDIR/$NAME.sha256  sha256 $(shasum -a 256 "$OUTDIR/$NAME.sha256" | cut -d' ' -f1)"
