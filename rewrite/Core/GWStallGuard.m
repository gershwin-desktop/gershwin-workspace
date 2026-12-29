/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWStallGuard.h"

NSString *const GWStallGuardVolumeDidRecoverNotification = @"GWStallGuardVolumeDidRecover";

/* One call that runs on a thread of its own. */
@interface GWStallJob : NSObject
@property (nonatomic, copy) id (^work)(void);
@property (nonatomic, copy) void (^late)(id result);
@property (nonatomic, copy) NSString *volume;
@property (nonatomic, strong) NSCondition *condition;
@property (nonatomic, strong) id result;
@property (nonatomic) BOOL done;
/* The caller stopped waiting; the volume counts as stalled until then. */
@property (nonatomic) BOOL abandoned;
@end

@implementation GWStallJob
@end

static NSLock *GuardLock;
/* Mount point -> the number of abandoned calls on it still out.  Counted,
 * not a set, so two calls that both gave up do not clear each other. */
static NSCountedSet *Stalled;
static GWStallVolumeResolver Resolver;
static NSTimeInterval Patience = 0.25;

@implementation GWStallGuard

+ (void)initialize
{
  if (self == [GWStallGuard class]) {
    GuardLock = [NSLock new];
    Stalled = [NSCountedSet new];
  }
}

+ (void)setVolumeResolver:(GWStallVolumeResolver)resolver
{
  [GuardLock lock];
  Resolver = [resolver copy];
  [GuardLock unlock];
}

+ (NSTimeInterval)patience
{
  return Patience;
}

+ (void)setPatience:(NSTimeInterval)patience
{
  Patience = patience;
}

+ (NSString *)volumeOfPath:(NSString *)path
{
  [GuardLock lock];
  GWStallVolumeResolver resolver = Resolver;
  [GuardLock unlock];
  return (resolver != nil && [path length] > 0) ? resolver(path) : nil;
}

+ (NSString *)stallVolumeOfPath:(NSString *)path
{
  return [self volumeOfPath:path];
}

+ (BOOL)mayStallAtPath:(NSString *)path
{
  return [self volumeOfPath:path] != nil;
}

+ (BOOL)volumeIsStalled:(NSString *)volume
{
  [GuardLock lock];
  BOOL stalled = [Stalled countForObject:volume] > 0;
  [GuardLock unlock];
  return stalled;
}

+ (BOOL)isStalledAtPath:(NSString *)path
{
  NSString *volume = [self volumeOfPath:path];
  return volume != nil && [self volumeIsStalled:volume];
}

+ (BOOL)performWork:(id (^)(void))work
            forPath:(NSString *)path
             result:(id *)result
               late:(void (^)(id result))late
{
  NSString *volume = [self volumeOfPath:path];
  if (volume == nil) {
    id value = work();
    if (result != NULL) {
      *result = value;
    }
    return YES;
  }
  /* A second call would only block a second thread on the same server. */
  if ([self volumeIsStalled:volume]) {
    return NO;
  }
  GWStallJob *job = [GWStallJob new];
  job.work = work;
  job.late = late;
  job.volume = volume;
  job.condition = [NSCondition new];
  [NSThread detachNewThreadSelector:@selector(runJob:) toTarget:self withObject:job];

  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:Patience];
  [job.condition lock];
  while (!job.done && [job.condition waitUntilDate:deadline]) {
  }
  if (job.done) {
    [job.condition unlock];
    if (result != NULL) {
      *result = job.result;
    }
    return YES;
  }
  /* Marked under the job's lock, so the job, which reads the mark under
   * that lock once it is done, cannot clear the volume before it is set. */
  job.abandoned = YES;
  [GuardLock lock];
  [Stalled addObject:volume];
  [GuardLock unlock];
  [job.condition unlock];
  return NO;
}

+ (void)runJob:(GWStallJob *)job
{
  @autoreleasepool {
    id value = nil;
    @try {
      value = job.work();
    }
    @catch (NSException *exception) {
      value = nil;
    }
    [job.condition lock];
    job.result = value;
    job.done = YES;
    BOOL abandoned = job.abandoned;
    [job.condition signal];
    [job.condition unlock];
    if (abandoned) {
      [GuardLock lock];
      [Stalled removeObject:job.volume];
      [GuardLock unlock];
      [self performSelectorOnMainThread:@selector(jobCameBack:) withObject:job waitUntilDone:NO];
    }
  }
}

+ (void)jobCameBack:(GWStallJob *)job
{
  if (job.late != nil) {
    job.late(job.result);
  }
  if (![self volumeIsStalled:job.volume]) {
    [[NSNotificationCenter defaultCenter]
        postNotificationName:GWStallGuardVolumeDidRecoverNotification
                      object:job.volume];
  }
}

@end

BOOL GWGuardedFileExists(NSString *path, BOOL *isDirectory, BOOL *known)
{
  id answer = nil;
  BOOL answered = [GWStallGuard
      performWork:^id {
        BOOL folder = NO;
        BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder];
        return @[ @(exists), @(folder) ];
      }
          forPath:path
           result:&answer
             late:nil];
  if (known != NULL) {
    *known = answered;
  }
  if (!answered) {
    return NO;
  }
  if (isDirectory != NULL) {
    *isDirectory = [[answer objectAtIndex:1] boolValue];
  }
  return [[answer objectAtIndex:0] boolValue];
}
