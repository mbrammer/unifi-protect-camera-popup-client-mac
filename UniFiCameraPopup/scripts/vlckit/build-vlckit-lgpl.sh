#!/bin/bash
# Builds VLCKit.xcframework (macOS, arm64 + x86_64) without GPL code.
#
# VideoLAN's own build (buildMobileVLCKit.sh -x) already bootstraps the
# contribs with --disable-gpl --disable-gnuv3, so x264, x265, faad2,
# libpostproc, a52, dca, mad, libmpeg2, dvdcss & co. are never built. What it
# still links are VLC's own GPL plugins (rtp/rtsp stream output, mono/dolby
# channel mixers, rotate, syslog, ...). The patch in patches/ adds a hook that
# runs gpl-plugin-filter.sh per arch before the static module list is
# generated, so those plugins are neither linked nor registered.
# patches/0002 also drops libzvbi (GPL-2 in parts of the library, contrib
# and plugin; Teletext stays with codec_telx).
#
# Usage: build-vlckit-lgpl.sh [workdir]
#   workdir   defaults to ./build/vlckit-lgpl (relative to the current dir)
# Env:    VLCKIT_TAG (3.7.5), MAKE_JOBS (4), VLCKIT_MACOS_MIN (13.0),
#         VLCKIT_SKIP_LIBVLC (0)
# Result: <workdir>/VLCKit/build/VLCKit.xcframework, checked by check-no-gpl.sh
#
# After a (re)build, for the app (fetch-vlckit.sh, build-release.sh):
#   1. copy it to ~/.snackbits/mac/vlckit/VLCKit-<tag>-lgpl-<rev>.xcframework (a new <rev> per
#      rebuild, never over an older one) and write the list:
#      cd ~/.snackbits/mac/vlckit && find VLCKit-<tag>-lgpl-<rev>.xcframework -type f -print0 \
#        | LC_ALL=C sort -z | xargs -0 shasum -a 256 > VLCKit-<tag>-lgpl-<rev>.xcframework.sha256
#   2. VLCKIT_REV=<rev> pack-vlckit-source.sh <workdir>   (source archives for the LGPL source offer)
#   3. update VLCKIT_REV, the list hashes and symlinks pinned in fetch-vlckit.sh, run collect-notices.sh
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORKDIR="${1:-build/vlckit-lgpl}"
VLCKIT_TAG="${VLCKIT_TAG:-3.7.5}"
VLCKIT_COMMIT="${VLCKIT_COMMIT:-a213fd113c5c014556b40765966e77d439f0ddf9}"
export MAKE_JOBS="${MAKE_JOBS:-4}"

mkdir -p "$WORKDIR"
WORKDIR="$(cd "$WORKDIR" && pwd)"
cd "$WORKDIR"

# GNU make 4.4: Apple's /usr/bin/make 3.81 aborts with "read jobs pipe:
# Resource temporarily unavailable" once the contribs' jobserver-aware ninja
# (Kitware 1.13.2, from vlc/extras/tools) shares its job pipe. buildMobileVLCKit.sh
# resets PATH but keeps $VLC_PATH ahead of /usr/bin.
MAKE_VERSION=4.4.1
MAKE_SHA256=dd16fb1d67bfab79a72f5e8390735c49e3e8e70b4945a15ab1f81ddb78658fb3
if [ ! -x "$WORKDIR/gnumake/bin/make" ]; then
    mkdir -p "$WORKDIR/dl"
    tarball="$WORKDIR/dl/make-$MAKE_VERSION.tar.gz"
    [ -f "$tarball" ] || curl -sSL -o "$tarball" "https://ftp.gnu.org/gnu/make/make-$MAKE_VERSION.tar.gz"
    echo "$MAKE_SHA256  $tarball" | shasum -a 256 -c -
    rm -rf "$WORKDIR/dl/make-$MAKE_VERSION"
    tar -xzf "$tarball" -C "$WORKDIR/dl"
    ( cd "$WORKDIR/dl/make-$MAKE_VERSION" \
        && ./configure --prefix="$WORKDIR/gnumake" --disable-nls > /dev/null \
        && /usr/bin/make -j"$MAKE_JOBS" > /dev/null && /usr/bin/make install > /dev/null )
fi
export VLC_PATH="$WORKDIR/gnumake/bin"

if [ ! -d VLCKit/.git ]; then
    git clone --depth 1 --branch "$VLCKIT_TAG" https://code.videolan.org/videolan/VLCKit.git VLCKit
fi
cd VLCKit
actual="$(git rev-parse HEAD)"
if [ -n "$VLCKIT_COMMIT" ] && [ "$actual" != "$VLCKIT_COMMIT" ]; then
    echo "VLCKit $VLCKIT_TAG is $actual, expected $VLCKIT_COMMIT" >&2
    exit 1
fi

for p in "$SCRIPT_DIR"/patches/*.patch; do
    if git apply --check "$p" 2>/dev/null; then
        git apply "$p"
    elif ! git apply --reverse --check "$p" 2>/dev/null; then
        echo "Patch does not apply: $p" >&2
        exit 1
    fi
done

export VLCKIT_PLUGIN_FILTER="$SCRIPT_DIR/gpl-plugin-filter.sh"
# Xcode 26+ rejects VLCKit's MACOSX_DEPLOYMENT_TARGET 10.9 (range 12.0+);
# use the app's deployment target.
export VLCKIT_XCODEBUILD_SETTINGS="MACOSX_DEPLOYMENT_TARGET=${VLCKIT_MACOS_MIN:-13.0}"
args="-x"
# VLCKIT_SKIP_LIBVLC=1 reuses an existing libvlc/contrib build (-l) and only
# rebuilds the framework.
[ "${VLCKIT_SKIP_LIBVLC:-0}" = 1 ] && args="$args -l"
start=$(date +%s)
./buildMobileVLCKit.sh $args
end=$(date +%s)

echo "Build time: $(( (end - start) / 60 )) min"
"$SCRIPT_DIR/check-no-gpl.sh" build/VLCKit.xcframework
# The contribs that went into it: no GPL in their library sources (contrib-licenses.txt).
"$SCRIPT_DIR/check-no-gpl.sh" --source libvlc/vlc/contrib/tarballs
echo "Done: $WORKDIR/VLCKit/build/VLCKit.xcframework"
