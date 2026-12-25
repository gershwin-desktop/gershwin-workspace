/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledLookInsideZoom.m - the Look Inside zoom of
 * Viewers/t_LookInsideZoom.m with the scale factor this suite sets
 * (S-LOOK-012, S-PLAT-206): the icons' rectangles and the window's frame are
 * device pixels, and taking them for points would grow the window out of,
 * and shrink it into, a place scale times too far from the icon. */

#include "../Viewers/t_LookInsideZoom.m"
