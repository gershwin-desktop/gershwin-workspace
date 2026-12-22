/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Window placement as pure arithmetic on points, sizes and rectangles, so
 * it can be tested without a screen. */

#import <AppKit/AppKit.h>

/* The top-left of the next Info window (S-INSP-003): the first one starts
 * right of the middle of the visible area, a little below its top; each later one steps down and to
 * the right of the last.  A window taller than the screen steps on while
 * its upper half shows, and the steps start over when one would not fit. */
static inline NSPoint GWCascadeTopLeft(NSPoint last, BOOL hasLast, NSSize size, NSRect visible,
                                       CGFloat step)
{
  NSPoint start = NSMakePoint(NSMidX(visible) + 150, NSMaxY(visible) - 24);
  if (!hasLast) {
    return start;
  }
  NSPoint topLeft = NSMakePoint(last.x + step, last.y - step);
  if (topLeft.y - size.height / 2 < NSMinY(visible) || topLeft.x + size.width > NSMaxX(visible)) {
    return start;
  }
  return topLeft;
}

/* The frame of the progress window (S-OPS-202): where the user left it when
 * that lies wholly on a screen, else centred near the top below the menu
 * bar.  screens holds the screens' frames as NSValues. */
static inline NSRect GWProgressPanelFrame(NSRect frame, BOOL hasStored, NSPoint storedTopLeft,
                                          NSArray *screens, NSRect visible)
{
  if (hasStored) {
    NSRect candidate = frame;
    candidate.origin = NSMakePoint(storedTopLeft.x, storedTopLeft.y - NSHeight(frame));
    for (NSValue *screen in screens) {
      if (NSContainsRect([screen rectValue], candidate)) {
        return candidate;
      }
    }
  }
  frame.origin.x = floor(NSMidX(visible) - NSWidth(frame) / 2);
  frame.origin.y = NSMaxY(visible) - 80 - NSHeight(frame);
  return frame;
}

/* Whether a move of the progress window is stored as the user's place
 * (S-OPS-202): only a move of a visible window; the layout done before the
 * first show, and the window's own resizing, are not the user's. */
static inline BOOL GWProgressPanelStoresMove(BOOL arranging, BOOL visible)
{
  return visible && !arranging;
}

/* The content size of the progress window for count rows (S-OPS-203): as
 * tall as its rows and the one-point lines between them, at most
 * visibleRows; more rows keep that height and bring a scroller beside the
 * rows.  With no rows it keeps the room of one, so it never collapses. */
static inline NSSize GWProgressPanelContentSize(NSUInteger count, CGFloat width, CGFloat rowHeight,
                                                NSUInteger visibleRows, CGFloat scrollerWidth)
{
  NSUInteger shown = MAX(MIN(count, visibleRows), (NSUInteger)1);
  CGFloat height = (CGFloat)shown * rowHeight + (CGFloat)(shown - 1);
  return NSMakeSize(width + (count > visibleRows ? scrollerWidth : 0), height);
}

/* The frame of row index in the progress window's flipped stack of rows
 * (S-OPS-203): rows from the top, one point apart for the line. */
static inline NSRect GWProgressRowFrame(NSUInteger index, CGFloat width, CGFloat rowHeight)
{
  return NSMakeRect(0, (CGFloat)index * (rowHeight + 1), width, rowHeight);
}

/* The one-point line in the gap above row index (index 1 and on). */
static inline NSRect GWProgressSeparatorRect(NSUInteger index, CGFloat width, CGFloat rowHeight)
{
  return NSMakeRect(0, (CGFloat)index * (rowHeight + 1) - 1, width, 1);
}

/* frame given a new size with its left and top edges where they were, so a
 * window that grows or shrinks with its rows keeps its top (S-OPS-203). */
static inline NSRect GWFrameKeepingTop(NSRect frame, NSSize size)
{
  return NSMakeRect(NSMinX(frame), NSMaxY(frame) - size.height, size.width, size.height);
}

/* A stored content rectangle fitted to the screen's visible frame
 * (S-VIEW-330, Q-C-0104).  The title bar hangs above the content, so it
 * counts against the area: the rectangle is shrunk only when content plus
 * title bar is larger than the area, and moved in from the edges it hangs
 * over. */
