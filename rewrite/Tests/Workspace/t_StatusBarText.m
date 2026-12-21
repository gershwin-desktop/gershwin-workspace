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

  [pool release];
  return 0;
}
