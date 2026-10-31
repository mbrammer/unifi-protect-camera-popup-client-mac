#!/bin/bash
# Writes scripts/vlckit/NOTICES.txt: what the bundled VLCKit consists of, the LGPL source offer,
# the FreeType credit (FreeType License, required in the documentation), the LGPL-2.1 text and
# the license texts of the permissive contribs (BSD/MIT/ISC/zlib/libpng/FTL/BSL, as named in
# contrib-licenses.txt). wgtunnel/scripts/collect-notices.sh appends it to ThirdPartyNotices.txt
# (Hilfe › „Über“). Re-run after every VLCKit rebuild and commit the result.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION="$("${SCRIPT_DIR}/fetch-vlckit.sh" --version)"
SRC="$("${SCRIPT_DIR}/fetch-vlckit.sh" --source)"
OUT="${SCRIPT_DIR}/NOTICES.txt"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/vlckit-notices.XXXXXX")"
trap 'rm -rf "${TMP}" "${OUT}.tmp"' EXIT

VLC_TAR="$(find "${SRC}" -maxdepth 1 -name 'vlc-*.tar.gz' | head -1)"
VLC_NAME="$(basename "${VLC_TAR}" .tar.gz)"           # vlc-<libvlc>-<hash>-vlckit-<version>
LIBVLC_VERSION="$(echo "${VLC_NAME}" | cut -d- -f2)"
LIBVLC_HASH="$(echo "${VLC_NAME}" | cut -d- -f3)"
FREETYPE_TAR="$(find "${SRC}/contrib" -name 'freetype-*.tar.*' | head -1)"
FREETYPE="$(basename "${FREETYPE_TAR}" | sed -E 's/\.tar\..*$//')"
tar -xzf "${SRC}/VLCKit-${VERSION}.tar.gz" -C "${TMP}" "VLCKit-${VERSION}/COPYING"
tar -xf "${FREETYPE_TAR}" -C "${TMP}" "${FREETYPE}/include/freetype/freetype.h"
FREETYPE_YEAR="$(grep -m1 -oE 'Copyright \(C\) [0-9]{4}-[0-9]{4}' "${TMP}/${FREETYPE}/include/freetype/freetype.h" | grep -oE '[0-9]{4}$')"
[[ -n "${FREETYPE_YEAR}" ]] || { echo "collect-notices: no copyright year in ${FREETYPE}" >&2; exit 1; }
python3 -I "${SCRIPT_DIR}/contrib-license-scan.py" notices "${SCRIPT_DIR}/contrib-licenses.txt" "${SRC}" > "${TMP}/permissive"

{
  echo
  echo "Camera Popup – Videowiedergabe (VLCKit)"
  echo "======================================="
  echo
  echo "Die Livebilder spielt VLCKit ${VERSION} mit libVLC ${LIBVLC_VERSION} ab (© VideoLAN und die VLC-Autoren)."
  echo "VLCKit und libVLC stehen unter der GNU Lesser General Public License 2.1 oder später"
  echo "(LGPL-2.1-or-later). Das Framework liegt eigenständig im App-Paket"
  echo "(Contents/Frameworks/VLCKit.framework) und ist dynamisch gelinkt. Die App verwendet einen"
  echo "eigenen Bau ohne GPL-Module: VLCs GPL-Plugins und libzvbi sind entfernt, ebenso FFmpegs"
  echo "GPL-Code für arm64; die Fremdbibliotheken werden wie bei VideoLAN mit --disable-gpl gebaut."
  echo
  echo "Quellcode (genau die verwendeten Stände):"
  echo "  VLCKit ${VERSION} (Tag ${VERSION})          https://code.videolan.org/videolan/VLCKit/-/tree/${VERSION}"
  echo "  libVLC ${LIBVLC_VERSION} (vlc.git 3.0.x @ ${LIBVLC_HASH} plus VLCKits libvlc/patches und unsere Patches)"
  echo "                                       https://code.videolan.org/videolan/vlc/-/tree/3.0.x"
  echo "  Fremdbibliotheken (contribs) mit Lizenz:"
  sed -nE 's/^([^#][^|]*[^ ]) \| ([^|]*[^ ]) \|.*/\1|\2/p' "${SCRIPT_DIR}/contrib-licenses.txt" | while IFS='|' read -r tarball license; do
    [[ -f "${SRC}/contrib/${tarball}" ]] || continue
    printf '    %-28s %s\n' "$(echo "${tarball}" | sed -E 's/\.(tar\..*|tgz|zip)$//')" "${license}"
  done
  echo "Build-Skripte, Patches und GPL-Prüfung: scripts/ im Spiegel (build-vlckit-lgpl.sh, check-no-gpl.sh)."
  echo "Spiegel dieser Quell-Archive und Build-Skripte (LGPL-Quellcode-Angebot), abgelegt neben der App-Datei app.zip auf dem Update-Server:"
  echo "  https://snackbits.dev/apps/unifi-camera-popup/vlckit-source/${VERSION}/"
  echo
  echo "Portions of this software are copyright © ${FREETYPE_YEAR} The FreeType Project (www.freetype.org)."
  echo "All rights reserved."
  echo
  echo "--- VLCKit ${VERSION} / libVLC ${LIBVLC_VERSION} (LGPL-2.1-or-later; gilt ebenso für die LGPL-Fremdbibliotheken) ---"
  echo
  cat "${TMP}/VLCKit-${VERSION}/COPYING"
  cat "${TMP}/permissive"
} > "${OUT}.tmp"
mv "${OUT}.tmp" "${OUT}"
echo "collect-notices: ${OUT}"
