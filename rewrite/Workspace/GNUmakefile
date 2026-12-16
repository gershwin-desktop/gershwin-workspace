#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The new application.  During the A/B phase it is WorkspaceNext.app, so
# both can be installed; only one runs per X session (PLAN section 6.1).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = WorkspaceNext
WorkspaceNext_OBJC_FILES = main.m GWAppDelegate.m GWCommandTable.m GWDesktopWindowController.m \
	GWIconLayout.m GWListLayout.m GWColumnLayout.m GWItemCollectionController.m GWFileActions.m \
	GWViewerChrome.m GWViewOptionsPanel.m GWViewerWindowController.m GWTestProtocolServer.m
WorkspaceNext_PRINCIPAL_CLASS = NSApplication

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall
# WTP.h is the shared test protocol; the application implements it.
ADDITIONAL_INCLUDE_DIRS += -I../Core/derived_src -I.. -I../../Tests/Contract
ADDITIONAL_LIB_DIRS += -L../Core/GWCore.framework/Versions/Current \
	-L../CoreServices/GWCoreServices.framework/Versions/Current
ADDITIONAL_GUI_LIBS += -lGWCore -lGWCoreServices

include $(GNUSTEP_MAKEFILES)/application.make
