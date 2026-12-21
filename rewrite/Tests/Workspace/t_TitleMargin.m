/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A title keeps a small margin on its left that it leaves free, or is shortened to
 * leave it (S-VIEW-023, Q-A-0308). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWIconLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Q-A-0308 the title rect leaves the left margin free")
  NSRect plate = NSMakeRect(10, 20, 100, 15);
  NSRect text = GWPlateTitleRect(plate);
  PASS(GWPlateTitleMargin > 0 && NSMinX(text) - NSMinX(plate) >= GWPlateTitleMargin,
       "the text starts a margin inside the plate");
  PASS(NSMaxX(text) <= NSMaxX(plate) && NSMinY(text) == NSMinY(plate) &&
           NSHeight(text) == NSHeight(plate),
       "it stays within the plate and keeps its height");
  END_SET("Q-A-0308 the title rect leaves the left margin free")

  START_SET("S-VIEW-023 a long title beside the icon is shortened to fit the plate and margin")
  if (!StartApplicationServer()) {
    return 1;
  }
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *name = @"a-very-long-title-that-cannot-fit-on-one-line-of-the-plate-WWWWWWWWWWWWWWWW";
  [[NSMutableData dataWithLength:1] writeToFile:[folder stringByAppendingPathComponent:name]
                                     atomically:NO];
  GWItem *item = [GWItem itemAtPath:[folder stringByAppendingPathComponent:name]];
  GWIconLayout *layout =
      [[[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)] autorelease];
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = @[ item ];
  layout.collection = collection;
  layout.labelOnRight = YES;
  [layout tileForVisibleSize:NSMakeSize(600, 400)];
  NSRect label = [layout rectOfPart:GWItemPartLabel forItem:item];
  PASS(NSWidth(label) <= MAX(layout.iconSize * 2, 120),
       "plate and margins together stay within the width the plate was given");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-VIEW-023 a long title beside the icon is shortened to fit the plate and margin")
  [pool release];
  return 0;
}
