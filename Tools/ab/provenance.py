#!/usr/bin/env python3
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
"""Provenance audit for the BSD-2-Clause Workspace rewrite (task T-001).

For every product source file (.m, .h, .c outside Tests/) decide whether it
may be copied 1:1 into rewrite/.  Inputs are the git history of this
repository (HEAD) and a clone of upstream GWorkspace, the pure GPL origin of
the inherited code.

Usage, from the repository root:
    python3 Tools/ab/provenance.py [--upstream PATH]

Writes, deterministically:
    Documentation/rewrite/provenance.tsv     one row per file
    Documentation/rewrite/blocking-lines.tsv one row per blocking line range
    rewrite/REUSE.txt                        files whose verdict is "reuse"

Rules (see Documentation/rewrite/PLAN.md, sections 2.2 and 3):
- header_class: "inherited" when the header names the FSF, Sersale or a GPL
  licence, or when at least half of its distinct non-trivial lines occur in
  one upstream file of the same basename; "ours" when it has an SPDX line;
  otherwise "unmarked".
- A line is GPL-origin when git blame (-w -C -C -M) traces it to a root
  commit and either the origin file (at that commit) is inherited, or the
  line occurs in upstream GWorkspace in a file of the same basename.
  Trivial lines (fewer than 15 non-space characters) never count.
- A line is rewrite-author when blame attributes it to mrtonik, wainohito,
  pkgdemon, pkdemon or Nick Ermakov.  Blank lines never count.
- Verdict: "reuse" when the header is ours and no line blocks; "reuse-after-fix"
  when the header is ours and fewer than 30 lines block; otherwise "rewrite".

Requires python3 and git only; uses the standard library.
"""

import argparse
import concurrent.futures
import os
import re
import subprocess
from pathlib import Path

REWRITE_NAMES = frozenset({"mrtonik", "wainohito", "pkgdemon", "pkdemon", "nick ermakov"})
REWRITE_MAILS = frozenset(
    {"mrtonik@mailbox.org", "340108597+wainohito@users.noreply.github.com", "e@41q.ru"}
)
FSF_PHRASES = (
    "free software foundation",
    "sersale",
    "gnu general public",
    "gnu lesser general",
    "gnu library general",
    "gnu free documentation license",
)
SOURCE_SUFFIXES = (".m", ".h", ".c")
HEADER_SCAN_LINES = 60
TRIVIAL_MIN_CHARS = 15
OVERLAP_THRESHOLD = 0.5
MIN_OVERLAP_LINES = 5
REUSE_AFTER_FIX_MAX = 30
WORKERS = 8
# Clone once with:
#   git clone --bare https://github.com/gnustep/apps-gworkspace.git <dir>
# and pass <dir> with --upstream or GWORKSPACE_UPSTREAM.
DEFAULT_UPSTREAM = None


def run_git(repo, args, data=None):
    result = subprocess.run(
        ["git", "-C", str(repo)] + args,
        input=data,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=True,
    )
    return result.stdout


def normalize(text):
    return " ".join(text.split())


def is_trivial(norm):
    return len(norm.replace(" ", "")) < TRIVIAL_MIN_CHARS


def distinct_nontrivial(lines):
    result = set()
    for line in lines:
        norm = normalize(line)
        if norm and not is_trivial(norm):
            result.add(norm)
    return result


def header_class(lines):
    head = lines[:HEADER_SCAN_LINES]
    has_spdx = any("SPDX-License-Identifier" in line for line in head)
    body = " ".join(line.lower() for line in head if "SPDX-License-Identifier" not in line)
    if any(phrase in body for phrase in FSF_PHRASES) or re.search(r"\bgpl\b", body):
        return "inherited"
    return "ours" if has_spdx else "unmarked"


def overlap_ratio(lines, blob_sets):
    own = distinct_nontrivial(lines)
    if len(own) < MIN_OVERLAP_LINES or not blob_sets:
        return 0.0
    return max(len(own & blob) for blob in blob_sets) / len(own)


