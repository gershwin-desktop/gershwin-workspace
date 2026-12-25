#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The Git extension: the Git submenu and the changed-files badge
# (Extensions.md, S-EXT-101 to S-EXT-108).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = Git
BUNDLE_EXTENSION = .gwext
BUNDLE_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/WorkspaceNext/Extensions
Git_PRINCIPAL_CLASS = GWGitExtension
Git_OBJC_FILES = GWGitExtension.m GWGitRules.m

# The extension interface is one header of the application; nothing of
# the application is linked.
ADDITIONAL_INCLUDE_DIRS += -I../../Workspace
Git_BUNDLE_LIBS += -lgnustep-gui -lgnustep-base

# The change events stream follows a counted tree (S-EXT-107).
CORESERVICES_DIR = $(CURDIR)/../../CoreServices/GWCoreServices.framework/Versions/1
Git_BUNDLE_LIBS += -L$(CORESERVICES_DIR) -lGWCoreServices

# The strings the user reads, in each language (S-SHELL-400); looked up
# in this bundle, which its principal class names.
Git_LANGUAGES = English German
Git_LOCALIZED_RESOURCE_FILES = Localizable.strings
ADDITIONAL_CPPFLAGS += -DGW_LOCALIZATION_CLASS=GWGitExtension

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall

include $(GNUSTEP_MAKEFILES)/bundle.make
