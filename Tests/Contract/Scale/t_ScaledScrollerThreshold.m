/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledScrollerThreshold.m - Viewers/t_ScrollerThreshold.m with the scale
 * factor this suite sets (S-VIEW-382): the sizes where the scroller comes
 * and goes fall between device pixels, where the rounding of the layout and
 * of the scroll view have to agree.  The icons are half again as big, so
 * fewer of them, in a window without toolbar and sidebar, fit the screen. */

#define ST_PICTURES 10
#define ST_SPATIAL YES
#include "t_ScrollerThreshold.m"
