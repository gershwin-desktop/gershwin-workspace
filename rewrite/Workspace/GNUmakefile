#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# The new application.  During the A/B phase it is WorkspaceNext.app, so
# both can be installed; only one runs per X session (PLAN section 6.1).

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = WorkspaceNext
WorkspaceNext_OBJC_FILES = main.m GWAppDelegate.m GWCommandTable.m GWDesktopWindowController.m \
	GWIconLayout.m GWListLayout.m GWColumnLayout.m GWItemCollectionController.m GWFileActions.m \
	GWViewerChrome.m GWTopSeparator.m GWViewOptionsPanel.m GWViewerWindowController.m GWTestProtocolServer.m \
	GWOperations.m GWOperationsQuestion.m GWOperationsProgress.m \
	GWDesktopLayout.m GWDockTile.m GWDockWindowController.m
# The label dot every presentation's icon picture carries (S-VIEW-011).
WorkspaceNext_OBJC_FILES += GWLabelDot.m
# The Info and Summary Info windows (T-024).
WorkspaceNext_OBJC_FILES += GWInspector.m GWInspectorWindowController.m GWInspectorViews.m \
	GWInspectorSummary.m
# Search, Look Inside, thumbnails and preferences (T-025).
WorkspaceNext_OBJC_FILES += GWSearchController.m GWSearchBarLayout.m GWThumbnails.m GWLookInsidePanel.m \
	GWLookInsidePreview.m GWPreferencesWindow.m GWPreviewPlugIns.m GWImageAtlas.m
# Make Alias, Show Original and the alias badge (T-026).
WorkspaceNext_OBJC_FILES += GWAliasCommands.m GWLinkArrow.m
# Go to Folder, Open in Terminal, the file manager bus and volume watch (T-027).
WorkspaceNext_OBJC_FILES += GWShellServices.m GWGoToFolderPanel.m GWCompletionEditor.m
# The open and save panels other toolkits ask for (S-PLAT-710 to S-PLAT-717).
WorkspaceNext_OBJC_FILES += GWFilePanels.m
# Folder stacks of the Dock (T-029).
WorkspaceNext_OBJC_FILES += GWDockStack.m
# Escape cancels a drag from any of the application's views (S-CORE-096).
WorkspaceNext_OBJC_FILES += GWDragEscape.m
# Recent Folders (T-028).
WorkspaceNext_OBJC_FILES += GWRecentFolders.m
# Go > Recents and the commands of the menu bar that are not about a window.
WorkspaceNext_OBJC_FILES += GWMainMenuCommands.m GWHistoryWindow.m GWPrinting.m
# Option goes to the other domain's place (S-VIEW-363).
WorkspaceNext_OBJC_FILES += GWPlaceCounterpart.m
# Extensions and the Dock's live miniatures (T-031).
WorkspaceNext_OBJC_FILES += GWExtensionRules.m GWExtensionsManager.m GWLegacyExtension.m
# Network browsing, Connect to Server and Write Image to Disk (T-030).
WorkspaceNext_OBJC_FILES += GWNetworkCommands.m GWImageWriteOperation.m GWServerStore.m \
  GWConnectToServerPanel.m GWNetworkPictures.m GWNetworkHeader.m
# Disk rename, custom icons, saved searches, request services (T-032).
WorkspaceNext_OBJC_FILES += GWDiskRename.m GWDesktopVolumeItem.m GWRequestServices.m GWCustomIcons.m \
	GWSavedSearchCommands.m GWNativeImage.m
# Folder backgrounds and window effects of the viewers (T-033).
WorkspaceNext_OBJC_FILES += GWFolderBackground.m GWViewerEffects.m GWViewerWindowRules.m
# Open With, rename questions, spring-loading, the drag picture and the
# Dock's name labels (T-034).
WorkspaceNext_OBJC_FILES += GWInteractionRules.m GWOpenWith.m GWSpringLoader.m GWDragPicture.m \
	GWDockLabel.m GWOpenAnimation.m
