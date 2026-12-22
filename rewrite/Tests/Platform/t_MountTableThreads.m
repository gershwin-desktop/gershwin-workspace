/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The live mount table is read from several threads at once (S-PLAT-601,
 * S-PLAT-604, S-PLAT-612): the watcher of every volume list runs on a
 * thread of its own, and the main thread reads the table too.  Each read
 * must see the table whole; a read that shared its parse buffer with
 * another thread lost or garbled entries, and the desktop then warned
 * that a disk still mounted had been removed. */

#import "GWVolumes.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static const NSUInteger Threads = 4;
static const NSUInteger Reads = 400;

static NSArray *Reference;
static NSUInteger Mismatches;
static NSUInteger Finished;
static NSString *FirstBad;

static NSArray *Describe(NSArray *entries)
{
  NSMutableArray *lines = [NSMutableArray array];

  for (GWMountEntry *entry in entries) {
    [lines addObject:[NSString stringWithFormat:@"%@ %@ %@ %@", [entry device], [entry mountPoint],
                                                [entry fileSystemType], [entry options]]];
  }
  return lines;
}

@interface Reader : NSObject
- (void)read:(id)unused;
@end

@implementation Reader
- (void)read:(id)unused
{
  NSUInteger i, bad = 0;
  NSString *first = nil;

  for (i = 0; i < Reads; i++) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSArray *lines = Describe([GWMountEntry currentEntries]);

    if (![lines isEqual:Reference]) {
      bad++;
      if (first == nil) {
        first = [[lines description] retain];
      }
    }
    [pool release];
  }
  @synchronized([Reader class]) {
    Mismatches += bad;
    Finished++;
    if (FirstBad == nil) {
      FirstBad = first;
    }
    else {
      [first release];
    }
  }
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-601 the live table reads whole from several threads at once")
  Reader *reader = [[Reader new] autorelease];
  NSDate *until;
  NSUInteger i;
  BOOL done = NO;

  Reference = [Describe([GWMountEntry currentEntries]) retain];
  if ([Reference count] == 0) {
    SKIP("no live mount table on this system")
  }
  for (i = 0; i < Threads; i++) {
    [NSThread detachNewThreadSelector:@selector(read:) toTarget:reader withObject:nil];
  }
  until = [NSDate dateWithTimeIntervalSinceNow:120.0];
  while (!done && [until timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.1];
    @synchronized([Reader class]) {
      done = Finished == Threads;
    }
  }
  PASS(done, "every reader finished");
  /* Another program may mount something meanwhile; then nothing can be
   * said. */
  if (![Describe([GWMountEntry currentEntries]) isEqual:Reference]) {
    SKIP("the mount table changed during the test")
  }
  PASS(Mismatches == 0, "every read of %lu on %lu threads saw the table as it is (%lu did not: %s)",
       (unsigned long)Reads, (unsigned long)Threads, (unsigned long)Mismatches,
       [[FirstBad description] UTF8String]);
  END_SET("S-PLAT-601 the live table reads whole from several threads at once")

  [pool release];
  return 0;
}
