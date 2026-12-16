/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop is an icon layout with desktop rules (Desktop.md 1.4, 1.5):
 * the grid fills columns from the top right inside the usable area of the
 * primary monitor, names are drawn light, and the background is a colour
 * or a picture per monitor instead of white. */

#import "GWIconLayout.h"
#import <GWCore/GWCore.h>

/* Column by column from the top of the rightmost column, right-aligned in
 * the area, the space left over on the left (S-DESK-019, S-DESK-020).
 * The area is in the layout's own coordinates (origin top left, y down). */
@interface GWDesktopGrid : GWIconGrid
@property (nonatomic) NSRect area;
@end

/* The stored background codes of `imagestyle` (S-DESK-027). */
typedef NS_ENUM(NSInteger, GWBackgroundStyle) {
  GWBackgroundCenter = 0,
  GWBackgroundFit = 1,
  GWBackgroundTile = 2,
  GWBackgroundScale = 3
};

/* Where the picture of one monitor goes, in the monitor's own points, for
 * a picture of imageSize points (S-DESK-027).  Tiling answers the first
 * tile; a picture not smaller than the monitor is centred instead. */
NSRect GWBackgroundPictureRect(NSSize imageSize, NSRect monitor, GWBackgroundStyle style);

@interface GWDesktopLayout : GWIconLayout
/* NSValue rects of the monitors in the layout's coordinates. */
@property (nonatomic, copy) NSArray *monitorRects;
@property (nonatomic, strong) NSColor *backgroundColor;
/* nil for no picture (also when the image cannot be read, S-DESK-029). */
@property (nonatomic, strong) NSImage *picture;
@property (nonatomic) GWBackgroundStyle pictureStyle;
/* The usable area of S-DESK-011 in the layout's coordinates. */
- (void)setIconArea:(NSRect)area;
@end