# Classic applications, documents and disk images go to Blue.
WorkspaceNext_OBJC_FILES += GWClassicOpen.m
# Disk images and AppImage icons (T-035).
WorkspaceNext_OBJC_FILES += GWDiskImageOpen.m GWAppImageIcons.m GWExternalTool.m GWTerminalChoice.m GWDockWindowMatch.m GWDockAppControl.m GWDockLiveness.m \
	GWDockAdoption.m GWDockPrograms.m GWDockBadge.m GWDockBounce.m GWAppIdentity.m \
	GWDockRunningMark.m GWDockHiddenWindows.m
# The Trash flight, its reused curve, and saved searches in the sidebar
# (T-036).
WorkspaceNext_OBJC_FILES += GWTrashFlight.m GWTrashFlightPath.m GWSidebarSearches.m
# Arrange Logically and Rewind (T-037).
WorkspaceNext_OBJC_FILES += GWArrangeLogically.m GWRewindWindow.m GWRewindRules.m
# The desktop picture, the application icon and the Tools and Help menus
# (T-039).
WorkspaceNext_OBJC_FILES += GWDesktopBackground.m GWAppIcon.m GWRunPanel.m GWRunCompletion.m \
  GWRenderingCache.m
# The one launcher of programs: environment, binary check, OOM score and
# early-failure alert (S-SHELL-100 to S-SHELL-132).
WorkspaceNext_OBJC_FILES += GWLauncher.m
# Files that wait for an application that is starting (S-SHELL-150).
WorkspaceNext_OBJC_FILES += GWOpenQueue.m
# The offer to install the libraries a program misses (S-SHELL-126).
WorkspaceNext_OBJC_FILES += GWLibraryOffer.m
# The font cache watcher (S-SHELL-280 to S-SHELL-289).
WorkspaceNext_OBJC_FILES += GWFontWatcher.m
# The global shortcuts (S-SHELL-210 to S-SHELL-225).
WorkspaceNext_OBJC_FILES += GWGlobalShortcuts.m
# SIGTERM and SIGINT quit through the run loop (S-SHELL-330).
WorkspaceNext_OBJC_FILES += GWTerminationSignal.m
# The main thread stall watch (S-SHELL-350).
WorkspaceNext_OBJC_FILES += GWStallWatch.m
# A window the window manager focuses becomes key (S-SHELL-340).
WorkspaceNext_OBJC_FILES += GWKeyFocus.m
# Menu commands that stay enabled in a modal dialog (S-VIEW-364).
WorkspaceNext_OBJC_FILES += GWModalEditMenu.m
# The key window handover when a viewer closes (S-VIEW-337).
WorkspaceNext_OBJC_FILES += GWKeyHandover.m
# Opening a stationery pad opens a copy (S-VIEW-365).
WorkspaceNext_OBJC_FILES += GWStationery.m
# The sidebar and path bar of folder windows (T-040).
WorkspaceNext_OBJC_FILES += GWSidebar.m GWVolumePictures.m
WorkspaceNext_OBJC_FILES += GWLowDiskWarning.m GWDesktopArea.m
# How the Item Flow pane and the list share a window (S-VIEW-380).
WorkspaceNext_OBJC_FILES += GWFlowSplit.m
# Item Flow (S-VIEW-344) is an optional part: built in when the ItemFlow
# framework of gershwin-components is installed in a domain, else a flow
# view shows as a list.  The framework draws with OpenGL on X11, which not
# every system has.  Both its header and its library are looked for: an
# install of a framework that failed to link leaves the headers alone.
ITEMFLOW_HEADER := $(firstword $(wildcard $(addsuffix /ItemFlow/ItemFlowView.h,\
	$(GNUSTEP_SYSTEM_HEADERS) $(GNUSTEP_NETWORK_HEADERS) $(GNUSTEP_LOCAL_HEADERS) \
	$(GNUSTEP_USER_HEADERS))))
ITEMFLOW_LIBRARY := $(firstword $(wildcard $(addsuffix /libItemFlow.*,\
	$(GNUSTEP_SYSTEM_LIBRARIES) $(GNUSTEP_NETWORK_LIBRARIES) $(GNUSTEP_LOCAL_LIBRARIES) \
	$(GNUSTEP_USER_LIBRARIES))))
