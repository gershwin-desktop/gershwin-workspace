#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# GWCoreServices: our implementation of the documented public shapes of
# the 10.4-10.6 Core Services layer that GNUstep lacks (PLAN section 7.2).
# For now: the change events stream.

PACKAGE_NAME = workspace-next
include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make
GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

FRAMEWORK_NAME = GWCoreServices
GWCoreServices_CURRENT_VERSION_NAME = 1

GWCoreServices_HEADER_FILES = \
	GWCoreServices.h \
	GWCFTypes.h \
	FSEvents.h \
	GWEventStream.h \
	GWTaskLaunch.h \
	GWMissingProgram.h

GWCoreServices_OBJC_FILES = \
	FSEvents.m \
	GWInotifyBackend.m \
	GWKqueueBackend.m \
	GWStubBackend.m \
	GWTaskLaunch.m \
	GWMissingProgram.m

GS_WITH_ARC = 1
ADDITIONAL_OBJCFLAGS += -Wall -Werror=implicit-function-declaration

include $(GNUSTEP_MAKEFILES)/framework.make
