/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserFreesNodes.m - a column view lets go of the items it showed
 * when it goes.  Each window switched to columns kept every item of its
 * folder alive, thousands of nodes for a large folder, long after the
 * window had closed. */

#import "FSNBrowser.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static void showAndRelease(NSString *dir)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  FSNBrowser *browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:dir]
                                              visibleColumns:3
                                                    scroller:nil
                                                  cellsIcons:YES
                                                  acceptsDnd:NO
                                               editableCells:NO
                                             selectionColumn:NO];

  [browser setFrame:NSMakeRect(0, 0, 602, 300)];
  [browser loadColumnZero];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
  [browser release];
  [pool release];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNBrowserFreesNodes_%d",
                                                                (int)getpid()]];
  int before;
  int i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  for (i = 0; i < 40; i++) {
    [@"x" writeToFile:[dir stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d.txt", i]]
           atomically:NO];
  }
  for (i = 0; i < 5; i++) {
    [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:[NSString
                                                                      stringWithFormat:@"d%d", i]]
        withIntermediateDirectories:NO
                         attributes:nil
                              error:NULL];
  }

  /* The first view warms the caches that live as long as the process. */
  showAndRelease(dir);
  GSDebugAllocationActive(YES);
  before = GSDebugAllocationCount([FSNode class]);
  showAndRelease(dir);
  showAndRelease(dir);
  PASS(GSDebugAllocationCount([FSNode class]) <= before,
       "a column view that is gone leaves none of its folder's items behind");

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
