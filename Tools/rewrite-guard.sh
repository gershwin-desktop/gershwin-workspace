#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Clean-room guard for the rewrite tree (Documentation/rewrite/PLAN.md,
# section 3).  Fails when a file under rewrite/
#
#   - is source or build input without an SPDX header that allows
#     BSD-2-Clause;
#   - includes or imports, by a quoted path, a file outside rewrite/;
#   - includes or imports a header of an inherited framework by its
#     framework name (<FSNode/...>, <Operation/...>, ...);
#   - names a file outside rewrite/ in a GNUmakefile, unless that file is
#     on the reuse whitelist rewrite/REUSE.txt or part of the shared test
#     protocol in Tests/Contract.
#
# A reused file is copied into rewrite/ from the whitelist, so its own
# imports are local again.  Run from anywhere: sh Tools/rewrite-guard.sh

cd "$(dirname "$0")/.." || exit 2
[ -d rewrite ] || { echo "no rewrite/ tree" >&2; exit 2; }

# Absolute path of an existing file, without GNU realpath options.
abspath() {
  if [ -d "$1" ]; then (cd "$1" && pwd -P)
  else echo "$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")"; fi
}

whitelisted() { grep -qxF "$1" rewrite/REUSE.txt; }

# The frameworks and libraries of the inherited tree.
inherited='FSNode|Operation|Inspector|DBKit|GWMetadata|GSMetadata|DSStore|Workspace'

# Build outputs are skipped, and so is the GNUmakefile gnustep-tests writes
# into every suite directory (the one next to a TestInfo marker).
sources=$(find rewrite \( -name obj -o -name derived_src -o -name '*.framework' -o -name '*.app' \) \
  -prune -o -type f \( -name '*.m' -o -name '*.h' -o -name '*.c' \
  -o -name 'GNUmakefile*' -o -name '*.sh' -o -name '*.py' \) -print | sort |
  while read -r f; do
    case $f in */GNUmakefile) [ -e "$(dirname "$f")/TestInfo" ] && continue ;; esac
    echo "$f"
  done)

for f in $sources; do
  head -n 12 "$f" | grep -q 'SPDX-License-Identifier:.*BSD-2-Clause' ||
    echo "FAIL: $f has no SPDX header that allows BSD-2-Clause"

  case $f in
    *.m|*.h|*.c)
      dir=$(dirname "$f")
      # Quoted includes resolve against the file's own directory first.
      grep -E '^[[:space:]]*#[[:space:]]*(import|include)[[:space:]]*"' "$f" |
        sed 's/^[^"]*"\([^"]*\)".*/\1/' |
        while read -r inc; do
          case $inc in
            /*) target=$inc ;;
            *) target=$dir/$inc ;;
          esac
          if [ -e "$target" ]; then
            real=$(abspath "$target")
            case $real in
              "$PWD"/rewrite/*) ;;
              *) echo "FAIL: $f includes \"$inc\", which is outside rewrite/" ;;
            esac
          fi
        done
      grep -nE "^[[:space:]]*#[[:space:]]*(import|include)[[:space:]]*<($inherited)/" "$f" |
        while IFS= read -r line; do
          echo "FAIL: $f:$line names an inherited framework"
        done
      ;;
    */GNUmakefile*)
      dir=$(dirname "$f")
      grep -oE '(\.\./)+[A-Za-z0-9_./+-]+' "$f" | sort -u |
        while read -r ref; do
          # Build outputs do not exist yet; their nearest existing parent
          # tells whether they are inside rewrite/.
          near=$dir/${ref%/}
          while [ ! -e "$near" ]; do near=$(dirname "$near"); done
          case $(abspath "$near") in
            "$PWD"/rewrite|"$PWD"/rewrite/*) continue ;;
          esac
          [ -e "$dir/$ref" ] || { echo "FAIL: $f names $ref, which does not exist"; continue; }
          target=$(abspath "$dir/$ref")
          rel=${target#"$PWD"/}
          # The test protocol is shared by both applications on purpose
          # (PLAN section 6.1); every file there is BSD-2-Clause only.
          case $rel in
            Tests/Contract|Tests/Contract/*) continue ;;
          esac
          whitelisted "$rel" || echo "FAIL: $f names $ref, outside rewrite/ and not whitelisted"
        done
      ;;
  esac
done > "guard.out.$$"

# The pipelines above run in subshells, so the findings are counted here.
fails=$(grep -c '^FAIL' guard.out.$$)
cat guard.out.$$
rm -f guard.out.$$

if [ $fails -gt 0 ]; then
  echo "rewrite guard: $fails problem(s)"
  exit 1
fi
echo "rewrite guard: $(echo "$sources" | grep -c .) files clean"
