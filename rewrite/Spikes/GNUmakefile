#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Measurement spikes for T-013 (Documentation/rewrite/spikes.md).  Not part
# of rewrite/GNUmakefile SUBPROJECTS and never installed: run ./run.sh.

PACKAGE_NAME = workspace-next-spikes
include $(GNUSTEP_MAKEFILES)/common.make
include ../LocalHeaders.make

TOOL_NAME = OutlineSpike BrowserSpike MetadataQuerySpike

OutlineSpike_OBJC_FILES = OutlineSpike.m
BrowserSpike_OBJC_FILES = BrowserSpike.m
MetadataQuerySpike_OBJC_FILES = MetadataQuerySpike.m
OutlineSpike_NEEDS_GUI = YES
BrowserSpike_NEEDS_GUI = YES

GS_WITH_ARC = 1

include $(GNUSTEP_MAKEFILES)/tool.make
