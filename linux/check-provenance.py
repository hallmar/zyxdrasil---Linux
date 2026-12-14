#!/usr/bin/env python3
"""check-provenance.py: is any of Verdandi's own code in this tree?

Verdandi (the macOS port of norns, github.com/ha1dcre/verdandi) contains all of norns as
well as its own work. This compares the files given (by default the whole repository, but
not third-party/ or the shipped Zyxdrasil script) with Verdandi's own lines: the lines of
Verdandi that are not in upstream norns. Lines are compared without whitespace; short and
trivial lines (braces, "end", "return", includes of a header, ...) don't count.

  linux/check-provenance.py --verdandi <verdandi checkout> [--norns <norns tree>] [path ...]

  --norns     upstream norns, default third-party/norns (v3.0.2, as pinned)
  --allow     a file of accepted coincidences, default linux/provenance-allow.txt: one
              line per entry, "<line without whitespace>  # why"
  --quiet     only the summary
  --lines     each matching line too, with its line number

A patch (.patch, .diff) is checked on the lines it adds, without their "+": the others
are norns' own.

Exit status 1 when a checked file has Verdandi's own lines, so CI can run it.
Verdandi at 420b55c499c3b8abc69b8e0acbeff0b8e0119aa1 (its main branch, as Skuld forked it).
"""

import argparse
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP_DIRS = {".git", "build", "build-new", "deps", "dist", "third-party", "zyxdrasil", "__pycache__"}
MIN_LEN = 16  # shorter lines (without whitespace) are too common to tell anything
TRIVIAL = re.compile(r"^[\W_]*$|^(#include|#import|#pragma|#endif|#else|#ifdef|#ifndef|import |from )")


def norm(line):
    return re.sub(r"\s+", "", line)


def text_lines(path):
    try:
        with open(path, "rb") as f:
            data = f.read(4 << 20)
    except OSError:
        return None
    if b"\0" in data:
        return None
    try:
        return data.decode("utf-8").splitlines()
    except UnicodeDecodeError:
        return None


def walk(root):
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x not in SKIP_DIRS and not x.startswith(".waf")]
        for name in files:
            yield os.path.join(d, name)


def counted(n):
    return len(n) >= MIN_LEN and not TRIVIAL.match(n)


def line_set(root):
    s = set()
    for p in walk_all(root):
        lines = text_lines(p)
        if lines:
            s.update(n for n in map(norm, lines) if counted(n))
    return s


def walk_all(root):
    for d, dirs, files in os.walk(root):
        dirs[:] = [x for x in dirs if x != ".git"]
        for name in files:
            yield os.path.join(d, name)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--verdandi", required=True)
    ap.add_argument("--norns", default=os.path.join(REPO, "third-party", "norns"))
    ap.add_argument("--allow", default=os.path.join(REPO, "linux", "provenance-allow.txt"))
    ap.add_argument("--quiet", action="store_true")
    ap.add_argument("--lines", action="store_true")
    ap.add_argument("paths", nargs="*")
    a = ap.parse_args()

    for d in (a.verdandi, a.norns):
        if not os.path.isdir(d) or not os.listdir(d):
            sys.exit(f"check-provenance: {d} is missing or empty")
    norns = line_set(a.norns)
    verdandi_own = line_set(a.verdandi) - norns
    allowed = set()
    if os.path.exists(a.allow):
        for line in open(a.allow, encoding="utf-8"):
            if line.startswith("# ") or not line.strip():
                continue  # a comment
            entry = line.split("  #", 1)[0].strip()
            if entry:
                allowed.add(norm(entry))
    verdandi_own -= allowed

    files = []
    for p in a.paths or [REPO]:
        p = os.path.abspath(p)
        files += [p] if os.path.isfile(p) else sorted(walk(p))

    total, bad = 0, []
    for p in files:
        lines = text_lines(p)
        if not lines:
            continue
        if p.endswith((".patch", ".diff")):
            # only what the patch adds; the rest is the file as norns has it
            lines = [l[1:] if l.startswith("+") and not l.startswith("+++") else "" for l in lines]
        hits, run, longest, found = 0, 0, 0, []
        for i, line in enumerate(lines, 1):
            if norm(line) in verdandi_own:
                hits += 1
                run += 1
                longest = max(longest, run)
                found.append((i, line.strip()))
            else:
                run = 0
        if hits:
            total += hits
            bad.append((os.path.relpath(p, REPO), hits, len(lines), longest, found))
    bad.sort(key=lambda b: -b[1])
    if not a.quiet:
        for name, hits, n, longest, found in bad:
            print(f"{hits:6d} of {n:5d} lines  (longest run {longest:3d})  {name}")
            if a.lines:
                for i, line in found:
                    print(f"         {i:5d}: {line}")
    print(f"check-provenance: {len(files)} files checked, {len(bad)} with Verdandi's own lines, "
          f"{total} lines in all ({len(verdandi_own)} lines are Verdandi's own)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
