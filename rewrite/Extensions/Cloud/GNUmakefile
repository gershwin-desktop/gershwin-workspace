#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The Cloud extension: the Cloud submenu over rclone's remote control
# daemon (Extensions.md, S-EXT-201 to S-EXT-209).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = Cloud
BUNDLE_EXTENSION = .gwext
BUNDLE_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/WorkspaceNext/Extensions
Cloud_PRINCIPAL_CLASS = GWCloudExtension
Cloud_OBJC_FILES = GWCloudExtension.m GWCloudRules.m CloudRCClient.m CloudSignIn.m

# The extension interface is one header of the application; nothing of
# the application is linked.
ADDITIONAL_INCLUDE_DIRS += -I../../Workspace
Cloud_BUNDLE_LIBS += -lgnustep-gui -lgnustep-base

# File events tell when the Sharing preferences turn Cloud Storage on or off.
CORESERVICES_DIR = $(CURDIR)/../../CoreServices/GWCoreServices.framework/Versions/1
Cloud_BUNDLE_LIBS += -L$(CORESERVICES_DIR) -lGWCoreServices

# The strings the user reads, in each language (S-SHELL-400); looked up
# in this bundle, which its principal class names.
Cloud_LANGUAGES = English German
Cloud_LOCALIZED_RESOURCE_FILES = Localizable.strings
ADDITIONAL_CPPFLAGS += -DGW_LOCALIZATION_CLASS=GWCloudExtension

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall
# The reused rclone client and sign-in count references by hand.
CloudRCClient.m_FILE_FLAGS += -fno-objc-arc
CloudSignIn.m_FILE_FLAGS += -fno-objc-arc

include $(GNUSTEP_MAKEFILES)/bundle.make
