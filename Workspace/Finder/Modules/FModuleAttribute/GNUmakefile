# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
# Copyright (c) 2026 Simon Peter

PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = FModuleAttribute
BUNDLE_EXTENSION = .finder

FModuleAttribute_OBJC_FILES = FModuleAttribute.m
FModuleAttribute_PRINCIPAL_CLASS = FModuleAttribute

ADDITIONAL_OBJCFLAGS += -Wall
# MDKit headers come from derived_src as <MDKit/...>, as for Workspace.
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../../../GWMetadata/MDKit/derived_src
# MDKit pulls in DBKit's path tree functions; name it so the link does not
# depend on the linker following MDKit's own dependencies.
ADDITIONAL_LIB_DIRS += -L../../../../GWMetadata/MDKit/MDKit.framework/Versions/Current \
                       -L../../../../DBKit/obj
FModuleAttribute_BUNDLE_LIBS += -lMDKit -lDBKit

include $(GNUSTEP_MAKEFILES)/bundle.make

# Link the in-tree libraries named here, not their installed copies.
include ../../../../InTreeLibraries.make
