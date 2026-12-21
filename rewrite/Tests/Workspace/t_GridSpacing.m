/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The grid spacing is the distance between the starts of neighbouring
 * cells in both directions, and zero keeps the spacing computed from the
 * icon and text size (Q-A-0169, S-VIEW-016). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"

static GWIconLayout *LayoutOf(NSArray *items)
{
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  layout.collection = collection;
  return layout;
}

/* The distance between the first two cells across and then down. */
static NSSize Pitch(GWIconLayout *layout)
{
  [layout reloadItems];
  [layout tileForVisibleSize:NSMakeSize(2000, 600)];
  NSPoint a = [layout.grid placeOfCell:0];
  NSPoint b = [layout.grid placeOfCell:1];
  [layout tileForVisibleSize:NSMakeSize(60, 2000)];
  NSPoint c = [layout.grid placeOfCell:1];
  return NSMakeSize(b.x - a.x, c.y - a.y);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Q-A-0169 grid spacing is the distance between cell starts, zero means computed")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwgrid-%@", [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"x" writeToFile:[root stringByAppendingPathComponent:@"a"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
  [@"x" writeToFile:[root stringByAppendingPathComponent:@"b"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
  NSArray *items = @[
    [GWItem itemAtPath:[root stringByAppendingPathComponent:@"a"]],
    [GWItem itemAtPath:[root stringByAppendingPathComponent:@"b"]]
  ];
  GWIconLayout *layout = LayoutOf(items);
  layout.iconSize = 48;

  layout.gridSpacing = 120;
  NSSize wide = Pitch(layout);
  layout.gridSpacing = 140;
  NSSize wider = Pitch(layout);
  PASS(wider.width - wide.width == 20 && wider.height - wide.height == 20,
       "a spacing 20 larger moves neighbouring cells 20 further apart, across and down");
  PASS(wide.width == wide.height && wide.width == 48 + 120 - 22,
       "and the distance between starts follows the spacing and the icon size");

  layout.gridSpacing = 0;
  NSSize computed = Pitch(layout);
  PASS(computed.width > 0 && computed.width == computed.height,
       "zero keeps a spacing computed from the sizes");
  layout.textSize = layout.textSize + 6;
  layout.showItemInfo = YES;
  NSSize larger = Pitch(layout);
  PASS(larger.width >= computed.width && larger.height > computed.height,
       "and it grows with the text, which a stored spacing does not");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("Q-A-0169 grid spacing is the distance between cell starts, zero means computed")
  [pool release];
  return 0;
}
