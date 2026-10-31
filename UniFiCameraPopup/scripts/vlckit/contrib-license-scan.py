#!/usr/bin/env python3
"""License check of VLCKit's contribs (the third-party libraries linked into VLCKit).

Usage: contrib-license-scan.py check   <contrib-licenses.txt> <dir>
       contrib-license-scan.py notices <contrib-licenses.txt> <dir>

<dir> holds the contrib tarballs of a build (libvlc/vlc/contrib/tarballs) or is a
source pack from pack-vlckit-source.sh (tarballs in <dir>/contrib/).

check: every tarball must have an entry in contrib-licenses.txt (exact file name, so
a version bump is reviewed again), and no source file in it may carry a GPL grant
unless its path matches the entry's allowed pattern (files that are not built into
the library, e.g. tools, or GPL code that the build switches off; the entry says
why). "Lesser"/"Library" GPL does not count; an SPDX expression with a non-GPL
alternative ("GPL-2.0-or-later OR MIT") is allowed. Exit 1 on any finding.

notices: prints the license files the entries name (permissive licenses that ask
for their text in binary distributions), for collect-notices.sh.
"""
import os
import re
import sys
import tarfile
import zipfile

SOURCE_EXT = {
    ".c", ".h", ".cc", ".cpp", ".cxx", ".hh", ".hpp", ".hxx", ".m", ".mm",
    ".s", ".S", ".asm", ".inc", ".ipp", ".tpp", ".y", ".l",
}
HEAD_BYTES = 8000
COMMENT_CHARS = re.compile(r"[*#/;!]+|^\s*(?:dnl|--)\s", re.M)
GPL_PROSE = [
    re.compile(r"terms of the GNU General Public License", re.I),
    re.compile(r"GNU General Public License as published by", re.I),
    re.compile(r"\b(?:licen[sc]ed|released|distributed) under (?:the )?(?:terms of the )?GPL\b", re.I),
]
SPDX = re.compile(r"SPDX-License-Identifier:\s*([^\n]+)")
SPDX_GPL = re.compile(r"(?<![L\w])A?GPL-\d")
TARBALL = re.compile(r"\.(?:tar\.(?:gz|bz2|xz|zst)|tgz|zip)$")


def is_gpl(head: str) -> bool:
    for m in SPDX.finditer(head):
        expr = m.group(1).strip().rstrip("*/ ").strip()
        terms = re.split(r"\s+OR\s+", expr.strip("() "))
        if any(SPDX_GPL.search(t) for t in terms) and all(SPDX_GPL.search(t) for t in terms):
            return True
        if any(SPDX_GPL.search(t) for t in terms):
            return False  # dual license with a non-GPL option
    text = " ".join(COMMENT_CHARS.sub(" ", head).split())
    return any(p.search(text) for p in GPL_PROSE)


def load_list(path):
    entries = {}
    with open(path, encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            line = line.rstrip("\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            # Columns are separated by " | " (a "|" inside a regex has no spaces around it).
            cols = [c.strip() for c in re.split(r"\s\|(?:\s|$)", line)]
            if len(cols) != 5:
                sys.exit(f"{path}:{n}: expected 5 columns (tarball | license | notices | allowed GPL | reason)")
            name, lic, notices, allowed, reason = cols
            if allowed != "-" and not reason:
                sys.exit(f"{path}:{n}: {name}: allowed GPL paths need a reason")
            entries[name] = {
                "license": lic,
                "notices": [] if notices == "-" else [x.strip() for x in notices.split(",")],
                "allowed": None if allowed == "-" else re.compile(allowed),
                "reason": reason,
            }
    return entries


def tarballs(d):
    sub = os.path.join(d, "contrib")
    if os.path.isdir(sub):
        d = sub
    names = sorted(n for n in os.listdir(d) if TARBALL.search(n))
    if not names:
        sys.exit(f"contrib-license-scan: no contrib tarballs in {d}")
    return [(n, os.path.join(d, n)) for n in names]


def members(path):
    if zipfile.is_zipfile(path):
        sys.exit(f"contrib-license-scan: {os.path.basename(path)} is a zip archive – only tar archives "
                 "are supported; extend members() before such a contrib is used")
    try:
        tf = tarfile.open(path)
    except tarfile.TarError as e:
        sys.exit(f"contrib-license-scan: cannot read {os.path.basename(path)} as a tar archive: {e}")
    with tf:
        for m in tf:
            if m.isfile():
                yield tf, m


def check(listfile, d):
    entries = load_list(listfile)
    failed = False
    count = 0
    for name, path in tarballs(d):
        count += 1
        if zipfile.is_zipfile(path):
            print(f"GPL: {name}: zip archive – only tar archives can be checked (extend members())")
            failed = True
            continue
        entry = entries.get(name)
        if entry is None:
            print(f"GPL: {name}: not in {os.path.basename(listfile)} (review its license, then add it)")
            failed = True
            continue
        allowed_hits = 0
        findings = 0
        for tf, m in members(path):
            if os.path.splitext(m.name)[1] not in SOURCE_EXT:
                continue
            head = tf.extractfile(m).read(HEAD_BYTES).decode("utf-8", "replace")
            if not is_gpl(head):
                continue
            rel = m.name.split("/", 1)[1] if "/" in m.name else m.name
            if entry["allowed"] and entry["allowed"].search(rel):
                allowed_hits += 1
            else:
                print(f"GPL: {name}: {rel}")
                findings += 1
        if findings:
            failed = True
        else:
            note = f"; {allowed_hits} GPL file(s) allowed: {entry['reason']}" if allowed_hits else ""
            print(f"ok   {name} ({entry['license']}{note})")
    if failed:
        print(f"contrib-license-scan: FAILED for {d}")
        return 1
    print(f"contrib-license-scan: OK, {count} contribs without GPL in their library sources")
    return 0


def notices(listfile, d):
    entries = load_list(listfile)
    for name, path in tarballs(d):
        entry = entries.get(name)
        if entry is None:
            sys.exit(f"contrib-license-scan: {name} not in {listfile}")
        if not entry["notices"]:
            continue
        wanted = {f: None for f in entry["notices"]}
        for tf, m in members(path):
            rel = m.name.split("/", 1)[1] if "/" in m.name else m.name
            if rel in wanted:
                wanted[rel] = tf.extractfile(m).read().decode("utf-8", "replace")
        missing = [f for f, text in wanted.items() if text is None]
        if missing:
            sys.exit(f"contrib-license-scan: {name}: missing {', '.join(missing)}")
        label = TARBALL.sub("", name)
        print()
        print(f"--- {label} ({entry['license']}) ---")
        for f, text in wanted.items():
            print()
            print(text.rstrip("\n"))
    return 0


def main(argv):
    if len(argv) != 4 or argv[1] not in ("check", "notices"):
        sys.exit(__doc__.strip().splitlines()[2] + "\n       " + __doc__.strip().splitlines()[3])
    return (check if argv[1] == "check" else notices)(argv[2], argv[3])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
