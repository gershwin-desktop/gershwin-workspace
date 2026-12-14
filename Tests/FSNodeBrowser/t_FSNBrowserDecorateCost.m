/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserDecorateCost - the icon loader hands a column its items one
 * by one, in the order of its rows, and a column found each item's row by
 * comparing it with every row before it: for a folder of thousands of
 * items that was millions of comparisons. */

#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNIconLoader.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const NSUInteger Count = 2000;
static NSUInteger compared = 0;

@implementation FSNode (CountedEquality)
- (BOOL)countedIsEqualToNode:(FSNode *)other
{
  compared++;
  return [self countedIsEqualToNode:other];
}
@end

static void swapEquality(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([FSNode class], @selector(isEqualToNode:)),
      class_getInstanceMethod([FSNode class], @selector(countedIsEqualToNode:)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsncoldeco-%d", getpid()]];
  FSNBrowser *browser;
  FSNBrowserColumn *col;
  NSArray *cells;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm removeFileAtPath:root handler:nil];
  [fm createDirectoryAtPath:root attributes:nil];
  for (i = 0; i < Count; i++) {
    [[NSData data]
        writeToFile:[root
                        stringByAppendingPathComponent:[NSString stringWithFormat:@"f%05lu",
                                                                                  (unsigned long)i]]
         atomically:NO];
  }

  browser = [[FSNBrowser alloc] initWithBaseNode:[FSNode nodeWithPath:root]
                                  visibleColumns:3
                                        scroller:nil
                                      cellsIcons:NO
                                      acceptsDnd:NO
                                   editableCells:NO
                                 selectionColumn:NO];
  [browser setFrame:NSMakeRect(0, 0, 602, 300)];
  [browser loadColumnZero];
  col = [browser columnWithPath:root];
  cells = [[col cmatrix] cells];

  /* Each row's own item, as the loader gives them back, in row order. */
  swapEquality();
  for (i = 0; i < [cells count]; i++) {
    [col fsnLoaderDecorateNode:[[cells objectAtIndex:i] node]];
  }
  swapEquality();
  PASS([cells count] == Count, "every item has a row");
  PASS(compared < 4 * Count, "finding the rows takes %lu comparisons", (unsigned long)compared);

  [browser release];
  [fm removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
