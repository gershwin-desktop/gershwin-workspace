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
