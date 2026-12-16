#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Build the spikes and run them on a private Xvfb (display :80-:89).  Run in
# the GNUstep environment from this directory; nothing is installed.

cd "$(dirname "$0")" || exit 2
gmake messages=no >build.log 2>&1 || { echo "build failed, see build.log" >&2; exit 1; }

disp=
for n in 80 81 82 83 84 85 86 87 88 89; do
  if [ ! -e "/tmp/.X11-unix/X$n" ] && [ ! -e "/tmp/.X$n-lock" ]; then
    disp=":$n"
    break
  fi
done
[ -n "$disp" ] || { echo "no free display" >&2; exit 1; }

Xvfb "$disp" -screen 0 1280x800x24 -nolisten tcp >/dev/null 2>&1 &
xpid=$!
trap 'kill $xpid 2>/dev/null' EXIT INT TERM
sleep 2
export DISPLAY="$disp"
for t in OutlineSpike BrowserSpike MetadataQuerySpike; do
  echo "== $t on $disp"
  ./obj/$t 2>&1
done