def parse_blame(text):
    entries = []
    current = None
    for line in text.split("\n"):
        if line.startswith("\t"):
            if current is not None:
                current["content"] = line[1:]
                entries.append(current)
            current = None
        elif current is None:
            match = re.match(r"([0-9a-f]{40}) (\d+) (\d+)", line)
            if match:
                current = {"sha": match.group(1), "filename": "", "author": "", "mail": ""}
        else:
            key, _, value = line.partition(" ")
            if key == "filename":
                current["filename"] = value
            elif key == "author":
                current["author"] = value
            elif key == "author-mail":
                current["mail"] = value.strip("<>")
    return entries


def blame_file(repo, path):
    data = run_git(
        repo,
        ["blame", "-w", "-C", "-C", "-M", "--line-porcelain", "HEAD", "--", path],
    )
    return parse_blame(data.decode("utf-8", "replace"))


def is_rewrite_author(entry):
    return entry["author"].lower() in REWRITE_NAMES or entry["mail"].lower() in REWRITE_MAILS


def build_upstream(upstream, basenames):
    """Return (lineset, blob_sets): normalized non-trivial lines per basename."""
    listing = run_git(upstream, ["rev-list", "--all", "--objects"]).decode("utf-8", "replace")
    wanted = {}
    for entry in listing.splitlines():
        sha, _, path = entry.partition(" ")
        if not path or not path.endswith(SOURCE_SUFFIXES):
            continue
        base = os.path.basename(path)
        if base in basenames:
            wanted.setdefault(sha, set()).add(base)

    shas = sorted(wanted)
    lineset = {}
    blob_sets = {}
    if not shas:
        return lineset, blob_sets
    data = run_git(upstream, ["cat-file", "--batch"], data=("\n".join(shas) + "\n").encode())
    pos = 0
    while pos < len(data):
        eol = data.index(b"\n", pos)
        header = data[pos:eol].split()
        pos = eol + 1
        if len(header) != 3:
            continue
        size = int(header[2])
        content = data[pos : pos + size].decode("utf-8", "replace")
        pos += size + 1
        nontrivial = distinct_nontrivial(content.splitlines())
        for base in wanted.get(header[0].decode(), ()):
            lineset.setdefault(base, set()).update(nontrivial)
            blob_sets.setdefault(base, []).append(nontrivial)
    return lineset, blob_sets


def origin_is_inherited(repo, blob_sets, origin):
    sha, filename = origin
    try:
        text = run_git(repo, ["show", f"{sha}:{filename}"]).decode("utf-8", "replace")
    except subprocess.CalledProcessError:
        return origin, False
    lines = text.splitlines()
    inherited = header_class(lines) == "inherited" or (
        overlap_ratio(lines, blob_sets.get(os.path.basename(filename), []))
        >= OVERLAP_THRESHOLD
    )
    return origin, inherited


def analyse_file(path, entries, roots, lineset, blob_sets, origin_inherited):
    lines = [entry["content"] for entry in entries]
    hclass = header_class(lines)
    if hclass != "inherited":
        if overlap_ratio(lines, blob_sets.get(os.path.basename(path), [])) >= OVERLAP_THRESHOLD:
            hclass = "inherited"

    gpl_count = 0
    author_count = 0
    reasons = []
    for entry in entries:
        norm = normalize(entry["content"])
        reason = None
        if norm:
            if entry["sha"] in roots and not is_trivial(norm):
                origin = (entry["sha"], entry["filename"])
                base = os.path.basename(entry["filename"])
                if origin_inherited.get(origin) or norm in lineset.get(base, ()):
                    gpl_count += 1
                    reason = "gpl-origin:" + entry["filename"]
            if is_rewrite_author(entry):
                author_count += 1
                if reason is None:
                    reason = "author:" + entry["author"]
        reasons.append(reason)

    blocking = sum(1 for reason in reasons if reason is not None)
    if hclass != "ours":
        verdict = "rewrite"
    elif blocking == 0:
        verdict = "reuse"
    elif blocking < REUSE_AFTER_FIX_MAX:
        verdict = "reuse-after-fix"
    else:
        verdict = "rewrite"

    ranges = []
    for number, reason in enumerate(reasons, 1):
        if reason is None:
            continue
        if ranges and ranges[-1][2] == reason and ranges[-1][1] == number - 1:
            ranges[-1][1] = number
        else:
            ranges.append([number, number, reason])

    row = (path, hclass, len(entries), gpl_count, author_count, verdict)
    return row, ranges


