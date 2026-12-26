#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The command-line tools of WorkspaceNext.  They install into the system
# Tools folder, under the names of the shipping application's copies,
# which they stand in for (rewrite/GNUmakefile):
#
# - eject and umount announce an unmount to the desktop before the
#   system's own command runs (S-DESK-043); the session's search path and
#   sudo's secure path put that folder ahead of the system's directories;
# - wopen opens paths in the running Workspace (S-PLAT-730).

include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

CTOOL_NAME = eject umount
eject_C_FILES = GWUnmountTool.c
umount_C_FILES = GWUnmountTool.c

TOOL_NAME = wopen
wopen_OBJC_FILES = wopen.m GWOpenCommand.m
GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall

include $(GNUSTEP_MAKEFILES)/ctool.make
include $(GNUSTEP_MAKEFILES)/tool.make
