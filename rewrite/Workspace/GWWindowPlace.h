/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Window placement as pure arithmetic on points, sizes and rectangles, so
 * it can be tested without a screen. */

#import <AppKit/AppKit.h>

/* The top-left of the next Info window (S-INSP-003): the first one starts
 * near the top left of the visible area; each later one steps down and to
 * the right of the last.  A window taller than the screen steps on while
 * its upper half shows, and the steps start over when one would not fit. */
static inline NSPoint GWCascadeTopLeft(NSPoint last, BOOL hasLast, NSSize size, NSRect visible,
                                       CGFloat step)
{
  NSPoint start = NSMakePoint(NSMinX(visible) + 60, NSMaxY(visible) - 30);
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
