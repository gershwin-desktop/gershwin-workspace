#!/bin/sh
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Prints the tests.log section of every test file that failed, aborted or
# did not build: gnustep-tests' summary only names them, and the CI keeps
# no tests.log.  Usage: print-failed-tests.sh [tests.log]
awk '
  /^Testing .*\.\.\.$/ { flush(); n = 0 }
  { buf[n++] = $0 }
  /^Failed |aborted without|Error [0-9]|error:/ { bad = 1 }
  function flush(  i, from) {
    if (bad) {
      from = (n > 120) ? n - 120 : 0
      print "----- " buf[0]
      for (i = from; i < n; i++) print buf[i]
    }
    bad = 0
  }
  END { flush() }
' "${1:-tests.log}"
