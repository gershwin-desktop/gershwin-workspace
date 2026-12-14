/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListSelectByNode - selecting rows by their items finds each row's
 * item among those asked for at once, not by going through all of them for
 * every row: switching a window of thousands of selected items to a list
 * compared every row with every selected item. */

#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const NSUInteger Count = 2000;
static NSUInteger compared = 0;

@implementation FSNode (CountedEquality)
- (BOOL)countedIsEqual:(id)other
{
  compared++;
  return [self countedIsEqual:other];
}
@end

static void swapIsEqual(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([FSNode class], @selector(isEqual:)),
      class_getInstanceMethod([FSNode class], @selector(countedIsEqual:)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsnlistselbynode-%d", getpid()]];
  NSMutableArray *half = [NSMutableArray array];
  NSScrollView *scroll;
  FSNListView *view;
  NSUInteger i;

  [NSApplication sharedApplication];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  for (i = 0; i < Count; i++) {
    NSString *path = [dir
        stringByAppendingPathComponent:[NSString stringWithFormat:@"f%05lu", (unsigned long)i]];

    [[NSData data] writeToFile:path atomically:NO];
    if (i % 2 == 0) {
      [half addObject:[FSNode nodeWithPath:path]];
    }
  }

  scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)];
  view = [[FSNListView alloc] initWithFrame:[[scroll contentView] bounds]
                            dataSourceClass:[FSNListViewDataSource class]];
  [scroll setDocumentView:view];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  swapIsEqual();
  [view selectRepsOfSubnodes:half];
  swapIsEqual();
  PASS([[view selectedReps] count] == Count / 2, "the rows of the items asked for are selected");
  PASS(compared < Count * 4, "selecting %lu of %lu rows compares items %lu times",
       (unsigned long)(Count / 2), (unsigned long)Count, (unsigned long)compared);

  [scroll setDocumentView:nil];
  [view release];
  [scroll release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
