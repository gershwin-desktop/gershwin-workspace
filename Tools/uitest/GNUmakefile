
PACKAGE_NAME = gworkspace
include $(GNUSTEP_MAKEFILES)/common.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

# The application to be compiled
TOOL_NAME = uitest

# The Objective-C source files to be compiled
uitest_OBJC_FILES = uitest.m
uitest_INCLUDE_DIRS += -I../../Workspace

# Link with AppKit, Foundation and X11
uitest_LDFLAGS += -lX11
uitest_LIBS_DEPEND_UPON += -lgnustep-gui -lgnustep-base

# NextBSD keeps X in /usr/X11, which is not on the compiler's search path.
ifneq ($(wildcard /usr/X11/include/X11/Xlib.h),)
  ADDITIONAL_INCLUDE_DIRS += -I/usr/X11/include
  ADDITIONAL_LIB_DIRS += -L/usr/X11/lib
endif

-include GNUmakefile.preamble

-include GNUmakefile.local

include $(GNUSTEP_MAKEFILES)/tool.make

-include GNUmakefile.postamble

