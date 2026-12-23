/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * Files waiting for an application that runs but cannot take them yet;
 * see GWOpenFileQueue.h.
 */
#import "GWOpenFileQueue.h"

static const NSTimeInterval GWOpenDefaultRetryInterval = 0.2;
static const NSTimeInterval GWOpenDefaultTimeout = 30.0;
static const NSTimeInterval GWOpenDefaultLaunchGrace = 3.0;

/* GNUstep applications carry an Info-gnustep.plist, which gnustep-make
 * writes for every application it builds; the wrapper bundles of other
 * programs carry only an Info.plist. */
BOOL GWOpenFileQueueApplicationWillConnect(NSString *appPath)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL isDir = NO;

  if ([appPath length] == 0 || [fm fileExistsAtPath:appPath isDirectory:&isDir] == NO ||
      isDir == NO) {
    return NO;
  }
  return
      [fm fileExistsAtPath:[appPath
                               stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]] ||
      [fm fileExistsAtPath:[appPath stringByAppendingPathComponent:@"Info-gnustep.plist"]];
}

NSString *GWOpenFileQueueReasonDescription(GWOpenGiveUpReason reason)
{
  switch (reason) {
    case GWOpenGiveUpExited:
      return @"the application quit before it could take them";
    case GWOpenGiveUpTimedOut:
      return @"the application did not get ready in time";
    case GWOpenGiveUpDeliveryFailed:
      return @"the application could not be reached";
  }
  return @"unknown reason";
}

@interface GWOpenFileQueueEntry : NSObject {
@public
  NSMutableArray *paths;
  NSMutableArray *kinds;
  NSTimeInterval since; /* when the first of these files started to wait */
}
@end

@implementation GWOpenFileQueueEntry
- (id)init
{
  if ((self = [super init])) {
    paths = [NSMutableArray new];
    kinds = [NSMutableArray new];
  }
  return self;
}
- (void)dealloc
{
  [paths release];
  [kinds release];
  [super dealloc];
}
@end

static NSTimeInterval Now(void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

@implementation GWOpenFileQueue

- (instancetype)initWithDelegate:(id<GWOpenFileQueueDelegate>)delegate
{
  if ((self = [super init])) {
    _delegate = delegate;
    _entries = [NSMutableDictionary new];
    _launching = [NSMutableDictionary new];
    _retryInterval = GWOpenDefaultRetryInterval;
    _timeout = GWOpenDefaultTimeout;
    _launchGrace = GWOpenDefaultLaunchGrace;
    _modes = [[NSArray alloc] initWithObjects:NSDefaultRunLoopMode, nil];
  }
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_timer release];
  [_entries release];
  [_launching release];
  [_modes release];
  [super dealloc];
}

- (void)setRunLoopModes:(NSArray *)modes
{
  if ([modes count] > 0) {
    [_modes release];
    _modes = [modes copy];
  }
}

- (void)setRetryInterval:(NSTimeInterval)interval
{
  _retryInterval = interval;
}

- (void)setTimeout:(NSTimeInterval)timeout
{
  _timeout = timeout;
}

- (void)setLaunchGrace:(NSTimeInterval)grace
{
  _launchGrace = grace;
}

- (void)_stopTimer
{
  [_timer invalidate];
  [_timer release];
  _timer = nil;
}

- (void)_timerFired:(NSTimer *)timer
{
  [self pump];
}

/* The timer runs while files wait; it retains the queue, which -invalidate
 * or an empty queue releases. */
- (void)_updateTimer
{
  if ([_entries count] == 0) {
    [self _stopTimer];
  }
  else if (_timer == nil) {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    NSUInteger i;

    _timer = [[NSTimer timerWithTimeInterval:_retryInterval
                                      target:self
                                    selector:@selector(_timerFired:)
                                    userInfo:nil
                                     repeats:YES] retain];
    for (i = 0; i < [_modes count]; i++) {
      [loop addTimer:_timer forMode:[_modes objectAtIndex:i]];
    }
  }
}

/* A launch counts as unfinished only for the timeout, so that one whose
 * report never came does not hold back the files for good. */
- (BOOL)_isLaunchingKey:(NSString *)key at:(NSTimeInterval)now
{
  NSDate *date = [_launching objectForKey:key];

  if (date == nil) {
    return NO;
  }
  if (now - [date timeIntervalSinceReferenceDate] > _timeout) {
    [_launching removeObjectForKey:key];
    return NO;
  }
  return YES;
}

- (void)noteLaunchForKey:(NSString *)key
{
  if (key != nil) {
    [_launching setObject:[NSDate date] forKey:key];
  }
}

- (void)applicationDidFinishLaunchingForKey:(NSString *)key
{
  if (key == nil || [_launching objectForKey:key] == nil) {
    return;
  }
  [_launching removeObjectForKey:key];
  if ([_entries objectForKey:key] != nil) {
    [self pump];
  }
}

