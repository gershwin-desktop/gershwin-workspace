/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An icon view of thousands of files selects, reloads and takes in changes
 * without looking for every item among all the icons one at a time. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNIconsView.h"
#import "FSNode.h"

/* Looking every item up among all the icons took, for 12000 files, about
 * 1 s to select half of them, 3 s to take in a report of 6000 files and 1 s
 * to drop 6000; a lookup table makes these a few hundredths of a second plus
 * the sorting and tiling that follow a change. */
static const NSUInteger Count = 12000;
static const NSUInteger Half = 6000;
static const NSTimeInterval SelectBudget = 0.25;
static const NSTimeInterval ChangeBudget = 1.0;

static NSString *
nameAt(NSUInteger i)
{
  return [NSString stringWithFormat: @"f%05lu", (unsigned long)i];
}

static NSTimeInterval
since(NSDate *start)
{
  return [[NSDate date] timeIntervalSinceDate: start];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"fsniconsscale-%d", getpid()]];
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  NSMutableArray *nodes = [NSMutableArray array];
  NSMutableArray *gone = [NSMutableArray array];
  NSScrollView *scroll;
  FSNIconsView *view;
  FSNode *dir;
  NSDate *start;
  NSTimeInterval took;
  NSUInteger i;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  for (i = 0; i < Count; i++)
    {
      NSString *path = [root stringByAppendingPathComponent: nameAt(i)];

      [@"" writeToFile: path atomically: NO];
      if (i % 2 == 0)
        {
          [names addObject: nameAt(i)];
          [paths addObject: path];
          [nodes addObject: [FSNode nodeWithPath: path]];
        }
    }
  dir = [FSNode nodeWithPath: root];

  /* -init (not -initWithFrame:) assigns the fsnodeRep ivar. */
  view = [[FSNIconsView alloc] init];
  scroll = [[[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)] autorelease];
  [scroll setDocumentView: view];
  [view showContentsOfNode: dir];
  PASS([[view reps] count] == Count, "the view shows every file");

  start = [NSDate date];
  [view selectRepsOfPaths: paths];
  took = since(start);
  PASS([[view selectedReps] count] == Half, "selecting by path selects every path named");
  PASS(took < SelectBudget, "selecting %lu of %lu icons by path takes %.3f s",
       (unsigned long)Half, (unsigned long)Count, took);

  [view unselectOtherReps: nil];
  start = [NSDate date];
  [view selectRepsOfSubnodes: nodes];
  took = since(start);
  PASS([[view selectedReps] count] == Half, "selecting by node selects every node named");
  PASS(took < SelectBudget, "selecting %lu of %lu icons by node takes %.3f s",
       (unsigned long)Half, (unsigned long)Count, took);

  /* A reload builds every icon anew, which takes its time whatever the
   * selection; only what it keeps is checked. */
  [view reloadContents];
  PASS([[view selectedReps] count] == Half, "a reload keeps the selection");

  /* The watcher reports files it saw created, here all of them already
   * shown: each is matched with its icon, none is added twice. */
  start = [NSDate date];
  [view watchedPathChanged: [NSDictionary dictionaryWithObjectsAndKeys:
                               @"GWFileCreatedInWatchedDirectory", @"event",
                               names, @"files", [dir path], @"path", nil]];
  took = since(start);
  PASS([[view reps] count] == Count, "files reported again are not shown twice");
  PASS(took < ChangeBudget, "taking in %lu reported files takes %.3f s",
       (unsigned long)Half, took);

  for (i = 0; i < Half; i++)
    {
      [fm removeFileAtPath: [paths objectAtIndex: i] handler: nil];
      [gone addObject: [names objectAtIndex: i]];
    }
  start = [NSDate date];
  [view watchedPathChanged: [NSDictionary dictionaryWithObjectsAndKeys:
                               @"GWFileDeletedInWatchedDirectory", @"event",
                               gone, @"files", [dir path], @"path", nil]];
  took = since(start);
  PASS([[view reps] count] == Count - Half, "every deleted file's icon goes");
  PASS([[view selectedReps] count] == 0, "no deleted icon stays selected");
  PASS(took < ChangeBudget / 2, "dropping %lu deleted files takes %.3f s",
       (unsigned long)Half, took);

  [view release];
  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
