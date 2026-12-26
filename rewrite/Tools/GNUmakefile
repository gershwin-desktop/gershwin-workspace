#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The eject and umount commands that announce an unmount to the desktop
# before the system's own command runs (S-DESK-043).  They install into
# the system Tools folder, which the session's search path and sudo's
# secure path put ahead of the system's directories.

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

CTOOL_NAME = eject umount
eject_C_FILES = GWUnmountTool.c
umount_C_FILES = GWUnmountTool.c

include $(GNUSTEP_MAKEFILES)/ctool.make
