/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNIconsViewSortNames - putting icons in name order works the name each
 * item shows out once, not twice for every comparison: the shown name looks
 * at the disk the item is on, the extension preferences and the item's own
 * metadata, and sorting a folder compares its items many times over. */

#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const NSUInteger Count = 300;
static NSUInteger asked = 0;

@implementation FSNode (CountedDisplayName)
- (NSString *)countedDisplayName
{
  asked++;
  return [self countedDisplayName];
}
@end

static void swapDisplayName(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([FSNode class], @selector(displayName)),
      class_getInstanceMethod([FSNode class], @selector(countedDisplayName)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsnsortnames-%d", getpid()]];
  NSScrollView *scroll;
  FSNIconsView *view;
  NSArray *reps;
  BOOL ordered = YES;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  [fm removeFileAtPath:root handler:nil];
  [fm createDirectoryAtPath:root attributes:nil];
  /* Written out of order, so the sort has work to do. */
  for (i = 0; i < Count; i++) {
    NSUInteger n = (i * 7919) % Count;

    [@"" writeToFile:[root stringByAppendingPathComponent:[NSString
                                                              stringWithFormat:@"item %lu.txt",
                                                                               (unsigned long)n]]
          atomically:NO];
  }

  view = [[FSNIconsView alloc] init];
  scroll = [[[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)] autorelease];
  [scroll setDocumentView:view];

  swapDisplayName();
  [view showContentsOfNode:[FSNode nodeWithPath:root]];
  swapDisplayName();

  reps = [view reps];
  for (i = 1; i < [reps count]; i++) {
    if ([[[reps objectAtIndex:i - 1] node] compareAccordingToName:[[reps objectAtIndex:i] node]] ==
        NSOrderedDescending) {
      ordered = NO;
    }
  }
  PASS([reps count] == Count && ordered, "the icons are in name order");
  PASS(asked < Count * 4, "%lu items ask for their shown name %lu times", (unsigned long)Count,
       (unsigned long)asked);

  [view release];
  [fm removeFileAtPath:root handler:nil];
  [arp release];
  return 0;
}
