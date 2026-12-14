# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# A C tool against the system's DiskArbitration: it must not see GNUstep's
# own CoreFoundation and dispatch headers or libraries, which share names
# with the system's but are different implementations.
CTOOL_NAME = gw-diskarb

gw-diskarb_C_FILES = main.c

# The system headers have to be searched before the GNUstep ones, whose
# dispatch headers would otherwise win. gnustep-config puts the GNUstep
# header directory into CPPFLAGS, ahead of every directory named here, and a
# C tool needs nothing else from it. -nostdlibinc makes clang honor
# -I/usr/include in this position instead of keeping it last as a system
# directory.
CPPFLAGS =
ADDITIONAL_INCLUDE_DIRS = -I/usr/include
ADDITIONAL_CFLAGS = -fblocks -nostdlibinc
gw-diskarb_TOOL_LIBS = -L/usr/lib/system -lDiskArbitration -lCoreFoundation \
	-lsystem_dispatch -lsystem_blocks

gw-diskarb_INSTALL_DIR = $(GNUSTEP_SYSTEM_TOOLS)

include $(GNUSTEP_MAKEFILES)/ctool.make
