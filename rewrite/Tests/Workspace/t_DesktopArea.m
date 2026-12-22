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

  START_SET("S-DESK-022 a dropped file's position is written when it arrives")
  NSMutableSet *awaited = [NSMutableSet setWithObjects:@"a.txt", @"b.txt", nil];
  PASS([GWDesktopTakeArrivals(awaited, [NSArray arrayWithObjects:@"old.txt", nil]) count] == 0 &&
           [awaited count] == 2,
       "before the operation brings them nothing is written and both are awaited")
  NSArray *arrived =
      GWDesktopTakeArrivals(awaited, [NSArray arrayWithObjects:@"old.txt", @"a.txt", nil]);
  PASS([arrived isEqual:[NSArray arrayWithObject:@"a.txt"]],
       "the one that arrived is to be written")
  PASS([awaited isEqual:[NSSet setWithObject:@"b.txt"]], "and is no longer awaited")
  PASS([GWDesktopTakeArrivals(awaited, [NSArray arrayWithObjects:@"a.txt", nil]) count] == 0,
       "a later change does not write it again")
  PASS([GWDesktopTakeArrivals(awaited, [NSArray arrayWithObjects:@"a.txt", @"b.txt", nil])
           isEqual:[NSArray arrayWithObject:@"b.txt"]] &&
           [awaited count] == 0,
       "the other is written when it comes")
  END_SET("S-DESK-022 a dropped file's position is written when it arrives")

  START_SET("S-DESK-005 a press that puts a Dock stack away clears the desktop's selection")
  NSArray *own =
      [NSArray arrayWithObjects:[NSValue valueWithRect:NSMakeRect(100, 100, 300, 200)],
                                [NSValue valueWithRect:NSMakeRect(250, 0, 300, 70)], nil];
  PASS(GWDesktopStackPressClearsSelection(NSMakePoint(600, 400), own, NO, NO, NO),
       "a press on the empty desktop clears it")
  PASS(GWDesktopStackPressClearsSelection(NSMakePoint(600, 400), nil, NO, NO, NO),
       "with no other window of ours too")
  PASS(!GWDesktopStackPressClearsSelection(NSMakePoint(200, 150), own, NO, NO, NO),
       "a press on a folder window leaves it")
  PASS(!GWDesktopStackPressClearsSelection(NSMakePoint(300, 20), own, NO, NO, NO),
       "a press on the Dock leaves it")
  PASS(GWDesktopStackPressClearsSelection(NSMakePoint(99, 150), own, NO, NO, NO) &&
           GWDesktopStackPressClearsSelection(NSMakePoint(200, 300), own, NO, NO, NO),
       "a press just beside a window of ours clears it")
  PASS(!GWDesktopStackPressClearsSelection(NSMakePoint(600, 400), own, YES, NO, NO),
       "a press on a window of another program leaves it")
  PASS(!GWDesktopStackPressClearsSelection(NSMakePoint(600, 400), own, NO, YES, NO),
       "a press on a desktop icon leaves it and selects nothing")
  PASS(!GWDesktopStackPressClearsSelection(NSMakePoint(600, 400), own, NO, NO, YES),
       "a name being edited is left alone")
  END_SET("S-DESK-005 a press that puts a Dock stack away clears the desktop's selection")
  [pool release];
  return 0;
}
