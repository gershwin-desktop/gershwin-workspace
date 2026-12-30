#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# GWCore: the folder model, selection and settings shared by every view
# (PLAN section 7, items 1, 2 and 10; Documentation/rewrite/specs/Core.md).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

FRAMEWORK_NAME = GWCore
GWCore_CURRENT_VERSION_NAME = 1

GWCore_HEADER_FILES = \
	GWCore.h \
	GWItem.h \
	GWExecutableRole.h \
	GWSort.h \
	GWSortedSearch.h \
	GWHiddenPolicy.h \
	GWFolderModel.h \
	GWSelection.h \
	GWSettings.h \
	GWPollingChangeSource.h \
	GWEventsChangeSource.h \
	GWDSStore.h \
	GWFolderViewState.h \
	GWCollectionRules.h \
	GWNavigationHistory.h \
	GWOperation.h \
	GWOperationQueue.h \
	GWTrash.h \
	GWUndoStack.h \
	GWItemInfo.h \
	GWSearchCriteria.h \
	GWSearchMatcher.h \
	GWSearchIndex.h \
	GWMetadataQuery.h \
	GWThumbnailStore.h \
	GWAppImage.h \
	GWBoundedCache.h \
	GWArchiving.h \
	GWDecorationQueue.h \
	GWLookInsideModel.h \
	GWDestination.h \
	GWPreferencesDescriptions.h \
	GWAlias.h \
	GWAskWithin.h \
	GWLocationFile.h \
	GWCustomIcon.h \
	GWSavedSearch.h \
	GWListSupport.h \
	GWAdministrator.h \
	GWLogicalArrangement.h \
	GWRewind.h \
	GWStallGuard.h \
	GWClassicFile.h \
	FSFileOperation.h

GWCore_OBJC_FILES = $(wildcard *.m)

# The change events framework is built first (see ../GNUmakefile).  No
# run path into the build tree: installed, both frameworks live in the
# system library folder, and the test tools set their own.
CORESERVICES_DIR = $(CURDIR)/../CoreServices/GWCoreServices.framework/Versions/1
ADDITIONAL_INCLUDE_DIRS += -I../CoreServices
GWCore_LIBRARIES_DEPEND_UPON += -L$(CORESERVICES_DIR) -lGWCoreServices

# (S-LOOK-411) The AppImage reader expands squashfs blocks: gzip with
# zlib, which the GNUstep libraries need anyway; xz and zstd where
# pkg-config finds their libraries (the GNUstep libraries usually link
# them already).  An image compressed another way gets the generic icon.
GWCore_LIBRARIES_DEPEND_UPON += -lz
ZSTD_PKG := $(shell pkg-config --exists libzstd 2>/dev/null && echo yes)
LZMA_PKG := $(shell pkg-config --exists liblzma 2>/dev/null && echo yes)
ifeq ($(ZSTD_PKG),yes)
  ADDITIONAL_CPPFLAGS += -DGW_HAVE_ZSTD=1
  ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags libzstd)
  GWCore_LIBRARIES_DEPEND_UPON += $(shell pkg-config --libs libzstd)
endif
ifeq ($(LZMA_PKG),yes)
  ADDITIONAL_CPPFLAGS += -DGW_HAVE_LZMA=1
  ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags liblzma)
  GWCore_LIBRARIES_DEPEND_UPON += $(shell pkg-config --libs liblzma)
endif

# The strings the user reads, in each language (S-SHELL-400); looked up
# in this framework's bundle, which GWItem names.
GWCore_LANGUAGES = English German
GWCore_LOCALIZED_RESOURCE_FILES = Localizable.strings
ADDITIONAL_CPPFLAGS += -DGW_LOCALIZATION_CLASS=GWItem

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall -Werror=implicit-function-declaration

# (T-041) The interop stack reused from the Workspace (rewrite/REUSE.txt):
# the AppleDouble, Finder metadata and alias codecs, verified against
# Finder 10.6 fixtures.  They are kept as written, with manual reference
# counting, so ARC and its preprocessor switch are taken off for them.  The
# store engine is GWDSStore; the reused one referees it from the tests
# (Tests/Core/Interop/Reference).
REUSED_MRC_FILES = GSAppleDouble.m GSFileMetadata.m FSNAlias.m FSNAliasFile.m
$(foreach f,$(REUSED_MRC_FILES),$(eval $(f)_FILE_FILTER_OUT_FLAGS = \
	-fobjc-arc -fobjc-arc-exceptions -DGS_WITH_ARC=1))
$(foreach f,$(REUSED_MRC_FILES),$(eval $(f)_FILE_FLAGS = -fno-objc-arc))

include $(GNUSTEP_MAKEFILES)/framework.make
