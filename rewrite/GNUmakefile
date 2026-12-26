#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The rewrite of Workspace (Documentation/rewrite/PLAN.md).  Built from the
# root only with "./configure --enable-rewrite", or here on its own.  It
# installs as WorkspaceNext.app with its own framework names, so it never
# collides with the shipping application.  The one exception is the
# commands of Tools: eject and umount must have the system commands' names
# to stand in for them, and they speak the same announcement as the
# shipping application's copies, so either copy serves either application
# (S-DESK-043); wopen and dsutil keep the names scripts know, and serve
# either application in the same way (S-PLAT-734).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

SUBPROJECTS = CoreServices Core Platform Workspace Extensions
# The command line unmount tools wrap programs Windows does not have.
ifneq ($(GNUSTEP_TARGET_OS),mingw32)
SUBPROJECTS += Tools
endif

include $(GNUSTEP_MAKEFILES)/aggregate.make

# "make update-strings" brings the Localizable.strings of every part up
# to date with the keys the sources name (S-SHELL-400).  gnustep-make's own
# "make strings" knows only the toolkit's macro names.
update-strings:
	sh Localization/update-strings.sh

.PHONY: update-strings
