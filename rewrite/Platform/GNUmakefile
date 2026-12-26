#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# GWPlatform: the one layer that talks to the window system, the mount
# table and the other processes of the desktop (PLAN section 7, item 6;
# Documentation/rewrite/specs/Operations.md part 3).  GWWindowServer.m is
# the only file that includes Xlib.

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

FRAMEWORK_NAME = GWPlatform
GWPlatform_CURRENT_VERSION_NAME = 1

GWPlatform_HEADER_FILES = \
	GWPlatform.h \
	GWGeometry.h \
	GWWindowServer.h \
	GWMonitors.h \
	GWApplicationWindows.h \
	GWVolumes.h \
	GWFileSystemTools.h \
	GWServices.h

GWPlatform_OBJC_FILES = \
	GWGeometry.m \
	GWWindowServer.m \
	GWMonitors.m \
	GWApplicationWindows.m \
	GWProcessTree.m \
	GWMountTable.m \
	GWVolumes.m \
	GWServices.m \
	GWFileManagerBus.m \
	GWBusConnection.m

# The path decisions of Go to Folder, Open in Terminal and unmounts (T-027).
GWPlatform_HEADER_FILES += GWShellPaths.h
GWPlatform_OBJC_FILES += GWShellPaths.m

# The environment, binary check and failure decisions of launching programs
# (S-SHELL-101 to S-SHELL-132).
GWPlatform_HEADER_FILES += GWLaunchEnvironment.h
GWPlatform_OBJC_FILES += GWLaunchEnvironment.m

# A program that cannot start for want of a library, and the request
# PackageManager gets for it (S-SHELL-126 to S-SHELL-128).
GWPlatform_HEADER_FILES += GWMissingLibraries.h
GWPlatform_OBJC_FILES += GWMissingLibraries.m

# The Dock icon service: badges, progress and urgency of tiles (T-029).
GWPlatform_HEADER_FILES += GWDockIcon.h
GWPlatform_OBJC_FILES += GWDockIcon.m

# The live miniature protocol of the window manager (T-031).
GWPlatform_HEADER_FILES += GWLiveMiniatures.h DockMiniatures.h
GWPlatform_OBJC_FILES += GWLiveMiniatures.m

# Attaching disk images (T-035).
GWPlatform_HEADER_FILES += GWDiskImages.h
GWPlatform_OBJC_FILES += GWDiskImages.m

# The Disk Arbitration call shape over the volume layer (S-PLAT-605).
GWPlatform_HEADER_FILES += DADisk.h
GWPlatform_OBJC_FILES += DADisk.m

# Network browsing and mounting, and writing disk images to disks (T-030).
# NBNSProbe.m and WSDiscoveryProbe.m are reused (rewrite/REUSE.txt); their
# headers and GWImageCopy.c stay private to the framework and the helper.
GWPlatform_HEADER_FILES += GWNetwork.h GWImageWrite.h GWImageCopy.h ISOWriteState.h
GWPlatform_OBJC_FILES += GWNetwork.m GWNetworkMounter.m GWNetworkBrowser.m NBNSProbe.m \
	WSDiscoveryProbe.m GWImageWrite.m
GWPlatform_C_FILES += GWImageCopy.c

# The pure parts of the global shortcuts: combinations, table, state and
# command line (S-SHELL-210 to S-SHELL-216).
GWPlatform_HEADER_FILES += GWShortcuts.h
GWPlatform_OBJC_FILES += GWShortcuts.m

# The URL opener: desktop entries, association files and Exec lines
# (S-SHELL-300 to S-SHELL-318).
GWPlatform_HEADER_FILES += GWURLOpener.h
GWPlatform_OBJC_FILES += GWURLOpener.m

# X11 and the session bus are found with pkg-config where it knows them
# (the BSDs keep X11 outside the default search paths).  Without X11 the
# window server answers "none" everywhere (S-PLAT-801), and without the bus
# library the FileManager1 service reports that it cannot register.
X11_PKG := $(shell pkg-config --exists x11 xrandr xext 2>/dev/null && echo yes)
DBUS_PKG := $(shell pkg-config --exists dbus-1 2>/dev/null && echo yes)

ifeq ($(GNUSTEP_TARGET_OS),mingw32)
  X11_PKG :=
  DBUS_PKG :=
endif

ifeq ($(X11_PKG),yes)
  ADDITIONAL_CPPFLAGS += -DGW_HAVE_X11=1
  ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags x11 xrandr xext)
  GWPlatform_LIBRARIES_DEPEND_UPON += $(shell pkg-config --libs x11 xrandr xext)
endif

ifeq ($(DBUS_PKG),yes)
  ADDITIONAL_CPPFLAGS += -DGW_HAVE_DBUS=1
  ADDITIONAL_OBJCFLAGS += $(shell pkg-config --cflags dbus-1)
  GWPlatform_LIBRARIES_DEPEND_UPON += $(shell pkg-config --libs dbus-1)
endif

# The file panel service other toolkits ask for open and save panels
# (S-PLAT-710 to S-PLAT-716).
GWPlatform_HEADER_FILES += GWFilePanelProtocol.h GWFilePanelServer.h
GWPlatform_OBJC_FILES += GWFilePanelServer.m

# The same panels for programs that ask through the FileChooser portal on
# the session bus (S-PLAT-720 to S-PLAT-725).
GWPlatform_HEADER_FILES += GWFileChooserPortal.h
GWPlatform_OBJC_FILES += GWFileChooserPortal.m

# Which launch notices belong to this session (S-DOCK-023).
GWPlatform_HEADER_FILES += GWProcessOwnership.h
GWPlatform_OBJC_FILES += GWProcessOwnership.m

# Freed memory handed back to the system when idle (S-PLAT-650).
GWPlatform_HEADER_FILES += GWIdleHeapTrim.h
GWPlatform_OBJC_FILES += GWIdleHeapTrim.m

# The process table is read with sysctl on the BSDs, so no libkvm.
GWPlatform_LIBRARIES_DEPEND_UPON += -lgnustep-gui -lgnustep-base

# Tools are launched through GWCoreServices (S-OPS-708), built before this
# framework; installed, both live in the system library folder.
GWPlatform_LIBRARIES_DEPEND_UPON += \
  -L$(CURDIR)/../CoreServices/GWCoreServices.framework/Versions/1 -lGWCoreServices

# The strings the user reads, in each language (S-SHELL-400); looked up
# in this framework's bundle, which GWVolumes names.
GWPlatform_LANGUAGES = English German
GWPlatform_LOCALIZED_RESOURCE_FILES = Localizable.strings
ADDITIONAL_CPPFLAGS += -DGW_LOCALIZATION_CLASS=GWVolumes

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall -Werror=implicit-function-declaration

include $(GNUSTEP_MAKEFILES)/framework.make
