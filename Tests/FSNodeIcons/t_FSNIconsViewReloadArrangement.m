/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A folder arranged by size stays arranged by size when it is read again. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNIconsView.h"
#import "FSNode.h"

static NSArray *
shownNames(FSNIconsView *view)
{
  NSMutableArray *names = [NSMutableArray array];
  NSArray *reps = [view reps];
  NSUInteger i;

  for (i = 0; i < [reps count]; i++)
    {
      [names addObject: [[[reps objectAtIndex: i] node] name]];
    }
  return names;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"fsnreloadarrange-%d", getpid()]];
  /* By name a, b, c; by size b, a, c. */
  NSArray *bySize = [NSArray arrayWithObjects: @"b", @"a", @"c", nil];
  NSScrollView *scroll;
  FSNIconsView *view;
  NSArray *arranged;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  [[@"" stringByPaddingToLength: 20000 withString: @"x" startingAtIndex: 0]
    writeToFile: [root stringByAppendingPathComponent: @"a"] atomically: NO];
  [@"" writeToFile: [root stringByAppendingPathComponent: @"b"] atomically: NO];
  [[@"" stringByPaddingToLength: 90000 withString: @"x" startingAtIndex: 0]
    writeToFile: [root stringByAppendingPathComponent: @"c"] atomically: NO];

  /* -init (not -initWithFrame:) assigns the fsnodeRep ivar. */
  view = [[FSNIconsView alloc] init];
  scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
  [scroll setDocumentView: view];
  [view showContentsOfNode: [FSNode nodeWithPath: root]];
  [view setArrangement: FSNIconsArrangeSize];
  arranged = shownNames(view);
  PASS_EQUAL(arranged, bySize, "arranged by size, the smallest file comes first");

  [view reloadContents];
  PASS_EQUAL(shownNames(view), arranged, "a reload keeps the arrangement");

  [view release];
  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
