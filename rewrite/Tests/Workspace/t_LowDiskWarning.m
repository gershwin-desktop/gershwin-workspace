/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The warning about a nearly full startup disk (S-DESK-049): when it
 * comes and its wording. */

#include "GWLowDiskWarning.m"
#import "Testing.h"

/* What the disk reads, one entry per reading, and where it was read. */
static NSMutableArray *Readings;
static BOOL ReadOnMain;
static NSUInteger Reads;

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-049 low disk space")
  unsigned long long size = 254ULL * 1024 * 1024 * 1024;
  unsigned long long free = 5881ULL * 1024 * 1024 + 1000;
  PASS_EQUAL(GWLowDiskText(size, free),
             @"The startup disk has less than 3% free space.\n\nOnly 2.3% (5881 MB) available.",
             "the text names the share and the megabytes left");
  PASS(GWLowDiskText(size, size / 10) == nil, "a disk with room left gets no warning");
  PASS(GWLowDiskText(0, 0) == nil, "nor does a disk that reports no size");

  END_SET("S-DESK-049 low disk space")

  START_SET("Q-B-0121 live and install media are not watched")
  PASS(GWStartupDiskIsWatched(@"ext4", NO), "a writable disk is watched");
  PASS(!GWStartupDiskIsWatched(@"ext4", YES), "a read-only one is not");
  PASS(!GWStartupDiskIsWatched(@"overlay", NO),
       "nor a writable overlay, whose lower layers are read-only media");
  END_SET("Q-B-0121 live and install media are not watched")

  START_SET("S-DESK-049 once each time the disk falls below the line")
  GWLowDiskWatch *watch = [[GWLowDiskWatch alloc] init];
  PASS([watch noticeForText:nil] == nil, "a disk with room gets nothing");
  PASS_EQUAL([watch noticeForText:@"low"], @"low", "falling below the line warns");
  PASS([watch noticeForText:@"lower"] == nil, "staying below it does not warn again");
  PASS([watch noticeForText:nil] == nil, "room again gets nothing");
  PASS_EQUAL([watch noticeForText:@"low again"], @"low again",
             "falling below the line once more warns once more");
  [watch release];
  END_SET("S-DESK-049 once each time the disk falls below the line")

  START_SET("S-DESK-049 the disk is read again while the session lasts")
  GWLowDiskWatch *watch = [[GWLowDiskWatch alloc] init];
  NSMutableArray *shown = [NSMutableArray array];
  Readings = [NSMutableArray arrayWithObjects:@"", @"low 1", @"low 2", @"", @"low 3", nil];
  watch.reader = ^NSString *(void) {
    NSString *text = nil;
    @synchronized(Readings) {
      if ([Readings count] > 0) {
        text = [[[Readings objectAtIndex:0] retain] autorelease];
        [Readings removeObjectAtIndex:0];
      }
      Reads++;
      ReadOnMain = ReadOnMain || [NSThread isMainThread];
    }
    return [text length] > 0 ? text : nil;
  };
  [watch startEvery:0.2
            showing:^(NSString *text) {
              [shown addObject:text];
            }];
  RunFor(1.6);
  [watch stop];
  PASS(Reads >= 5, "the disk is read at launch and again on every interval (%lu reads)",
       (unsigned long)Reads);
  PASS(!ReadOnMain, "never on the main thread, which a slow disk would stall");
  PASS_EQUAL(shown, (@[ @"low 1", @"low 3" ]),
             "a disk that fills up during the session warns, once per fall below the line");
  [watch release];
  END_SET("S-DESK-049 the disk is read again while the session lasts")

  [pool release];
  return 0;
}
