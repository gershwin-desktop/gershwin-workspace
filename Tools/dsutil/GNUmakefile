
PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# Command-line utility for .DS_Store file manipulation
TOOL_NAME = dsutil

dsutil_OBJC_FILES = dsutil.m

# Man pages
MAN1_PAGES = dsutil.1

# Include path for DSStore headers (sibling subproject)
dsutil_INCLUDE_DIRS += -I../../DSStore -I../../FSNode -I../../GWMetadata

# Link libDSStore instead of recompiling its sources.
ADDITIONAL_LIB_DIRS += -L../../DSStore/obj
ADDITIONAL_TOOL_LIBS += -lDSStore

# A native store's background picture is an alias record, which FSNAlias
# in the FSNode framework built in this tree resolves.
# Where the framework's library is depends on the platform: Windows keeps
# its import library apart, as Workspace's preamble notes.
ADDITIONAL_LIB_DIRS += -L../../FSNode/FSNode.framework/Versions/Current \
                       -L../../FSNode/FSNode.framework/Versions/Current/$(GNUSTEP_TARGET_LDIR) \
                       -L../../FSNode/FSNode.framework \
                       -L../../GSMetadata/obj
ADDITIONAL_TOOL_LIBS += -lFSNode -lGSMetadata -lgnustep-gui

# Compiler flags
ADDITIONAL_OBJCFLAGS += -Wall

# Link the in-tree libraries named here, not their installed copies.
include ../../InTreeLibraries.make

include $(GNUSTEP_MAKEFILES)/tool.make

# Custom man page installation
after-install::
	@echo "Installing man pages..."
	@$(MKDIRS) $(GNUSTEP_SYSTEM_LIBRARY)/Documentation/man/man1
	@for manpage in $(MAN1_PAGES); do \
	  $(INSTALL_DATA) $$manpage $(GNUSTEP_SYSTEM_LIBRARY)/Documentation/man/man1/$$manpage; \
	done
	@echo "Ensuring no .desktop files are installed for dsutil..."
	@# Remove any accidental .desktop files that could be created by generic rules
	@rm -f $(GNUSTEP_SYSTEM_LIBRARY)/Applications/dsutil.desktop 2>/dev/null || true
	@rm -f $(GNUSTEP_APPS)/dsutil.app/Resources/dsutil.desktop 2>/dev/null || true
	@rm -f $(GNUSTEP_INSTALL_PREFIX)/share/applications/dsutil.desktop 2>/dev/null || true

-include GNUmakefile.preamble
-include GNUmakefile.local
-include GNUmakefile.postamble

