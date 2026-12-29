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
