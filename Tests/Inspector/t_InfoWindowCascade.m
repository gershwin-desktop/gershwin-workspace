/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_InfoWindowCascade - Info windows opened together step down and to
 * the right, each from the last, so all of them can be told apart.  A
 * window taller than the screen still steps on while its upper half
 * shows; the steps start over at the top once it would not. */

#import "InfoWindow.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect area = NSMakeRect(0, 0, 1280, 778);
  NSSize shortWindow = NSMakeSize(300, 400);
  NSSize tallWindow = NSMakeSize(300, 779);
  NSPoint top = [InfoWindow cascadeStartAfter:NSZeroPoint forSize:shortWindow inArea:area];
  NSPoint lower = NSMakePoint(top.x + 22, top.y - 22);

  START_SET("where the next Info window goes")

  PASS(NSPointInRect(NSMakePoint(top.x, top.y - 1), area) && top.x + shortWindow.width <= 1280,
       "the first window starts near the top, wholly on screen");
  PASS(NSEqualPoints([InfoWindow cascadeStartAfter:lower forSize:shortWindow inArea:area], lower),
       "a window with room steps on from the last one");
  PASS(NSEqualPoints([InfoWindow cascadeStartAfter:lower forSize:tallWindow inArea:area], lower),
       "a window taller than the screen steps on from the last one too");
  PASS(NSEqualPoints([InfoWindow cascadeStartAfter:NSMakePoint(top.x, 300)
                                           forSize:tallWindow
                                            inArea:area],
                     top),
       "the steps start over once the upper half of a tall window would not show");
  PASS(NSEqualPoints([InfoWindow cascadeStartAfter:NSMakePoint(1100, top.y)
                                           forSize:shortWindow
                                            inArea:area],
                     top),
       "the steps start over before a window would leave the screen at the right");

  END_SET("where the next Info window goes")

  [arp release];
  return 0;
}
