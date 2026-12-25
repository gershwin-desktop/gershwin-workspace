#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Prints how many seconds each contract test file ran, "file seconds" a
# line, from the logs run-contract.sh kept (the contract log artifacts of
# CI): the longest of all logs given, plus a second for its build.  For
# refreshing a column of contract-timings.txt:
#
#   sh Tests/contract-timings.sh contract-logs-old-*/ > old.txt

[ $# -gt 0 ] || { echo "usage: contract-timings.sh <log directory>..." >&2; exit 2; }
for d in "$@"; do
  cat "$d"/Contract-*-tests.log
done | awk '
  /^Running Contract\/.*\.\.\.$/ {
    file = $2
    sub(/\.\.\.$/, "", file)
    next
  }
  /^real[ \t]/ && file != "" {
    t = $2
    m = t
    sub(/m.*/, "", m)
    s = t
    sub(/^[0-9]*m/, "", s)
    sub(/s$/, "", s)
    secs = m * 60 + s
    if (secs > best[file]) {
      best[file] = secs
    }
    file = ""
  }
  END {
    for (f in best) {
      printf "%s %d\n", f, int(best[f] + 1.5)
    }
  }' | LC_ALL=C sort
