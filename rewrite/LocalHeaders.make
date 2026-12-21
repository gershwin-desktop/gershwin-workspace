#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Included after common.make.  gnustep-make's config.make puts the System
# headers into CPPFLAGS, which comes before every include directory of the
# project, so an installed (older) GWCore or GWPlatform would shadow the
# headers of the tree being built.  The System headers stay searched: the
# domain list adds them again after the project's own directories.

CPPFLAGS := $(filter-out -I$(GNUSTEP_SYSTEM_HEADERS),$(CPPFLAGS))

# The public headers of GWCore and GWPlatform import the change events
# framework by its framework name (<GWCoreServices/...>).  In a tree that has
# not been installed, that name exists only as the link the framework build
# makes in CoreServices/derived_src, which is built first.
LOCAL_HEADERS_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ADDITIONAL_INCLUDE_DIRS += -I$(LOCAL_HEADERS_ROOT)/CoreServices/derived_src
