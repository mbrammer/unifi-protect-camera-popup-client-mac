#!/bin/bash
# Fails when a VLCKit build contains GPL code.
#
# Usage: check-no-gpl.sh <VLCKit.xcframework | VLCKit.framework | Mach-O binary>
#        check-no-gpl.sh --list-plugins <...>   (prints the plugin list, one per line)
#        check-no-gpl.sh --source <dir>         (contrib sources, see below)
#
# Checks every arch of every macOS VLCKit binary (all slices if there is no
# macOS slice):
#   1. VLC plugins (vlc_entry__*) against a deny list of GPL plugins and, if
#      allowed-plugins.txt exists next to this script, against that allow list.
#   2. Strings: VLC's GPL plugin license macro and the x264/x265 encoder
#      banners. The FFmpeg license string ("libavcodec license: GPL ...") is
#      only a heuristic: avcodec_license() is unused in VLCKit, so the linker
#      drops the string from a real build and a GPL FFmpeg is NOT caught by it.
#      The symbol checks below are what covers FFmpeg.
#   3. Symbols of GPL code: x264, x265, faad2, libpostproc, liba52, libdca,
#      libmad, libmpeg2, libdvdcss/dvdread/dvdnav, libzvbi's GPL-2 parts
#      (packet-830.c, pdc.c), and FFmpeg's GPL-only parts: the GPL
#      libavfilter filters, the GPL encoder wrappers (libx264/libx265/libxvid
#      ...), flac_dsp_gpl and the GPL-2+ aarch64 ac3dsp/crc32 code that an
#      LGPL FFmpeg 8.1 still builds (patches/0003 leaves it out).
#
# --source <dir>: license check of the contribs (contrib-license-scan.py with
# contrib-licenses.txt) for a contrib tarball directory or a source pack from
# pack-vlckit-source.sh: every tarball reviewed, no GPL grant in library sources.
#
# Not a marker on purpose: "x264 - core". FFmpeg's (LGPL) H.264 decoder
# carries "x264 - core %d" and "x264 - core 0000" to detect old x264 streams
# (libavcodec/h264_sei.c), so the string is in every VLCKit with avcodec. The
# x264 encoder itself is detected by its banner and its symbols. Likewise the
# bare word "postproc" is a libvlccore filter-chain name, and
# "You may redistribute it under the terms of the GNU General Public License"
# is libvlccore's (LGPL) --version banner text.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ALLOWLIST="$SCRIPT_DIR/allowed-plugins.txt"

if [ "${1:-}" = "--source" ]; then
    [ -d "${2:-}" ] || { echo "usage: check-no-gpl.sh --source <contrib tarball dir | source pack>" >&2; exit 2; }
    exec python3 -I "$SCRIPT_DIR/contrib-license-scan.py" check "$SCRIPT_DIR/contrib-licenses.txt" "$2"
fi

LIST_ONLY=no
if [ "${1:-}" = "--list-plugins" ]; then
    LIST_ONLY=yes
    shift
fi
TARGET="${1:?usage: check-no-gpl.sh [--list-plugins] <VLCKit.xcframework|framework|binary>}"
[ -e "$TARGET" ] || { echo "check-no-gpl: not found: $TARGET" >&2; exit 2; }

# VLC plugins that are GPL (VLC_MODULE_LICENSE GPL or GPL source header) or
# that wrap a GPL library. Names as in vlc_entry__<name> of a VLCKit build.
# video_filter_deinterlace_*: the plugin is LGPL but compiles in the GPL
# yadif code (modules/video_filter/deinterlace/yadif.h).
DENY_PLUGINS='^(video_filter_deinterlace_.*|codec_x264|codec_x26410b|codec_libzvbi|codec_zvbi|codec_x262|codec_x265|codec_faad|codec_a52|codec_dca|codec_mpeg2|codec_libmpeg2|codec_mad|audio_filter_mad|video_filter_postproc|access_dvdnav|access_dvdread|access_realrtsp|access_rtsp|access_dshow|codec_t140|demux_mpc|demux_real|video_filter_rotate|audio_filter_channel_mixer_mono|audio_filter_channel_mixer_headphone|audio_filter_channel_mixer_dolby|logger_syslog|logger_file|misc_logger|misc_rtsp|misc_stats|misc_audioscrobbler|misc_playlist_export|stream_out_rtp|stream_out_libstream_out_rtp|stream_out_cycle|services_discovery_sap|services_discovery_podcast|services_discovery_mediadirs|services_discovery_mtp|services_discovery_avahi|control_.*|lua_.*|notify_.*|gui_macosx|gui_qt|gui_skins2|gui_ncurses)$'

# Strings that only GPL code carries (the FFmpeg regex is a heuristic, see above).
DENY_STRINGS=(
    'Licensed under the terms of the GNU General Public License'   # VLC_LICENSE_GPL_2_PLUS
    'H.264/MPEG-4 AVC codec - Copy'                                 # x264 encoder banner
    'HEVC encoder version'                                          # x265 encoder banner
)
DENY_STRINGS_REGEX='^lib(avcodec|avformat|avutil|avfilter|swscale|swresample|postproc) license: (GPL|nonfree)'

