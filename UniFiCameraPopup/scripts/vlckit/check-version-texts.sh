#!/bin/bash
# Checks that the texts naming VLCKit match the VLCKit the app is built with (fetch-vlckit.sh
# --version): Hilfe › „Über“ (HelpView.swift, version and source mirror link), scripts/vlckit/
# NOTICES.txt and the copy of it at the end of ThirdPartyNotices.txt (collect-notices.sh).
# Run by build-release.sh before anything is bumped.
#
# Usage: check-version-texts.sh [app source dir]   (default: UniFiCameraPopup/)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${1:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
VERSION="$("$SCRIPT_DIR/fetch-vlckit.sh" --version)"
HELP="$APP_DIR/Views/HelpView.swift"
NOTICES="$SCRIPT_DIR/NOTICES.txt"
ALL="$APP_DIR/ThirdPartyNotices.txt"
MIRROR="https://snackbits.dev/apps/unifi-camera-popup/vlckit-source/$VERSION/"

FAIL=0
need() {   # need <file> <fixed string> <what>
    if ! grep -qF -- "$2" "$1"; then
        echo "check-version-texts: $(basename "$1") lacks $3: \"$2\"" >&2
        FAIL=1
    fi
}
need "$HELP" "VLCKit $VERSION mit libVLC" "the VLCKit version"
need "$HELP" "\"$MIRROR\"" "the source mirror link"
need "$NOTICES" "VLCKit $VERSION mit libVLC" "the VLCKit version"
need "$NOTICES" "$MIRROR" "the source mirror link"
# ThirdPartyNotices.txt must end with the current NOTICES.txt (wgtunnel/scripts/collect-notices.sh).
size="$(wc -c < "$NOTICES" | tr -d ' ')"
if ! tail -c "$size" "$ALL" | cmp -s - "$NOTICES"; then
    echo "check-version-texts: ThirdPartyNotices.txt does not end with scripts/vlckit/NOTICES.txt – run wgtunnel/scripts/collect-notices.sh" >&2
    FAIL=1
fi
[ "$FAIL" -eq 0 ] || exit 1
echo "check-version-texts: OK, VLCKit $VERSION in HelpView, NOTICES.txt and ThirdPartyNotices.txt"
