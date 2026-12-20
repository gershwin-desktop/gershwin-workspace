#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Sourced, not run: points fontconfig at the Gershwin fonts that
# ci-install-gershwin-fonts.sh installed, and stops when they are missing.
# Views measure and draw text in the desktop's own fonts (NSFont is
# Inter-Medium). They live in /System/Library/Fonts and fontconfig finds them
# only through the Gershwin fonts.conf, the same setup gershwin-system's
# Gershwin.sh and gershwin-developer's run-uitests.sh use; a stock container
# fontconfig does not look there, and a fallback font ignores the size the
# tests ask for.
export FONTCONFIG_PATH=/System/Library/Preferences
export FONTCONFIG_FILE=$FONTCONFIG_PATH/fonts.conf
if command -v fc-cache >/dev/null 2>&1; then
  fc-cache -f /System/Library/Fonts >/dev/null 2>&1
fi
# An installed system names Inter-Medium as NSFont in gershwin-system's
# global defaults; without it GNUstep asks for Helvetica, which the Gershwin
# fonts.conf does not provide, and a menu then has no font to measure with.
defaults write NSGlobalDomain NSFont Inter-Medium
defaults write NSGlobalDomain NSFontSize 13
if [ -z "$(fc-list Inter 2>/dev/null | head -n 1)" ]; then
  echo "FATAL: the Gershwin fonts (Inter in /System/Library/Fonts, via $FONTCONFIG_FILE) are not installed; the view suites need them" >&2
  return 1 2>/dev/null || exit 1
fi
