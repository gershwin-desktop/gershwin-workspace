#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Prints the contract test files of one shard, one "Contract/<Suite>/t_X.m"
# a line, so CI can run the contract suites as several jobs at once.
#
#   sh Tests/contract-shard.sh <Tests dir> <old|new> <i/n> [Contract/<Suite> ...]
#
# Without suites it takes every suite under Contract/ (a directory with a
# TestInfo marker), as run-contract.sh does.  The files of all suites, in
# suite order and within a suite in the order gnustep-tests runs them, are
# cut into n runs of neighbouring files whose longest one is as short as it
# can be, by the seconds contract-timings.txt measured for each file and
# application.  Neighbours stay together so a test still mostly follows the
# tests it followed in one long run.  A file the timings do not know yet
# counts as 20 seconds.  The n shards together are every file exactly once,
# whatever the timings say; a shard may be empty when n is large.

tests=${1:?usage: contract-shard.sh <Tests dir> <old|new> <i/n> [suites]}
app=${2:?usage: contract-shard.sh <Tests dir> <old|new> <i/n> [suites]}
spec=${3:?usage: contract-shard.sh <Tests dir> <old|new> <i/n> [suites]}
shift 3

i=${spec%/*}
n=${spec#*/}
case "$i/$n" in
  */*/* | /* | */ | *[!0-9/]*)
    echo "FATAL: shard \"$spec\" is not i/n" >&2
    exit 2
    ;;
esac
[ "$n" -ge 1 ] && [ "$i" -ge 1 ] && [ "$i" -le "$n" ] || {
  echo "FATAL: shard \"$spec\" is not i/n with 1 <= i <= n" >&2
  exit 2
}
case "$app" in
  old) col=2 ;;
  new) col=3 ;;
  *)
    echo "FATAL: application \"$app\" is neither old nor new" >&2
    exit 2
    ;;
esac

suites="$*"
if [ -z "$suites" ]; then
  for marker in "$tests"/Contract/*/TestInfo; do
    [ -f "$marker" ] || continue
    d=${marker%/TestInfo}
    suites="$suites Contract/${d##*/}"
  done
fi
[ -n "$suites" ] || { echo "FATAL: no suites under $tests/Contract" >&2; exit 1; }

# The test files are what gnustep-tests runs in a suite directory: every
# .m and .c file directly in it.
for suite in $suites; do
  [ -d "$tests/$suite" ] || { echo "FATAL: no suite $suite in $tests" >&2; exit 1; }
  (cd "$tests/$suite" && find . -name . -o -prune -type f \( -name '*.m' -o -name '*.c' \) -print) |
    sed -e 's;^\./;;' | LC_ALL=C sort | sed -e "s;^;$suite/;"
done | awk -v col="$col" -v shard="$i" -v n="$n" '
  # contract-timings.txt first: "file old-seconds new-seconds".
  NR == FNR {
    if ($0 !~ /^#/ && NF >= 3) {
      w[$1] = $col
    }
    next
  }
  {
    m++
    file[m] = $1
    cost[m] = ($1 in w) ? w[$1] + 0 : 20
    if (cost[m] < 1) {
      cost[m] = 1
    }
  }
  # How many runs of neighbours a greedy cut makes when none may be longer
  # than cap (a file longer than cap gets a run of its own).
  function runs(cap,   k, r, acc) {
    r = 1
    acc = 0
    for (k = 1; k <= m; k++) {
      if (acc > 0 && acc + cost[k] > cap) {
        r++
        acc = 0
      }
      acc += cost[k]
    }
    return r
  }
  END {
    if (m == 0) {
      exit 0
    }
    lo = 0
    hi = 0
    for (k = 1; k <= m; k++) {
      hi += cost[k]
      if (cost[k] > lo) {
        lo = cost[k]
      }
    }
    # The smallest cap that needs no more than n runs.
    while (lo < hi) {
      mid = int((lo + hi) / 2)
      if (runs(mid) <= n) {
        hi = mid
      } else {
        lo = mid + 1
      }
    }
    r = 1
    acc = 0
    for (k = 1; k <= m; k++) {
      if (acc > 0 && acc + cost[k] > lo) {
        r++
        acc = 0
      }
      acc += cost[k]
      if (r == shard) {
        print file[k]
      }
    }
  }' "$(dirname "$0")/contract-timings.txt" -