static inline NSRect GWWindowPlaceFit(NSRect content, NSRect visible, CGFloat titleBar)
{
  visible.size.height -= titleBar;
  content.size.width = MIN(NSWidth(content), NSWidth(visible));
  content.size.height = MIN(NSHeight(content), NSHeight(visible));
  content.origin.x = MIN(MAX(NSMinX(content), NSMinX(visible)), NSMaxX(visible) - NSWidth(content));
  content.origin.y =
      MIN(MAX(NSMinY(content), NSMinY(visible)), NSMaxY(visible) - NSHeight(content));
  return content;
}

/* The frame of a viewer window with no stored place (S-VIEW-323).  The
 * first one has its top left 100 points in from the top left of the
 * screen; each later one steps right 100 points and down 100 (a spatial
 * window) or 141 (a browsing window) from the window in front, `last`.  The
 * result stays 50 points clear of the right edge, and of the bottom of the
 * free area (the screen without the menu bar and the Dock) when it is a
 * browsing window, as far as the room allows, and is shrunk to the free
 * area when it is larger.  Frames are in screen coordinates, origin bottom
 * left. */
static inline NSRect GWNewViewerFrame(NSSize size, BOOL spatial, NSRect last, BOOL hasLast,
                                      NSRect screen, NSRect free)
{
  const CGFloat inset = 100, stepX = 100, margin = 50;
  CGFloat stepY = spatial ? 100 : 141;
  NSRect frame = NSMakeRect(NSMinX(screen) + inset, NSMaxY(screen) - inset - size.height,
                            size.width, size.height);
  if (hasLast) {
    frame.origin.x = NSMinX(last) + stepX;
    frame.origin.y = NSMaxY(last) - stepY - size.height;
  }
  frame.size.width = MIN(size.width, NSWidth(free));
  frame.size.height = MIN(size.height, NSHeight(free));
  CGFloat right = MIN(margin, NSWidth(free) - NSWidth(frame));
  CGFloat bottom = spatial ? 0 : MIN(margin, NSHeight(free) - NSHeight(frame));
  frame.origin.x = MIN(MAX(NSMinX(frame), NSMinX(free)), NSMaxX(free) - right - NSWidth(frame));
  frame.origin.y = MIN(MAX(NSMinY(frame), NSMinY(free) + bottom), NSMaxY(free) - NSHeight(frame));
  return frame;
}

/* A new window's frame stepped right and down until no window of `taken`
 * has its top left (S-VIEW-323, Q-C-0088).  It stays 50 points clear of the
 * right edge and on the free area; where it cannot step further it shares
 * the corner. */
static inline NSRect GWFramePastTakenCorners(NSRect frame, NSArray *taken, CGFloat step,
                                             NSRect free)
{
  for (NSUInteger tries = 0; tries < 20; tries++) {
    BOOL occupied = NO;
    for (NSValue *value in taken) {
      NSRect other = [value rectValue];
      if (fabs(NSMinX(other) - NSMinX(frame)) < 2 && fabs(NSMaxY(other) - NSMaxY(frame)) < 2) {
        occupied = YES;
      }
    }
    if (!occupied) {
      break;
    }
    NSRect next = NSOffsetRect(frame, step, -step);
    next.origin.x = MAX(NSMinX(free), MIN(NSMinX(next), NSMaxX(free) - 50 - NSWidth(next)));
    next.origin.y = MAX(NSMinY(next), NSMinY(free));
    if (NSEqualRects(next, frame)) {
      break;
    }
    frame = next;
  }
  return frame;
}

/* frame moved up until its bottom clears the bottom of the usable area,
 * where the Dock is (S-PREF-001); one taller than the area keeps its top,
 * and so its title bar, at the top of the area instead. */
static inline NSRect GWFrameClearOfBottom(NSRect frame, NSRect usable)
{
  frame.origin.y = MAX(NSMinY(frame), NSMinY(usable));
  if (NSMaxY(frame) > NSMaxY(usable)) {
    frame.origin.y = NSMaxY(usable) - NSHeight(frame);
  }
  return frame;
}

/* A content rectangle measured in device pixels as the toolkit wants it at a
 * scale factor (S-LOOK-009, Q-C-0203): the toolkit multiplies the size by
 * the factor, so the size is divided by it; the origin is passed on as is. */
static inline NSRect GWWindowPlaceScaled(NSRect pixels, CGFloat scale)
{
  pixels.size.width /= scale;
  pixels.size.height /= scale;
  return pixels;
}
