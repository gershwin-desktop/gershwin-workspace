/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The area desktop icons may use (S-DESK-011, Q-B-0202, Q-A-0305). */

#import "GWDesktopArea.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DESK-011 the usable area of the primary monitor")
  NSRect primary = NSMakeRect(100, 0, 1000, 800);
  PASS(NSEqualRects(GWDesktopUsableArea(primary, 22, GWScreenEdgeBottom, 70),
                    NSMakeRect(100, 22, 1000, 708)),
       "a bottom Dock takes its height and the menu bar its strip")
  PASS(NSEqualRects(GWDesktopUsableArea(primary, 22, GWScreenEdgeLeft, 70),
                    NSMakeRect(170, 22, 930, 778)),
       "a left Dock takes its width from the left")
  PASS(NSEqualRects(GWDesktopUsableArea(primary, 22, GWScreenEdgeRight, 70),
                    NSMakeRect(100, 22, 930, 778)),
       "a right Dock takes its width from the right")
  PASS(NSEqualRects(GWDesktopUsableArea(primary, 22, GWScreenEdgeBottom, 0),
                    NSMakeRect(100, 22, 1000, 778)),
       "a hidden Dock takes nothing")
  NSRect icons = GWDesktopIconArea(NSMakeRect(100, 22, 1000, 708));
  PASS(NSEqualRects(icons, NSMakeRect(126, 34, 974, 688)),
       "the icon area keeps a margin at the top, at the bottom and on the left")
  END_SET("S-DESK-011 the usable area of the primary monitor")
  [pool release];
  return 0;
}
