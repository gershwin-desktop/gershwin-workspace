#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The extensions of WorkspaceNext (Documentation/rewrite/specs/Extensions.md):
# bundles with the suffix .gwext, installed where only WorkspaceNext looks,
# Library/WorkspaceNext/Extensions of the system domain, never into the
# shipping application's Library/Bundles.

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

SUBPROJECTS = Git Cloud

include $(GNUSTEP_MAKEFILES)/aggregate.make

# The extension interface is installed for extensions built outside this
# tree, which import <WorkspaceNext/GWExtension.h> (S-EXT-028).
EXTENSION_HEADERS_DIR = $(DESTDIR)$(GNUSTEP_SYSTEM_HEADERS)/WorkspaceNext

after-install::
	$(ECHO_NOTHING)$(MKDIRS) $(EXTENSION_HEADERS_DIR); \
	$(INSTALL_DATA) ../Workspace/GWExtension.h $(EXTENSION_HEADERS_DIR)/GWExtension.h$(END_ECHO)

after-uninstall::
	$(ECHO_NOTHING)rm -f $(EXTENSION_HEADERS_DIR)/GWExtension.h; \
	rmdir $(EXTENSION_HEADERS_DIR) 2>/dev/null || true$(END_ECHO)
