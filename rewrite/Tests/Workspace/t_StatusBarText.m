/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0084 (S-VIEW-315): the status line shows the room left on the disk
 * when the disk reports it, and leaves it out when it does not. */

#import "GWViewerChrome.h"
#import "Testing.h"

/* What GWViewerChrome.m takes from the preview, the inspector and the icons;
 * the status line reaches none of them. */
@interface GWLookInsidePreview : NSObject
@end
@implementation GWLookInsidePreview
@end
@interface GWInspector : NSObject
@end
@implementation GWInspector
@end

NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = NSTemporaryDirectory();

  START_SET("Q-C-0084 S-VIEW-315 the status line and the free space")
  NSString *with = [GWStatusBar textForCount:3 selected:0 folder:folder];
  PASS([with hasSuffix:@" available"] && [with rangeOfString:@", "].location != NSNotFound,
       "the room left follows the count when the disk reports it");
  PASS([[GWStatusBar textForCount:3 selected:2 folder:folder] hasPrefix:@"2 of 3 selected"],
       "a selection is counted against the items");
  NSString *none = [GWStatusBar textForCount:3
                                    selected:0
                                      folder:@"/no/such/folder/for/gw-status-test"];
  PASS([none rangeOfString:@"available"].location == NSNotFound,
       "a disk that reports nothing leaves the room left out");
  PASS([none length] > 0 && [none rangeOfString:@","].location == NSNotFound,
       "and the count stands alone, without a dangling comma");
  END_SET("Q-C-0084 S-VIEW-315 the status line and the free space")

  START_SET("S-VIEW-315 a selection never waits for the disk")
  NSString *gone = [folder stringByAppendingPathComponent:@"gw-status-gone"];
  [[NSFileManager defaultManager] createDirectoryAtPath:gone
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  GWStatusBar *bar = [[GWStatusBar alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
  [bar showCount:3 selected:0 folder:gone];
  PASS([[bar text] hasPrefix:@"3 item"] &&
           [[bar text] rangeOfString:@"available"].location == NSNotFound,
       "a new folder shows its count at once, without waiting for its disk");
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5.0];
  while (![[bar text] hasSuffix:@" available"] && [until timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS([[bar text] hasSuffix:@" available"], "and the room left once the disk has answered");
  [[NSFileManager defaultManager] removeItemAtPath:gone error:NULL];
  [bar showCount:3 selected:2 folder:gone];
  PASS([[bar text] hasPrefix:@"2 of 3 selected"] && [[bar text] hasSuffix:@" available"],
       "the room known from before is shown at once");
  [bar release];
  END_SET("S-VIEW-315 a selection never waits for the disk")

  START_SET("S-SRCH-400 the status line of a search")
  PASS([[GWStatusBar textForResultCount:0 selected:0] isEqual:@"0 items"],
       "no result reads 0 items, not Zero items");
  PASS([[GWStatusBar textForResultCount:3 selected:0] isEqual:@"3 items"],
       "results are counted without the room left");
  PASS([[GWStatusBar textForResultCount:1 selected:0] isEqual:@"1 item"], "one result");
  PASS([[GWStatusBar textForResultCount:3 selected:2] isEqual:@"2 of 3 selected"],
       "a selection is counted against the results");
  GWStatusBar *results = [[GWStatusBar alloc] initWithFrame:NSMakeRect(0, 0, 300, 20)];
  [results showCount:3 selected:0 folder:folder];
  [results showResultCount:2 selected:0];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
  PASS_EQUAL([results text], @"2 items", "a free space read still under way does not replace it");
  [results release];
  END_SET("S-SRCH-400 the status line of a search")

  START_SET("S-SRCH-400 the sidebar stays at the top while the search bar shows")
  NSRect side, bar;
  NSRect rest = GWSplitSidebarAndSearchBar(NSMakeRect(0, 0, 800, 500), 160, 30, &side, &bar);
  PASS(NSEqualRects(side, NSMakeRect(0, 0, 160, 500)), "the sidebar keeps the whole height");
  PASS(NSEqualRects(bar, NSMakeRect(160, 470, 640, 30)), "the search bar sits beside it");
  PASS(NSEqualRects(rest, NSMakeRect(160, 0, 640, 470)), "the items take the rest");
  END_SET("S-SRCH-400 the sidebar stays at the top while the search bar shows")

  [pool release];
  return 0;
}