def read_holds(path):
    """Paths of the hold list: tab-separated path and reason, # comments."""
    holds = set()
    if path.exists():
        for line in path.read_text(encoding="utf-8").splitlines():
            if line.strip() and not line.startswith("#"):
                holds.add(line.split("\t", 1)[0].strip())
    return holds


def main():
    script_repo = Path(__file__).resolve().parents[2]
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--repo", default=str(script_repo), help="repository root")
    parser.add_argument(
        "--upstream",
        default=os.environ.get("GWORKSPACE_UPSTREAM", DEFAULT_UPSTREAM),
        help="bare clone of upstream GWorkspace",
    )
    args = parser.parse_args()
    if not args.upstream:
        parser.error(
            "no upstream clone: git clone --bare "
            "https://github.com/gnustep/apps-gworkspace.git <dir>, then pass "
            "--upstream <dir> or set GWORKSPACE_UPSTREAM"
        )
    repo = Path(args.repo)
    upstream = Path(args.upstream)

    roots = set(run_git(repo, ["rev-list", "--max-parents=0", "HEAD"]).decode().split())
    listed = run_git(repo, ["ls-files"]).decode("utf-8", "replace").splitlines()
    files = sorted(
        p for p in listed if p.endswith(SOURCE_SUFFIXES) and not p.startswith("Tests/")
    )

    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        blames = dict(zip(files, pool.map(lambda p: blame_file(repo, p), files)))

    origins = sorted(
        {
            (entry["sha"], entry["filename"])
            for entries in blames.values()
            for entry in entries
            if entry["sha"] in roots
        }
    )
    basenames = {os.path.basename(p) for p in files}
    basenames |= {os.path.basename(filename) for _, filename in origins}
    lineset, blob_sets = build_upstream(upstream, basenames)

    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
        origin_inherited = dict(
            pool.map(lambda o: origin_is_inherited(repo, blob_sets, o), origins)
        )

    rows = []
    blocks = []
    for path in files:
        row, ranges = analyse_file(
            path, blames[path], roots, lineset, blob_sets, origin_inherited
        )
        rows.append(row)
        for first, last, reason in ranges:
            blocks.append((path, first, last, reason))

    out_dir = repo / "Documentation" / "rewrite"
    out_dir.mkdir(parents=True, exist_ok=True)
    with open(out_dir / "provenance.tsv", "w", encoding="utf-8") as handle:
        handle.write("path\theader_class\tlines\tgpl_origin_lines\trewrite_author_lines\tverdict\n")
        for row in rows:
            handle.write("\t".join(str(field) for field in row) + "\n")

    with open(out_dir / "blocking-lines.tsv", "w", encoding="utf-8") as handle:
        handle.write("path\tfirst_line\tlast_line\treason\n")
        for path, first, last, reason in blocks:
            handle.write(f"{path}\t{first}\t{last}\t{reason}\n")

    reuse = [row[0] for row in rows if row[5] == "reuse"]
    # Files on the hand-kept hold list (for example ports of third-party code
    # whose licence notice is still missing) stay off REUSE.txt until their
    # entry is removed; the clean-room rules cannot see such origins in git.
    holds = read_holds(out_dir / "reuse-holds.tsv")
    reuse = [path for path in reuse if path not in holds]
    rewrite_dir = repo / "rewrite"
    rewrite_dir.mkdir(exist_ok=True)
    with open(rewrite_dir / "REUSE.txt", "w", encoding="utf-8") as handle:
        handle.write("# SPDX-License-Identifier: BSD-2-Clause\n")
        handle.write("# Copyright (c) 2026 Simon Peter\n")
        handle.write("#\n")
        handle.write("# Generated by T-001 (Tools/ab/provenance.py). Do not edit by hand; rerun the script.\n")
        handle.write("# Each path below may be copied into rewrite/ unchanged: it has an SPDX header\n")
        handle.write("# and no line traces to GPL-origin code or to a rewrite author.\n")
        handle.write("# Paths are relative to the repository root.\n")
        for path in sorted(reuse):
            handle.write(path + "\n")

    verdicts = {}
    for row in rows:
        verdicts[row[5]] = verdicts.get(row[5], 0) + 1
    print(f"files: {len(rows)}  " + "  ".join(f"{k}: {v}" for k, v in sorted(verdicts.items())))


if __name__ == "__main__":
    main()
