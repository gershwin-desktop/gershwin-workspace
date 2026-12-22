/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The format of a disk (S-INSP-103) comes from the file system type in the
 * mount table, which Info windows and the summary reader read on threads
 * of their own while the volume watchers read it too.  Each read keeps its
 * own buffer, so reads on several threads at once all find the type. */

#import "CoreTestSupport.h"
#import "GWItemInfo.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* What -readVolume formats (white box). */
@interface GWItemInfo (MountTable)
- (NSString *)fileSystemType;
@end

static const NSUInteger Threads = 4;
static const NSUInteger Reads = 300;

static NSString *Reference;
static NSUInteger Mismatches;
static NSUInteger Finished;

@interface FormatReader : NSObject
- (void)read:(id)unused;
@end

@implementation FormatReader
- (void)read:(id)unused
{
  NSUInteger i, bad = 0;

  for (i = 0; i < Reads; i++) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    NSString *format = [[GWItemInfo infoForPath:@"/proc"] fileSystemType];

    if (format != Reference && ![format isEqual:Reference]) {
      bad++;
    }
    [pool release];
  }
  @synchronized([FormatReader class]) {
    Mismatches += bad;
    Finished++;
  }
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-INSP-103 the type of a disk reads alike on several threads at once")
  FormatReader *reader = [[FormatReader new] autorelease];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:120.0];
  NSUInteger i;
  BOOL done = NO;

  Reference = [[[GWItemInfo infoForPath:@"/proc"] fileSystemType] copy];
  if (Reference == nil) {
    SKIP("no mount table lists /proc here")
  }
  for (i = 0; i < Threads; i++) {
    [NSThread detachNewThreadSelector:@selector(read:) toTarget:reader withObject:nil];
  }
  while (!done && [until timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.1];
    @synchronized([FormatReader class]) {
      done = Finished == Threads;
    }
  }
  PASS(done, "every reader finished");
  PASS(Mismatches == 0, "every read found the type %s (%lu did not)", [Reference UTF8String],
       (unsigned long)Mismatches);
  END_SET("S-INSP-103 the type of a disk reads alike on several threads at once")

  [pool release];
  return 0;
}
