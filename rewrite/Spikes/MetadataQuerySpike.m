/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* T-025 spike: does GNUstep base's NSMetadataQuery gather, update and sort
 * as the 10.4-10.6 reference describes (Search.md S-SRCH-600)?  It runs a
 * name query over a fresh folder with three files, waits up to five
 * seconds for the documented notifications and prints what it saw.  No
 * display needed. */

#import <Foundation/Foundation.h>

@interface SpikeObserver : NSObject
@property (nonatomic) NSUInteger started, progress, finished, updated;
@end

@implementation SpikeObserver
- (void)note:(NSNotification *)note
{
  NSString *name = [note name];
  if ([name isEqual:NSMetadataQueryDidStartGatheringNotification]) {
    _started++;
  }
  else if ([name isEqual:NSMetadataQueryGatheringProgressNotification]) {
    _progress++;
  }
  else if ([name isEqual:NSMetadataQueryDidFinishGatheringNotification]) {
    _finished++;
  }
  else if ([name isEqual:NSMetadataQueryDidUpdateNotification]) {
    _updated++;
  }
}
@end

static void Report(NSString *what, BOOL ok)
{
  printf("%-58s %s\n", [what UTF8String], ok ? "yes" : "NO");
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"mdq-spike-%d", getpid()]];
    [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    for (NSString *name in @[ @"alpha.txt", @"alphabet.txt", @"beta.txt" ]) {
      [@"x" writeToFile:[root stringByAppendingPathComponent:name]
             atomically:NO
               encoding:NSUTF8StringEncoding
                  error:NULL];
    }

    NSMetadataQuery *query = [[NSMetadataQuery alloc] init];
    Report(@"class exists and allocates", query != nil);
    SpikeObserver *observer = [[SpikeObserver alloc] init];
    for (NSString *name in @[
           NSMetadataQueryDidStartGatheringNotification,
           NSMetadataQueryGatheringProgressNotification,
           NSMetadataQueryDidFinishGatheringNotification, NSMetadataQueryDidUpdateNotification
         ]) {
      [[NSNotificationCenter defaultCenter] addObserver:observer
                                               selector:@selector(note:)
                                                   name:name
                                                 object:query];
    }
    NSPredicate *predicate = nil;
    @try {
      predicate =
          [NSPredicate predicateWithFormat:@"%K LIKE[c] %@", NSMetadataItemFSNameKey, @"*alp*"];
    }
    @catch (NSException *e) {
      printf("predicate raised: %s\n", [[e reason] UTF8String]);
    }
    Report(@"metadata predicate parses", predicate != nil);
    BOOL started = NO;
    @try {
      [query setPredicate:predicate];
      [query setSearchScopes:@[ root ]];
      [query setSortDescriptors:@[ [[NSSortDescriptor alloc] initWithKey:NSMetadataItemFSNameKey
                                                               ascending:YES] ]];
      started = [query startQuery];
    }
    @catch (NSException *e) {
      printf("startQuery raised: %s\n", [[e reason] UTF8String]);
    }
    Report(@"startQuery answers YES", started);
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:5.0];
    while ([deadline timeIntervalSinceNow] > 0 && observer.finished == 0) {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    Report(@"isStarted after startQuery", [query isStarted]);
    Report(@"DidStartGathering posted", observer.started > 0);
    Report(@"GatheringProgress posted", observer.progress > 0);
    Report(@"DidFinishGathering posted within 5 s", observer.finished > 0);
    NSUInteger count = 0;
    @try {
      count = [query resultCount];
    }
    @catch (NSException *e) {
      printf("resultCount raised: %s\n", [[e reason] UTF8String]);
    }
    Report(@"two results gathered (alpha, alphabet)", count == 2);
    id first = nil;
    @try {
      first = count > 0 ? [query resultAtIndex:0] : nil;
    }
    @catch (NSException *e) {
      printf("resultAtIndex raised: %s\n", [[e reason] UTF8String]);
    }
    Report(@"results sorted by the sort descriptor",
           [[first valueForAttribute:NSMetadataItemFSNameKey] isEqual:@"alpha.txt"]);

    /* Live update: a new match must arrive as DidUpdate. */
    [@"x" writeToFile:[root stringByAppendingPathComponent:@"alpine.txt"]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
    deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while ([deadline timeIntervalSinceNow] > 0 && observer.updated == 0) {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    Report(@"DidUpdate posted for a new match within 3 s", observer.updated > 0);
    @try {
      [query stopQuery];
    }
    @catch (NSException *e) {
      printf("stopQuery raised: %s\n", [[e reason] UTF8String]);
    }
    Report(@"isStopped after stopQuery", [query isStopped]);
    printf("counts: start %lu progress %lu finish %lu update %lu results %lu\n",
           (unsigned long)observer.started, (unsigned long)observer.progress,
           (unsigned long)observer.finished, (unsigned long)observer.updated, (unsigned long)count);
    [fm removeItemAtPath:root error:NULL];
  }
  return 0;
}
