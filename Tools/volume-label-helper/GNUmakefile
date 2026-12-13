# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter

include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# A C tool: it runs as root through sudo, which drops LD_LIBRARY_PATH, so it
# links nothing from GNUstep and needs no wrapper to find its libraries.
CTOOL_NAME = volume-label-helper

volume-label-helper_C_FILES = main.c

volume-label-helper_INSTALL_DIR = $(GNUSTEP_SYSTEM_TOOLS)

include $(GNUSTEP_MAKEFILES)/ctool.make
