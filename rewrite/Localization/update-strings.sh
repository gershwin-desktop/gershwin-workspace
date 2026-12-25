#!/bin/sh
#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Brings the Localizable.strings of every part of the rewrite up to date
# with the keys its sources name (S-SHELL-400): new keys are added,
# flagged untranslated, translations are kept, and keys no source names any
# more are dropped.  Run as "make update-strings" in rewrite/, with GNUstep's
# make_strings on the path.
#
# make_strings knows the toolkit's own macros only, so each source is
# copied with GWLocalized and GWLocalizedNoop renamed to the toolkit's
# NSLocalizedString and NSLocalizedStaticString, which take the same
# arguments; the copies keep their names, so the comments of the strings
# files name the real files and lines.

set -e

here=$(cd "$(dirname "$0")/.." && pwd)
languages="English German"
parts="Core Platform Workspace Extensions/Git Extensions/Cloud"

command -v make_strings >/dev/null 2>&1 || {
  echo "update-strings.sh: make_strings not found; source GNUstep.sh first" >&2
  exit 1
}

work=$(mktemp -d "${TMPDIR:-/tmp}/gwstrings.XXXXXX")
trap 'rm -rf "$work"' EXIT INT TERM

for part in $parts; do
  dir=$here/$part
  copy=$work/$part
  mkdir -p "$copy"
  for source in "$dir"/*.m; do
    sed -e 's/GWLocalizedNoop(/NSLocalizedStaticString(/g' \
      -e 's/GWLocalized(/NSLocalizedString(/g' "$source" >"$copy/$(basename "$source")"
  done
  for language in $languages; do
    mkdir -p "$copy/$language.lproj" "$dir/$language.lproj"
    if [ -f "$dir/$language.lproj/Localizable.strings" ]; then
      cp "$dir/$language.lproj/Localizable.strings" "$copy/$language.lproj/"
    fi
  done
  # make_strings writes no file for a part that names no key.
  if grep -q 'GWLocalized' "$dir"/*.m; then
    (cd "$copy" && make_strings --aggressive-remove -L "$languages" *.m)
    for language in $languages; do
      cp "$copy/$language.lproj/Localizable.strings" "$dir/$language.lproj/Localizable.strings"
    done
  else
    for language in $languages; do
      echo "/* $part names no strings yet. */" >"$dir/$language.lproj/Localizable.strings"
    done
  fi
done
