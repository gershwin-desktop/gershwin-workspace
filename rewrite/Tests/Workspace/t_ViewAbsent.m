/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of Views.md that were absent: the icon view follows the frame of its
 * holder (S-VIEW-040), the column view leaves an unchanged selection alone
 * (S-VIEW-206), the top separator of a spatial window (S-VIEW-320) and
 * scrollers that need no slack at a fractional scale (S-VIEW-343). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "GWTopSeparator.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwviewabsent-%@",
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:1] writeToFile:[root stringByAppendingPathComponent:@"a.txt"]
                                     atomically:NO];
  GWItem *item = [GWItem itemAtPath:[root stringByAppendingPathComponent:@"a.txt"]];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = @[ item ];

  START_SET("S-VIEW-040 the icon view follows the frame of its holder")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSScrollView *scroll =
      [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
  GWIconLayout *icons =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  icons.collection = collection;
  [scroll setDocumentView:icons];
  [icons tileForVisibleSize:[scroll contentSize]];
  [scroll setFrameSize:NSMakeSize(600, 400)];
  PASS(NSWidth([icons frame]) >= [scroll contentSize].width,
       "a resize of the holder tiles the icon view to the new size");
  END_SET("S-VIEW-040 the icon view follows the frame of its holder")

  START_SET("S-VIEW-206 an unchanged selection leaves the columns alone")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  GWStubSelectedItems = [@[ item ] retain];
  [columns reloadItems];
  /* The listing is read from the collection, so a changed collection shows
   * whether the columns were rebuilt. */
  collection.items = @[];
  [columns refreshSelection];
  PASS([[columns displayedItems] count] == 1, "the same selection does not rebuild the columns");
  GWStubSelectedItems = nil;
  [columns refreshSelection];
  PASS([[columns displayedItems] count] == 0, "another selection does");
  END_SET("S-VIEW-206 an unchanged selection leaves the columns alone")

  START_SET("S-VIEW-320 the top separator is one point, draws only and stays on top")
  GWTopSeparator *line =
      [[[GWTopSeparator alloc] initWithFrame:NSMakeRect(0, 99, 100, 1)] autorelease];
  NSView *host = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
  [host addSubview:line];
  PASS([line hitTest:NSMakePoint(50, 99.5)] == nil, "a click on it reaches nothing");
  [host setFrameSize:NSMakeSize(150, 140)];
  PASS(NSMaxY([line frame]) == 140 && NSWidth([line frame]) == 150 && NSHeight([line frame]) == 1,
       "a resize keeps it one point high on the top edge, as wide as the window");
  END_SET("S-VIEW-320 the top separator is one point, draws only and stays on top")

  START_SET("S-VIEW-343 content a fraction over the room needs no scroller")
  PASS(GWDocumentExtent(400.4, 400) == 400, "slack under a point from rounding is dropped");
  PASS(GWDocumentExtent(401, 400) == 400,
       "S-VIEW-382 a point over is dropped too: the scroll view shows no scroller for it");
  PASS(GWDocumentExtent(401.5, 400) == 401.5, "a real overflow stays");
  PASS(GWDocumentExtent(300, 400) == 400, "less content than room gets the room");
  END_SET("S-VIEW-343 content a fraction over the room needs no scroller")

  [files removeItemAtPath:root error:NULL];
  [pool drain];
  return 0;
}
