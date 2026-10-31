#!/bin/bash
# Writes scripts/vlckit/NOTICES.txt: what the bundled VLCKit consists of, the LGPL source offer,
# the FreeType credit (FreeType License, required in the documentation), the LGPL-2.1 text and
# the FreeType License text. wgtunnel/scripts/collect-notices.sh appends it to
# ThirdPartyNotices.txt (Hilfe › „Über“). Re-run after every VLCKit rebuild and commit the result.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$("${SCRIPT_DIR}/fetch-vlckit.sh" --source)"
OUT="${SCRIPT_DIR}/NOTICES.txt"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/vlckit-notices.XXXXXX")"
trap 'rm -rf "${TMP}" "${OUT}.tmp"' EXIT

VLCKIT_TAR="${SRC}/VLCKit-3.7.5.tar.gz"
FREETYPE_TAR="$(find "${SRC}/contrib" -name 'freetype-*.tar.*' | head -1)"
FREETYPE="$(basename "${FREETYPE_TAR}" | sed -E 's/\.tar\..*$//')"
tar -xzf "${VLCKIT_TAR}" -C "${TMP}" VLCKit-3.7.5/COPYING
tar -xf "${FREETYPE_TAR}" -C "${TMP}" "${FREETYPE}/docs/FTL.TXT" "${FREETYPE}/include/freetype/freetype.h"
FREETYPE_YEAR="$(grep -m1 -oE 'Copyright \(C\) [0-9]{4}-[0-9]{4}' "${TMP}/${FREETYPE}/include/freetype/freetype.h" | grep -oE '[0-9]{4}$')"
[[ -n "${FREETYPE_YEAR}" ]] || { echo "collect-notices: no copyright year in ${FREETYPE}" >&2; exit 1; }

{
  echo
  echo "Camera Popup – Videowiedergabe (VLCKit)"
  echo "======================================="
  echo
  echo "Die Livebilder spielt VLCKit 3.7.5 mit libVLC 3.0.24 ab (© VideoLAN und die VLC-Autoren)."
  echo "VLCKit und libVLC stehen unter der GNU Lesser General Public License 2.1 oder später"
  echo "(LGPL-2.1-or-later). Das Framework liegt eigenständig im App-Paket"
  echo "(Contents/Frameworks/VLCKit.framework) und ist dynamisch gelinkt. Die App verwendet einen"
  echo "eigenen Bau ohne GPL-Module: VLCs GPL-Plugins sind entfernt, die Fremdbibliotheken werden"
  echo "wie bei VideoLAN mit --disable-gpl gebaut."
  echo
  echo "Quellcode (genau die verwendeten Stände):"
  echo "  VLCKit 3.7.5 (Tag 3.7.5, a213fd1)    https://code.videolan.org/videolan/VLCKit/-/tree/3.7.5"
  echo "  libVLC 3.0.24 (vlc.git 3.0.x @ 6de05adc plus VLCKits libvlc/patches)"
  echo "                                       https://code.videolan.org/videolan/vlc/-/tree/6de05adcbaf2e8b85fe86aad4169393098628119"
  echo "                                       Patches: https://code.videolan.org/videolan/VLCKit/-/tree/3.7.5/libvlc/patches"
  echo "  Fremdbibliotheken (contribs):"
  find "${SRC}/contrib" -type f -exec basename {} \; | LC_ALL=C sort | sed -E 's/\.(tar\..*|tgz|zip)$//; s/^/    /'
  echo "Build-Skripte, Patch und GPL-Prüfung: scripts/ im Spiegel (build-vlckit-lgpl.sh, check-no-gpl.sh)."
  echo "Spiegel dieser Quell-Archive und Build-Skripte (LGPL-Quellcode-Angebot), abgelegt neben der App-Datei app.zip auf dem Update-Server:"
  echo "  https://snackbits.dev/apps/unifi-camera-popup/vlckit-source/3.7.5/"
  echo
  echo "Portions of this software are copyright © ${FREETYPE_YEAR} The FreeType Project (www.freetype.org)."
  echo "All rights reserved."
  echo
  echo "--- VLCKit 3.7.5 / libVLC 3.0.24 (LGPL-2.1-or-later) ---"
  echo
  cat "${TMP}/VLCKit-3.7.5/COPYING"
  echo
  echo "--- ${FREETYPE/-/ } (FreeType License) ---"
  echo
  cat "${TMP}/${FREETYPE}/docs/FTL.TXT"
} > "${OUT}.tmp"
mv "${OUT}.tmp" "${OUT}"
echo "collect-notices: ${OUT}"
