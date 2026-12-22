#
# Copyright (c) 2026 Simon Peter
#
# SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
#
# SlowOpen.app, an application that takes seconds to register its
# connection and logs every file it is asked to open, and OpenWith, which
# asks the running Workspace to open files with an application.  Built and
# used by Tests/Workspace/open_files_slow_app.sh; never installed.

include $(GNUSTEP_MAKEFILES)/common.make

GNUSTEP_INSTALLATION_DOMAIN = SYSTEM

APP_NAME = SlowOpen
SlowOpen_OBJC_FILES = SlowOpen.m
SlowOpen_MAIN_MODEL_FILE =
SlowOpen_LOCALIZED_RESOURCE_FILES =

TOOL_NAME = OpenWith
OpenWith_OBJC_FILES = OpenWith.m
OpenWith_TOOL_LIBS = -lgnustep-gui

ADDITIONAL_OBJCFLAGS += -Wall

include $(GNUSTEP_MAKEFILES)/application.make
include $(GNUSTEP_MAKEFILES)/tool.make
