#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Included by what builds Workspace/GWThumbnails.m.  Where libjpeg is
# installed with its headers (the GNUstep image reader uses the library
# itself), a JPEG is decoded at a reduced size for its thumbnail
# (S-LOOK-404); elsewhere it is read whole like every other format.

GW_JPEG_LIBS := $(strip $(shell pkg-config --libs libjpeg 2>/dev/null))
ifneq ($(GW_JPEG_LIBS),)
ADDITIONAL_CPPFLAGS += -DGW_HAVE_LIBJPEG=1 $(shell pkg-config --cflags libjpeg 2>/dev/null)
endif

# libpng, which the thumbnail reducer reads and writes PNG rows with, as
# pkg-config names it: on NetBSD it is in /usr/pkg/lib, which the linker
# does not search by itself.  Plain -lpng where pkg-config does not know it.
GW_PNG_LIBS := $(strip $(shell pkg-config --libs libpng 2>/dev/null))
ifeq ($(GW_PNG_LIBS),)
GW_PNG_LIBS := -lpng
else
ADDITIONAL_CPPFLAGS += $(shell pkg-config --cflags libpng 2>/dev/null)
endif
