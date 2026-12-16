#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The rewrite of Workspace (Documentation/rewrite/PLAN.md).  Built from the
# root only with "./configure --enable-rewrite", or here on its own.  It
# installs as WorkspaceNext.app with its own framework names, so it never
# collides with the shipping application.

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

SUBPROJECTS = CoreServices Core Platform Workspace Extensions

include $(GNUSTEP_MAKEFILES)/aggregate.make
