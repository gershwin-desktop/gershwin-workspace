#!/bin/sh
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
#
# Waits up to three seconds for one icon of a Workspace window to come before
# another in reading order: on an earlier row, or further left on the same
# row.  Icons glide to their new places after a Clean Up, so a single look
# straight after the click would catch them on the way.
#
# usage: icon_ahead_of.sh <window title> <first icon> <second icon>

window=$1
first=$2
second=$3

pid=$(pgrep -u "$(id -u)" -x Workspace)
if [ -z "$pid" ]; then
  echo "icon_ahead_of: Workspace is not running" >&2
  exit 1
fi

i=0
while [ $i -lt 30 ]; do
  # Tree rows are tab separated: class in field 2, text in 3, screen frame
  # in 6 ("{x = 292; y = 558; ...}", y growing upwards), window in 10.  The
  # first row of a name is the icon; its label follows with its own frame.
  if drive_ui --pid "$pid" get_full_tree | awk -F '\t' \
      -v w="$window" -v a="$first" -v b="$second" '
      $2 == "FSNIcon" && $10 == w && !seen[$3]++ {
        split($6, f, /[=;]/)
        x[$3] = f[2] + 0
        y[$3] = f[4] + 0
      }
      END {
        if (!(a in x) || !(b in x)) { exit 1 }
        exit !(y[a] > y[b] || (y[a] == y[b] && x[a] < x[b]))
      }'; then
    exit 0
  fi
  sleep 0.1
  i=$((i + 1))
done

echo "icon_ahead_of: \"$first\" is not ahead of \"$second\" in \"$window\"" >&2
exit 1
