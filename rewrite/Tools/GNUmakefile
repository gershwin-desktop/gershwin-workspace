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
# - wopen opens paths in the running Workspace (S-PLAT-730);
# - dsutil reads and changes store files (S-VIEW-390).

include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

CTOOL_NAME = eject umount
eject_C_FILES = GWUnmountTool.c
umount_C_FILES = GWUnmountTool.c

TOOL_NAME = wopen dsutil
wopen_OBJC_FILES = wopen.m GWOpenCommand.m
dsutil_OBJC_FILES = dsutil.m GWStoreCommand.m
dsutil_TOOL_LIBS += -lGWCore -lGWCoreServices
# The tree's frameworks win over installed ones (see ../Workspace/GNUmakefile).
ADDITIONAL_LDFLAGS += -L../Core/GWCore.framework/Versions/Current \
	-L../CoreServices/GWCoreServices.framework/Versions/Current
GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall

include $(GNUSTEP_MAKEFILES)/ctool.make
include $(GNUSTEP_MAKEFILES)/tool.make
