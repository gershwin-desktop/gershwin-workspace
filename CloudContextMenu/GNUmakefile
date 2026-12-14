# GNUmakefile for CloudContextMenu
#
# A Workspace extension bundle (.gwext), loaded by GWExtensionsManager: the
# "Cloud" submenu of the context menu, talking to rclone's remote control
# daemon.  Kept out of Workspace like GitContextMenu.

PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

BUNDLE_NAME = CloudContextMenu
CloudContextMenu_PRINCIPAL_CLASS = CloudContextMenu
# GWToolPath.m is Workspace's; it is built in again because a bundle cannot
# take symbols from the application on every system (Windows DLLs).
CloudContextMenu_OBJC_FILES = CloudContextMenu.m CloudRCClient.m CloudSignIn.m \
                             ../Workspace/GWToolPath.m

# FSNode for the nodes the context menu is for, Operation for the
# progress panel shared with Copy, Workspace/ for the
# extension protocol and the appearance metrics.
ADDITIONAL_GUI_LIBS += -L../FSNode/FSNode.framework -lFSNode \
                       -L../Operation/Operation.framework -lOperation
ADDITIONAL_INCLUDE_DIRS += -I../Workspace -I../FSNode -I../Operation

BUNDLE_EXTENSION = .gwext
BUNDLE_INSTALL_DIR = $(GNUSTEP_SYSTEM_LIBRARY)/Bundles

-include GNUmakefile.preamble
-include GNUmakefile.local

# Link the in-tree libraries named here, not their installed copies.
include ../InTreeLibraries.make

include $(GNUSTEP_MAKEFILES)/bundle.make
