#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# CI only: hands the installed /System from the job that builds it to the
# jobs that test it, in layers, so each test sees /System as it was when
# that test ran in one long job (the old app's unit suites before the
# window manager and theme were installed, the old app's contract suites
# before WorkspaceNext was).  Linux with GNU find and zstd.  Run as root.
#
#   ci-system-layer.sh save <file.tar.zst>   all of /System the first time,
#                                            then what changed since the
#                                            last save
#   ci-system-layer.sh load <file.tar.zst>... unpack layers into /, in order
#
# A layer holds every file, link and directory whose status changed since
# the last save (ctime, which an install cannot carry over from the source
# tree the way it carries modification times); files removed in between
# are not recorded, the installs layered here only add and replace.

set -e
mark=/var/tmp/ci-system-layer.mark

case "${1:-}" in
  save)
    out=${2:?usage: ci-system-layer.sh save <file.tar.zst>}
    mkdir -p "$(dirname "$out")"
    if [ -f "$mark" ]; then
      (cd / && find System -cnewer "$mark" -print0 |
        tar --null --no-recursion -T - -cf -) | zstd -q -T0 -3 >"$out"
    else
      tar -C / -cf - System | zstd -q -T0 -3 >"$out"
    fi
    # A file written in the same clock tick as the mark would not count
    # as newer, so the next install starts a second later.
    touch "$mark"
    sleep 1
    echo "saved $(du -h "$out" | cut -f1) of /System to $out"
    ;;
  load)
    shift
    [ $# -gt 0 ] || { echo "usage: ci-system-layer.sh load <file.tar.zst>..." >&2; exit 2; }
    for f in "$@"; do
      zstd -q -d -c "$f" | tar -C / -xpf -
      echo "loaded $f into /System"
    done
    ;;
  *)
    echo "usage: ci-system-layer.sh save <file.tar.zst> | load <file.tar.zst>..." >&2
    exit 2
    ;;
esac