# Symbols of GPL libraries (Mach-O names, leading underscore).
DENY_SYMBOLS='^_(x264_encoder_open|x264_param_default|x265_api_get|x265_encoder_open|NeAACDecOpen|NeAACDecInit|pp_postprocess|pp_get_context|a52_init|a52_frame|dca_init|dts_init|mad_decoder_init|mad_frame_decode|mpeg2_init|mpeg2_parse|dvdcss_open|DVDOpen|dvdnav_open|vbi_decode_teletext_8301_cni|vbi_decode_vps_pdc|vbi_pdc)'
# FFmpeg's GPL-only code. Filters: every libavfilter source with a GPL header in
# FFmpeg 8.1 (contrib-license-scan.py lists them); wrappers of GPL libraries;
# the GPL x86 FLAC encoder DSP; the GPL-2+ aarch64 ac3dsp (NEON) and crc32.
DENY_SYMBOLS_FFMPEG='^_ff_(vf_(blackframe|boxblur|colormatrix|cover_rect|cropdetect|delogo|eq|find_rect|fspp|histeq|hqdn3d|interlace|kerndeint|lensfun|mcdeint|mpdecimate|nnedi|owdenoise|perspective|phase|pp7|pullup|repeatfields|sab|signature|smartblur|spp|stereo3d|super2xsai|tinterlace|uspp|vaguedenoiser|frei0r|vidstabdetect|vidstabtransform)|vsrc_(mptestsrc|frei0r_src)|af_rubberband|lib(x264|x264rgb|x265|xvid|xavs|xavs2)_encoder|libdavs2_decoder|flac_enc_lpc_16_sse4|ac3dsp_init_aarch64|ac3_(exponent_min|extract_exponents|sum_square_butterfly_int32|sum_square_butterfly_float)_neon|crc32_aarch64)$'

binaries() {
    local t="$1"
    if [ -d "$t" ] && [ "${t%.xcframework}" != "$t" ]; then
        local slices
        slices="$(find "$t" -mindepth 1 -maxdepth 1 -type d -name 'macos-*')"
        [ -n "$slices" ] || slices="$(find "$t" -mindepth 1 -maxdepth 1 -type d)"
        local s fw
        # One path per line (paths may contain spaces, e.g. "UniFi Camera Popup.app").
        while IFS= read -r s; do
            for fw in "$s"/*.framework; do
                [ -d "$fw" ] && binaries "$fw"
            done
        done <<< "$slices"
    elif [ -d "$t" ] && [ "${t%.framework}" != "$t" ]; then
        local name
        name="$(basename "$t" .framework)"
        if [ -e "$t/$name" ]; then
            echo "$t/$name"
        else
            echo "check-no-gpl: no binary in $t" >&2
            return 1
        fi
    else
        echo "$t"
    fi
}

archs_of() {
    lipo -archs "$1" 2>/dev/null || echo ""
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

FAIL=0
fail() {
    echo "GPL: $*"
    FAIL=1
}

BINS="$(binaries "$TARGET")"
[ -n "$BINS" ] || { echo "check-no-gpl: no binary found in $TARGET" >&2; exit 2; }

while IFS= read -r bin; do
    archs="$(archs_of "$bin")"
    [ -n "$archs" ] || { echo "check-no-gpl: not a Mach-O binary: $bin" >&2; exit 2; }
    for arch in $archs; do
        # Temp files instead of pipes: grep -q closing a pipe early would
        # make the pipeline fail under pipefail and hide a match.
        nm -arch "$arch" "$bin" 2>/dev/null | awk '{print $NF}' > "$TMP/syms"
        plugins="$(sed -n 's/^_vlc_entry__//p' "$TMP/syms" | sort -u)"

        if [ "$LIST_ONLY" = yes ]; then
            printf '%s\n' "$plugins"
            continue
        fi

        label="$(basename "$bin") [$arch]"
        [ -n "$plugins" ] || fail "$label: no VLC plugins found (not a VLCKit binary?)"

        while IFS= read -r p; do
            [ -n "$p" ] || continue
            if [[ "$p" =~ $DENY_PLUGINS ]]; then
                fail "$label: GPL plugin $p"
            elif [ -f "$ALLOWLIST" ] && ! grep -qFx -- "$p" "$ALLOWLIST"; then
                fail "$label: plugin $p not in allowed-plugins.txt"
            fi
        done <<< "$plugins"

        strings -a -arch "$arch" "$bin" > "$TMP/strings"
        for s in "${DENY_STRINGS[@]}"; do
            if grep -qF -- "$s" "$TMP/strings"; then
                fail "$label: string \"$s\""
            fi
        done
        while IFS= read -r line; do
            [ -n "$line" ] && fail "$label: string \"$line\""
        done < <(grep -E "$DENY_STRINGS_REGEX" "$TMP/strings" | sort -u || true)

        while IFS= read -r sym; do
            [ -n "$sym" ] && fail "$label: symbol $sym"
        done < <(grep -E -e "$DENY_SYMBOLS" -e "$DENY_SYMBOLS_FFMPEG" "$TMP/syms" | sort -u || true)
    done
done <<< "$BINS"

[ "$LIST_ONLY" = yes ] && exit 0

if [ "$FAIL" -ne 0 ]; then
    echo "check-no-gpl: FAILED for $TARGET"
    exit 1
fi
echo "check-no-gpl: OK, no GPL markers in $TARGET"
