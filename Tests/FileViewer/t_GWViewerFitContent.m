/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder's stored window can be larger than the screen it opens on
 * (saved on a bigger one).  The window manager shrinks such a window
 * itself, and the window then fought it for its size; it opens fitted to
 * the usable area instead. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWViewerGeometry.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  /* An 800x600 screen under a 22 pixel menu bar, title bars 22 high. */
  NSRect area = NSMakeRect(0, 0, 800, 578);
  NSRect fitted;

  fitted = GWViewerContentRectFittingArea(NSMakeRect(100, 150, 400, 300), 22, area);
  PASS(NSEqualRects(fitted, NSMakeRect(100, 150, 400, 300)), "a window that fits is left alone");

  fitted = GWViewerContentRectFittingArea(NSMakeRect(0, 64, 1280, 692), 22, area);
  PASS(NSEqualRects(fitted, NSMakeRect(0, 0, 800, 556)),
       "one larger than the area takes all of it, title bar included");

  fitted = GWViewerContentRectFittingArea(NSMakeRect(600, 500, 400, 300), 22, area);
  PASS(NSEqualRects(fitted, NSMakeRect(400, 256, 400, 300)),
       "one hanging off the right and top edges moves in, at its own size");

  fitted = GWViewerContentRectFittingArea(NSMakeRect(-50, -30, 400, 300), 22, area);
  PASS(NSEqualRects(fitted, NSMakeRect(0, 0, 400, 300)), "and so does one off the left and bottom");

  [arp release];
  return 0;
}
