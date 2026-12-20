/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The small arrow that marks an icon as a link or an alias (S-ALIAS-206,
 * S-DOCK-055). */

#import <AppKit/AppKit.h>

/* Draws the arrow in the lower left corner of the icon drawn in icon, so it
 * reads at any size without artwork. */
void GWDrawLinkArrow(NSRect icon);