ifneq ($(and $(ITEMFLOW_HEADER),$(ITEMFLOW_LIBRARY)),)
WorkspaceNext_OBJC_FILES += GWFlowPane.m
ADDITIONAL_OBJCFLAGS += -DGW_HAVE_ITEMFLOW=1
ADDITIONAL_GUI_LIBS += -lItemFlow
endif
# The toolbar's pictures, the old app's own (T-040).
WorkspaceNext_RESOURCE_FILES = $(wildcard Resources/*.tiff)
# The application icon (S-DOCK-011).
WorkspaceNext_RESOURCE_FILES += Resources/Workspace.png
# The disc, the share and the eject symbol, the old application's own
# (S-DESK-050); GNUstep reads .icns itself, so the files ship as they are.
WorkspaceNext_RESOURCE_FILES += Resources/CD.icns Resources/Network.icns Resources/Eject.icns
# What launched programs of other toolkits get (S-SHELL-103).
WorkspaceNext_RESOURCE_FILES += Resources/ToolkitEnvironment.plist
# The preferences toolbar pictures are Lucide icons (ISC), shipped with their license.
WorkspaceNext_RESOURCE_FILES += Resources/LICENSE-lucide
# The strings the user reads, in each language (S-SHELL-400).
WorkspaceNext_LANGUAGES = English German
WorkspaceNext_LOCALIZED_RESOURCE_FILES = Localizable.strings
WorkspaceNext_PRINCIPAL_CLASS = NSApplication

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall
# WTP.h is the shared test protocol; the application implements it.
ADDITIONAL_INCLUDE_DIRS += -I.. -I../../Tests/Contract
ADDITIONAL_LIB_DIRS += -L../Core/GWCore.framework/Versions/Current \
	-L../CoreServices/GWCoreServices.framework/Versions/Current
ADDITIONAL_GUI_LIBS += -lGWCore -lGWCoreServices
# A JPEG is decoded at a reduced size for its thumbnail where libjpeg is
# installed; libpng comes from the same fragment.
include ../Jpeg.make
ADDITIONAL_GUI_LIBS += $(GW_PNG_LIBS) $(GW_JPEG_LIBS)
# The desktop and the Dock reach the window system through GWPlatform.
ADDITIONAL_LIB_DIRS += -L../Platform/GWPlatform.framework/Versions/Current
ADDITIONAL_GUI_LIBS += -lGWPlatform
# The tree's frameworks must win over installed ones, whose directory
# gnustep-make puts on the link line before ADDITIONAL_LIB_DIRS: a symbol
# the tree added would not be found in an older install.
ADDITIONAL_LDFLAGS += -L../Core/GWCore.framework/Versions/Current \
	-L../CoreServices/GWCoreServices.framework/Versions/Current \
	-L../Platform/GWPlatform.framework/Versions/Current

include $(GNUSTEP_MAKEFILES)/application.make

# The walker of a search runs in a process of its own (S-SRCH-202).  It
# lives inside the application bundle, never in a shared tools folder,
# so it cannot meet the shipping application's helper of the same name.
TOOL_NAME = searchtool
searchtool_OBJC_FILES = GWSearchTool.m
searchtool_TOOL_LIBS += -lGWCore -lGWCoreServices
searchtool_STANDARD_INSTALL = no
include $(GNUSTEP_MAKEFILES)/tool.make

after-all::
	$(ECHO_NOTHING)cp $(GNUSTEP_OBJ_DIR)/searchtool WorkspaceNext.app/Resources/searchtool$(END_ECHO)

# The image writer runs as root through sudo (S-ISO-201), so it is plain C
# with no libraries to find; it lives in the bundle like searchtool.
after-all::
	$(ECHO_NOTHING)$(CC) -Wall -O2 -I../Platform -o WorkspaceNext.app/Resources/gwimagewrite \
		GWImageWriteTool.c ../Platform/GWImageCopy.c$(END_ECHO)

# Renaming a disk runs this as root through sudo (S-PLAT-611); plain C like
# gwimagewrite, in the bundle.
after-all::
	$(ECHO_NOTHING)$(CC) -Wall -O2 -o WorkspaceNext.app/Resources/gwvolumelabel \
		GWVolumeLabelHelper.c$(END_ECHO)
