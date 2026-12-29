#
# SPDX-License-Identifier: BSD-2-Clause
# Copyright (c) 2026 Simon Peter
#
# Included by what compiles against X11.  pkg-config answers where it
# knows X11 (the other BSDs keep it outside the default search paths and
# say so there).  NextBSD keeps X in /usr/X11 and does not tell
# pkg-config, so the directory is named when its header is there.
#
# GW_X11 is "yes" where X11 was found; GW_X11_CFLAGS and GW_X11_LIBS are
# what to compile and link with.

GW_X11 := $(shell pkg-config --exists x11 xrandr xext 2>/dev/null && echo yes)
ifeq ($(GW_X11),yes)
  GW_X11_CFLAGS := $(shell pkg-config --cflags x11 xrandr xext)
  GW_X11_LIBS := $(shell pkg-config --libs x11 xrandr xext)
else ifneq ($(wildcard /usr/X11/include/X11/Xlib.h),)
  GW_X11 := yes
  GW_X11_CFLAGS := -I/usr/X11/include
  GW_X11_LIBS := -L/usr/X11/lib -lXrandr -lXext -lX11
endif
