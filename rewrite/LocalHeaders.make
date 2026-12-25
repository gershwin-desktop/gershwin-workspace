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

# The tree's frameworks are named by their framework names (<GWCore/...>,
# <GWPlatform/...>, <GWCoreServices/...>), in the sources, the tests and the
# frameworks' own public headers.  In a tree that has not been installed
# (CI builds and tests before any install), those names exist only as the
# links each framework build makes in its derived_src; the frameworks are
# built in the order CoreServices, Core, Platform.
LOCAL_HEADERS_ROOT := $(abspath $(dir $(lastword $(MAKEFILE_LIST))))
ADDITIONAL_INCLUDE_DIRS += -I$(LOCAL_HEADERS_ROOT)/CoreServices/derived_src \
  -I$(LOCAL_HEADERS_ROOT)/Core/derived_src -I$(LOCAL_HEADERS_ROOT)/Platform/derived_src

# GWLocalization.h, the one way the code names a string the user reads
# (S-SHELL-400), is private to the tree and shared by every part of it.
ADDITIONAL_INCLUDE_DIRS += -I$(LOCAL_HEADERS_ROOT)/Localization