- (void)_giveUpKey:(NSString *)key reason:(GWOpenGiveUpReason)reason
{
  GWOpenFileQueueEntry *entry = [[_entries objectForKey:key] retain];

  [_launching removeObjectForKey:key];
  if (entry == nil) {
    return;
  }
  [_entries removeObjectForKey:key];
  [self _updateTimer];
  if ([entry->paths count] > 0) {
    [_delegate openFileQueue:self
            didGiveUpOnPaths:[NSArray arrayWithArray:entry->paths]
                      forKey:key
                      reason:reason];
  }
  [entry release];
}

- (void)applicationTerminatedForKey:(NSString *)key
{
  if (key != nil) {
    [self _giveUpKey:key reason:GWOpenGiveUpExited];
  }
}

- (BOOL)mustQueueForKey:(NSString *)key
{
  if (key == nil) {
    return NO;
  }
  return [_entries objectForKey:key] != nil || [self _isLaunchingKey:key at:Now()];
}

- (void)enqueuePath:(NSString *)path kind:(GWOpenRequestKind)kind forKey:(NSString *)key
{
  GWOpenFileQueueEntry *entry;

  if (path == nil || key == nil) {
    return;
  }
  entry = [_entries objectForKey:key];
  if (entry == nil) {
    entry = [GWOpenFileQueueEntry new];
    entry->since = Now();
    [_entries setObject:entry forKey:key];
    [entry release];
  }
  [entry->paths addObject:path];
  [entry->kinds addObject:[NSNumber numberWithInt:(int)kind]];
  [self _updateTimer];
  [_delegate openFileQueue:self didQueuePath:path forKey:key];
}

- (NSArray *)pendingPathsForKey:(NSString *)key
{
  GWOpenFileQueueEntry *entry = key ? [_entries objectForKey:key] : nil;

  return entry ? [NSArray arrayWithArray:entry->paths] : [NSArray array];
}

- (BOOL)isIdle
{
  return [_entries count] == 0 && _timer == nil;
}

/* Hands out the files of one application in order.  Each delivery is a
 * call to the application that runs the run loop, during which the entry
 * can go (the delegate reports the termination); it is looked up again
 * after every file. */
- (void)_deliverKey:(NSString *)key entry:(GWOpenFileQueueEntry *)entry application:(id)app
{
  while ([_entries objectForKey:key] == entry && [entry->paths count] > 0) {
    NSString *path = [[[entry->paths objectAtIndex:0] retain] autorelease];
    GWOpenRequestKind kind = (GWOpenRequestKind)[[entry->kinds objectAtIndex:0] intValue];

    [entry->paths removeObjectAtIndex:0];
    [entry->kinds removeObjectAtIndex:0];
    if ([_delegate openFileQueue:self deliverPath:path kind:kind toApplication:app
                          forKey:key] == NO) {
      if ([_entries objectForKey:key] == entry) {
        [self _giveUpKey:key reason:GWOpenGiveUpDeliveryFailed];
      }
      return;
    }
  }
  if ([_entries objectForKey:key] == entry) {
    [_entries removeObjectForKey:key];
  }
}

- (void)_pumpKey:(NSString *)key at:(NSTimeInterval)now
{
  GWOpenFileQueueEntry *entry = [_entries objectForKey:key];
  id app;

  if (entry == nil) {
    return;
  }
  if ([_delegate openFileQueue:self isProcessAliveForKey:key] == NO) {
    [self _giveUpKey:key reason:GWOpenGiveUpExited];
    return;
  }
  /* The file the application was started with may still be opening, even
   * once its connection is up: wait for the report that the launch
   * finished, or out the grace.  The application is not asked meanwhile;
   * one that is busy starting would let the question wait. */
  if ([self _isLaunchingKey:key at:now] &&
      now - [[_launching objectForKey:key] timeIntervalSinceReferenceDate] < _launchGrace) {
    return;
  }
  app = [_delegate openFileQueue:self applicationForKey:key];
  if (app == nil) {
    if (now - entry->since > _timeout) {
      [self _giveUpKey:key reason:GWOpenGiveUpTimedOut];
    }
    return;
  }
  [_launching removeObjectForKey:key];
  [entry retain];
  [self _deliverKey:key entry:entry application:app];
  [entry release];
}

- (void)pump
{
  NSArray *keys;
  NSUInteger i;

  if (_pumping) {
    return;
  }
  _pumping = YES;
  [self retain];
  keys = [_entries allKeys];
  for (i = 0; i < [keys count]; i++) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];

    [self _pumpKey:[keys objectAtIndex:i] at:Now()];
    [pool release];
  }
  _pumping = NO;
  [self _updateTimer];
  [self release];
}

- (void)invalidate
{
  _delegate = nil;
  [_entries removeAllObjects];
  [_launching removeAllObjects];
  [self _stopTimer];
}

@end
