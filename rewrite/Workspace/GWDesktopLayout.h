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

/* (S-DESK-024) The desktop's icon size: the Desktop folder's own stored size
 * (0 for none), else the `desktopinfo` default's (nil once the folder has a
 * store), else the app's, which the Icons preferences set for every folder
 * without a size of its own. */
CGFloat GWDesktopIconSize(CGFloat ownSize, NSDictionary *desktopInfo, CGFloat appSize);
/* The cell of grid each place by name belongs to, as an NSNumber.  Of two
 * places nearest one cell only the nearer is kept; the other is left out so
 * that the grid gives it a free cell. */
NSDictionary *GWDesktopCellsOfPlaces(NSDictionary *places, GWIconGrid *grid);
/* The places of those cells in grid, by name. */
NSDictionary *GWDesktopPlacesOfCells(NSDictionary *cells, GWIconGrid *grid);

@interface GWDesktopLayout : GWIconLayout
/* NSValue rects of the monitors in the layout's coordinates. */
@property (nonatomic, copy) NSArray *monitorRects;
@property (nonatomic, strong) NSColor *backgroundColor;
/* Reads the picture; nil for no picture.  A loader that answers nil (the
 * image cannot be read) shows none either (S-DESK-029).  The decoded
 * picture is asked for when a monitor needs its rendering and let go once
 * every monitor has one, so at rest only the renderings are held
 * (S-DESK-054). */
@property (nonatomic, copy) NSImage * (^pictureLoader)(void);
@property (nonatomic) GWBackgroundStyle pictureStyle;
/* The files the loader reads, set before it.  With them the rendering of a
 * monitor is kept between starts and taken as it is while those files, the
 * monitor, the style and the color stay what they were, so a start neither
 * decodes nor scales the picture (S-SHELL-361); nil keeps nothing. */
@property (nonatomic, copy) NSArray *pictureSources;
/* The usable area of S-DESK-011 in the layout's coordinates. */
- (void)setIconArea:(NSRect)area;
/* Where a stored place may be: the monitors without the menu bar and
 * Dock strips.  The desktop cannot scroll, so a place outside is dropped
 * and the icon takes a grid place (S-VIEW-033). */
@property (nonatomic) NSRect usableArea;
@end
