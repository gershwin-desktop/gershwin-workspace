/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A press on the desktop hits an icon only on its image or its name, in
 * the layout's own coordinates (S-DESK-032, S-DESK-025, Q-A-0196,
 * Q-B-0203), and names on the desktop are drawn light (S-DESK-025). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDesktopLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwdeskhit-%d", (int)getpid()]]
      stringByResolvingSymlinksInPath];
  NSFileManager *files = [NSFileManager defaultManager];
  [files removeItemAtPath:root error:NULL];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in @[ @"one.txt", @"two.txt", @"three.txt" ]) {
    NSString *path = [root stringByAppendingPathComponent:name];
    [@"x" writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [items addObject:[GWItem itemAtPath:path]];
  }

  START_SET("S-DESK-032 S-DESK-025 Q-A-0196 Q-B-0203 hit testing on the desktop")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWDesktopLayout *layout =
      [[[GWDesktopLayout alloc] initWithFrame:NSMakeRect(0, 0, 1000, 700)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  layout.iconSize = 48;
  [layout setIconArea:NSMakeRect(0, 22, 1000, 650)];
  [layout tileForVisibleSize:NSMakeSize(1000, 700)];
  GWItem *first = [items objectAtIndex:0];
  GWItem *second = [items objectAtIndex:1];
  NSRect icon = [layout rectOfPart:GWItemPartIcon forItem:first];
  NSRect label = [layout rectOfPart:GWItemPartLabel forItem:first];
  PASS([layout itemAtPoint:NSMakePoint(NSMidX(icon), NSMidY(icon))] == first,
       "a press on the image hits the icon");
  PASS([layout itemAtPoint:NSMakePoint(NSMidX(label), NSMidY(label))] == first,
       "a press on the name hits the icon");
  /* Every point of the cell and a margin round it that is on neither the image nor
   * the name hits nothing, however close it is to them. */
  NSRect whole = NSInsetRect([layout rectOfPart:GWItemPartWhole forItem:first], -20, -20);
  BOOL strict = YES;
  NSUInteger outside = 0;
  for (CGFloat x = NSMinX(whole); x < NSMaxX(whole); x += 2) {
    for (CGFloat y = NSMinY(whole); y < NSMaxY(whole); y += 2) {
      NSPoint point = NSMakePoint(x, y);
      BOOL onPart = NSPointInRect(point, icon) || NSPointInRect(point, label);
      if (!onPart) {
        outside++;
      }
      strict = strict && ([layout itemAtPoint:point] == first) == onPart;
    }
  }
  PASS(outside > 0 && strict, "a press hits the icon exactly where it is on the image or the name");
  PASS([layout itemAtPoint:NSMakePoint(1, 1)] == nil,
       "a press near the layout's origin does not hit an icon that is elsewhere");
  NSRect secondIcon = [layout rectOfPart:GWItemPartIcon forItem:second];
  PASS([layout itemAtPoint:NSMakePoint(NSMidX(secondIcon), NSMidY(secondIcon))] == second,
       "another icon is hit on its own image");
  /* Drawn over a middle grey, a light name shows both light text and the
   * dark copy under it; without the copy nothing is darker than the ground. */
  layout.backgroundColor = [NSColor colorWithCalibratedWhite:0.5 alpha:1];
  NSWindow *window = [[[NSWindow alloc] initWithContentRect:[layout frame]
                                                  styleMask:NSBorderlessWindowMask
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO] autorelease];
  [window setContentView:layout];
  [window orderFront:nil];
  [layout lockFocus];
  [layout drawRect:[layout bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[layout bounds]] autorelease];
  [layout unlockFocus];
  NSUInteger light = 0, dark = 0;
  for (NSInteger x = (NSInteger)NSMinX(label); x < (NSInteger)NSMaxX(label); x++) {
    for (NSInteger y = (NSInteger)NSMinY(label); y < (NSInteger)NSMaxY(label); y++) {
      NSUInteger pixel[5] = { 0 };
      [rep getPixel:pixel atX:x y:y];
      light += pixel[0] > 220 && pixel[1] > 220;
      dark += pixel[0] < 100 && pixel[1] < 100;
    }
  }
  PASS(light > 5 && dark > 5, "S-DESK-025 a desktop name is light with a shadow (%lu %lu)",
       (unsigned long)light, (unsigned long)dark);
  NSString *longPath =
      [root stringByAppendingPathComponent:
                @"a very long file name that keeps going on for quite a while.txt"];
  [@"x" writeToFile:longPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  collection.items = @[ [GWItem itemAtPath:longPath] ];
  [layout reloadItems];
  NSRect long_ = [layout rectOfPart:GWItemPartLabel forItem:[collection.items objectAtIndex:0]];
  PASS(NSWidth(long_) <= 120 && NSHeight(long_) > NSHeight(label),
       "S-VIEW-024 a long desktop name takes two lines within its column (%s)",
       [NSStringFromRect(long_) UTF8String]);
  collection.items = items;
  [layout reloadItems];
  /* The desktop window is never key while a folder window is, and AppKit hands a press on a
   * window that is not key to the view only when the view takes the first mouse event. */
  PASS([layout acceptsFirstMouse:nil],
       "a press on the desktop reaches its icons while another window is key (S-DESK-004)");
  END_SET("S-DESK-032 S-DESK-025 Q-A-0196 Q-B-0203 hit testing on the desktop")

  [files removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
