/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Window sizing rules the browsing and the spatial viewer share. */

#import <Foundation/Foundation.h>
#import "GWViewerBase.h"

/* The empty columns a new column view starts with.  The browser lays out
 * as many columns as fit by itself; this is only where it starts. */
extern const int GWViewerBrowserInitialColumns;

/* The window's resize increments for a view type.  @p legacyIncrement is
 * the configured column width the icon and list views step by. */
NSSize GWViewerResizeIncrements(GWViewType type, int legacyIncrement);

/* Where the browsing window's content box puts its parts.  The content
 * (with its own scrollers) sits directly above the path bar, so the
 * content's horizontal scroller is the row right above the path bar and
 * nothing scrolls below it; the status bar is the lowest strip, under the
 * path bar.  Frames are in the box's own (not flipped) coordinates, origin
 * at the bottom left. */
typedef struct {
  NSRect statusBar;
  NSRect pathBar;
  NSRect content;
  NSRect inspector;
} GWViewerBoxLayout;

/* @p statusBarHeight is used only when @p showsStatusBar, @p pathBarHeight
 * (the path bar's full frame height) only when @p showsPathBar,
 * @p inspectorWidth only when @p showsInspector.  A part that is not shown
 * gets a zero rect.  The inspector spans the content's height; the bars
 * span the whole width under both. */
GWViewerBoxLayout GWViewerBoxLayoutForSize(NSSize size,
                                           BOOL showsStatusBar,
                                           CGFloat statusBarHeight,
                                           BOOL showsPathBar,
                                           CGFloat pathBarHeight,
                                           BOOL showsInspector,
                                           CGFloat inspectorWidth);

/* How Item Flow view shares the content: the carousel on top takes a bit
 * more than half, the list under it the rest, but always room for a few
 * rows; a carousel too low to show anything is left out. */
void GWViewerItemFlowLayout(NSRect content, NSRect *carousel, NSRect *list);

/* The knob of the slider under the Item Flow carousel, in its track: it
 * takes a share of the track for each item, but no less than can be
 * grabbed, and stands at the left end for the first item and at the right
 * end for the last.  With fewer than two items there is nothing to move
 * to, and no knob. */
NSRect GWItemFlowSliderKnob(NSRect track, NSUInteger count, NSUInteger index);

/* The item a knob whose left edge is at x stands on, the nearest when it
 * is between two, the first or last when x is past an end. */
NSUInteger GWItemFlowSliderIndexAt(NSRect track, NSUInteger count, CGFloat x);

/* How a searching window shares the content: the search bar across the
 * top at its own height, the results under it.  A content lower than the
 * bar gives the bar all of it and the results none. */
void GWViewerSearchBarLayout(NSRect content, CGFloat barHeight, NSRect *bar, NSRect *list);

/* Moves the picture in a top-down bitmap of 8-bit samples, alpha last in
 * each pixel, down until its lowest visible row is the bitmap's last row,
 * and clears the rows freed at the top.  Item Flow mirrors a picture at its
 * bottom edge, so an icon with transparent space under it would float above
 * its reflection.  Rows only a quarter opaque or less, such as an icon's
 * soft shadow, count as empty and fall off the bottom.  Returns how many
 * rows it moved; a picture with nothing visible is not moved. */
NSUInteger GWViewerItemFlowSettlePicture(unsigned char *pixels, NSUInteger height,
                                         NSUInteger bytesPerRow, NSUInteger bytesPerPixel);

/* A window's content rect, fitted with its title bar of @p titleHeight into
 * @p area (all in screen pixels, origin at the bottom left): moved in from
 * the edges it hangs off, and shrunk only when it is larger than the area.
 * A folder's window can have been stored on a larger screen, and the window
 * manager shrinks a window that does not fit by its own rule, which the
 * window would then fight for its size. */
NSRect GWViewerContentRectFittingArea(NSRect content, CGFloat titleHeight, NSRect area);
