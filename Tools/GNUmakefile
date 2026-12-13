PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

SUBPROJECTS = \
        BadgeTest \
        ProgressTest \
        dsutil \
        fswatcher \
        searchtool \
        wopen

# Unix-only tools: uitest needs X11, and the helpers drive Unix
# mount/format/block-device machinery.
ifeq ($(findstring mingw,$(GNUSTEP_TARGET_OS)),mingw)
else
SUBPROJECTS += \
        ddbd \
        uitest \
        isowrite-helper \
        formatdisk-helper \
        volume-label-helper \
        gw-unmount
endif

# Only NextBSD ships DiskArbitration; elsewhere volumes are unmounted with
# umount(8) and disks are watched by other means.
ifneq ($(wildcard /usr/include/DiskArbitration/DiskArbitration.h),)
SUBPROJECTS += gw-diskarb
endif

ifeq ($(with_squashfs),yes)
SUBPROJECTS += appimage-icon-test
endif

-include GNUmakefile.preamble

-include GNUmakefile.local

include $(GNUSTEP_MAKEFILES)/aggregate.make

# Convenience target to install only dsutil (and its man page)
.PHONY: install-dsutil
install-dsutil:
	@echo "Installing dsutil to $(GNUSTEP_SYSTEM_LIBRARY)/Tools (manpages to $(GNUSTEP_SYSTEM_LIBRARY)/Documentation/man)"
	@$(MAKE) -C dsutil install TOOL_INSTALL_DIR=$(GNUSTEP_SYSTEM_LIBRARY)/Tools GNUSTEP_SYSTEM_LIBRARY=$(GNUSTEP_SYSTEM_LIBRARY) --no-print-directory

-include GNUmakefile.postamble


