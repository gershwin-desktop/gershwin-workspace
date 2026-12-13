#!/bin/sh
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
#
# Succeeds when a file's FinderInfo extended attribute carries the given
# Finder colour (bits 1-3 of byte 9: 1 Grey, 2 Green, 3 Purple, 4 Blue,
# 5 Yellow, 6 Red, 7 Orange).  Each system reads extended attributes with
# its own tool: Python's os.getxattr exists only on Linux, and FreeBSD
# ships getextattr instead.
#
# usage: finder_label_is.sh <file> <finder colour>

file=$1
want=$2
name=com.apple.FinderInfo

case $(uname -s) in
  Linux)
    byte=$(python3 -c 'import os,sys; print(os.getxattr(sys.argv[1], sys.argv[2])[9])' \
      "$file" "user.$name") || exit 1
    ;;
  FreeBSD)
    # -x prints the value as hex bytes separated by blanks.
    hex=$(getextattr -q -x user "$name" "$file" | tr -d ' \t\n') || exit 1
    byte=$(printf '%d' "0x$(printf '%s' "$hex" | cut -c19-20)")
    ;;
  *)
    echo "finder_label_is: no extended attribute reader for $(uname -s)" >&2
    exit 1
    ;;
esac

if [ $(((byte >> 1) & 7)) -ne "$want" ]; then
  echo "finder_label_is: $file has Finder colour $(((byte >> 1) & 7)), not $want" >&2
  exit 1
fi
