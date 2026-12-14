/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserSelectionCost - a column hands out its selection without
 * looking at the disk.  Menus ask for the selection each time they are
 * updated, once for every item that depends on it, and a column with
 * thousands of rows selected looked up every one of them each time. */

#import "FSNBrowser.h"
#import "FSNBrowserColumn.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const NSUInteger Count = 2000;
static NSUInteger looked = 0;

@implementation FSNode (CountedValidity)
- (BOOL)countedIsValid
{
  looked++;
  return [self countedIsValid];
}
@end

static void swapIsValid(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([FSNode class], @selector(isValid)),
      class_getInstanceMethod([FSNode class], @selector(countedIsValid)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsncolselcost-%d", getpid()]];
  FSNBrowser *browser;
  FSNBrowserColumn *col;
  NSArray *paths;
  NSArray *nodes;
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
  [col selectCells:[[col cmatrix] cells] sendAction:NO];

  swapIsValid();
  paths = [col selectedPaths];
  nodes = [col selectedNodes];
  swapIsValid();
  PASS([paths count] == Count && [nodes count] == Count, "every selected row is handed out");
  PASS(looked == 0, "handing out the selection looks at the disk %lu times", (unsigned long)looked);

  [browser release];
  [fm removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
