/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop is an icon layout with desktop rules (Desktop.md 1.4, 1.5):
 * the grid fills columns from the top right inside the usable area of the
 * primary monitor, names are drawn light, and the background is a colour
 * or a picture per monitor instead of white. */

#import "GWDesktopBackground.h" /* (T-039) */
#import "GWIconLayout.h"
#import <GWCore/GWCore.h>

/* Column by column from the top of the rightmost column, right-aligned in
 * the area, the space left over on the left (S-DESK-019, S-DESK-020).
 * The area is in the layout's own coordinates (origin top left, y down). */
@interface GWDesktopGrid : GWIconGrid
@property (nonatomic) NSRect area;
/* (T-039) The first row's icons have their top at the top of the area,
 * where the desktop's margin is measured to (S-DESK-019). */
@property (nonatomic) CGFloat iconSize;
@end

@interface GWDesktopLayout : GWIconLayout
/* NSValue rects of the monitors in the layout's coordinates. */
@property (nonatomic, copy) NSArray *monitorRects;
@property (nonatomic, strong) NSColor *backgroundColor;
/* nil for no picture (also when the image cannot be read, S-DESK-029). */
@property (nonatomic, strong) NSImage *picture;
@property (nonatomic) GWBackgroundStyle pictureStyle;
/* The usable area of S-DESK-011 in the layout's coordinates. */
- (void)setIconArea:(NSRect)area;
/* Where a stored place may be: the monitors without the menu bar and
 * Dock strips.  The desktop cannot scroll, so a place outside is dropped
 * and the icon takes a grid place (S-VIEW-033). */
@property (nonatomic) NSRect usableArea;
@end
