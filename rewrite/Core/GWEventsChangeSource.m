/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWEventsChangeSource.h"
#import "../CoreServices/GWEventStream.h"
#import "GWAskWithin.h"
#import "GWPollingChangeSource.h"
#import "GWStallGuard.h"

/* On a volume that can stop answering, which is a network share or a FUSE
 * program: the system reports the changes made through this machine, not
 * those the server or another client makes, so the folder is also looked
 * at on a thread of its own.  Seconds between looks, and every how many
 * looks the folder is listed again even though its times did not move
 * (an entry changed in place), which costs a listing over the network. */
static const NSTimeInterval GWRemoteLookInterval = 2.0;
static const NSUInteger GWRemoteForcedLookEvery = 15;

/* A burst is over once the folder has been quiet this long.  Another
 * program writing many files changes the folder far more often; a pause
 * this short is what ends a burst, not what interrupts one. */
static const NSTimeInterval GWQuietPeriod = 0.05;

/* One watch: the stream, or the timer source's token when the stream could
 * not start, and the remote looks' token on a volume that can stall.  The
 * stream hands over every change as it comes; the watch collects a burst
 * and reports it when the folder has been quiet for GWQuietPeriod, or
 * latency after the first change it holds, whichever is sooner: the end of
 * a burst shows at once, and a folder that never rests still shows
 * progress (S-CORE-035). */
@interface GWEventsWatch : NSObject
@property (nonatomic) FSEventStreamRef stream;
@property (nonatomic, copy) GWChangeHandler handler;
@property (nonatomic, strong) id fallbackToken;
@property (nonatomic, strong) id remoteToken;
@property (nonatomic) NSTimeInterval latency;
- (void)changed:(NSSet *)names;
@end

@implementation GWEventsWatch {
  NSTimer *_timer;
  BOOL _held;        /* a change waits to be reported */
  NSSet *_heldNames; /* what it names, nil for a full comparison */
  NSTimeInterval _firstHeld, _lastChange;
}

- (void)dealloc
{
  [self close];
}

- (void)close
{
  if (_stream != NULL) {
    FSEventStreamStop(_stream);
    FSEventStreamInvalidate(_stream);
    FSEventStreamRelease(_stream);
    _stream = NULL;
  }
  [_timer invalidate];
  _timer = nil;
  _held = NO;
  _handler = nil;
}

- (void)changed:(NSSet *)names
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  BOOL quiet = !_held && now - _lastChange >= _latency;
  _lastChange = now;
  /* The first change after a quiet time is reported at once. */
  if (quiet) {
    [self report:names];
    return;
  }
  if (!_held) {
    _held = YES;
    _firstHeld = now;
    _heldNames = names;
  }
  /* A report is nil, a comparison, or the folder itself (an empty set),
   * which the model reads anew whole and so covers a comparison too
   * (S-CORE-038), or the names of the entries that changed, which add up
   * and give way to either of the others. */
  else if (names != nil && [names count] == 0) {
    _heldNames = names;
  }
  else if (names == nil) {
    _heldNames = [_heldNames count] > 0 ? nil : _heldNames;
  }
  else if ([_heldNames count] > 0) {
    _heldNames = [_heldNames setByAddingObjectsFromSet:names];
  }
  NSDate *due = [NSDate
      dateWithTimeIntervalSinceReferenceDate:MIN(now + GWQuietPeriod, _firstHeld + _latency)];
  if (_timer == nil) {
    _timer = [[NSTimer alloc] initWithFireDate:due
                                      interval:0
                                        target:self
                                      selector:@selector(due:)
                                      userInfo:nil
                                       repeats:NO];
    for (NSString *mode in GWUserModes()) {
      [[NSRunLoop mainRunLoop] addTimer:_timer forMode:mode];
    }
  }
  else {
    [_timer setFireDate:due];
  }
}

- (void)due:(NSTimer *)timer
{
  _timer = nil;
  if (_held) {
    _held = NO;
    [self report:_heldNames];
  }
}

- (void)report:(NSSet *)names
{
  GWChangeHandler handler = _handler;
  if (handler != nil) {
    handler(names);
  }
}

@end

static void GWEventsCallback(ConstFSEventStreamRef stream, void *info, size_t count, void *paths,
                             const FSEventStreamEventFlags flags[],
                             const FSEventStreamEventId ids[])
{
  GWEventsWatch *watch = (__bridge GWEventsWatch *)info;
  FSEventStreamEventFlags all = 0;
  for (size_t i = 0; i < count; i++) {
    all |= flags[i];
  }
  /* Lost events outrank everything: only a full comparison is safe.  The
   * folder itself changing carries no name (S-CORE-038).  Otherwise the
   * stream names the entries that changed where the system tells them
   * (S-CORE-140), or a folder, not an entry, so the model compares
   * listings (S-CORE-040). */
  static const FSEventStreamEventFlags item =
      kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRemoved |
      kFSEventStreamEventFlagItemInodeMetaMod | kFSEventStreamEventFlagItemRenamed |
      kFSEventStreamEventFlagItemModified;
  NSSet *names = nil;
  if (all & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagKernelDropped)) {
    names = nil;
  }
  else if (all & kFSEventStreamEventFlagRootChanged) {
    names = [NSSet set];
  }
  else {
    NSMutableSet *entries = [NSMutableSet set];
    for (size_t i = 0; i < count && entries != nil; i++) {
      const char *path = ((const char **)paths)[i];
      const char *slash = strrchr(path, '/');
      NSString *name = (flags[i] & item) && slash != NULL && slash[1] != '\0'
                           ? [[NSFileManager defaultManager]
                                 stringWithFileSystemRepresentation:slash + 1
                                                             length:strlen(slash + 1)]
                           : nil;
      if (name == nil) {
        /* An event that names no entry: only a comparison tells. */
        entries = nil;
        break;
      }
      [entries addObject:name];
    }
    names = [entries count] > 0 ? entries : nil;
  }
  [watch changed:names];
}

@implementation GWEventsChangeSource {
  GWPollingChangeSource *_fallback;
  GWPollingChangeSource *_remote;
}

+ (BOOL)isAvailable
{
  return GWEventStreamHasNativeBackend() != 0;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _latency = 0.2;
    _fallback = [[GWPollingChangeSource alloc] init];
    _remote = [[GWPollingChangeSource alloc] init];
    _remote.interval = GWRemoteLookInterval;
    _remote.forcedLookEvery = GWRemoteForcedLookEvery;
    _remote.detached = YES;
  }
  return self;
}

- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler
{
  GWEventsWatch *watch = [[GWEventsWatch alloc] init];
  watch.handler = handler;
  watch.latency = _latency;
  if ([GWStallGuard mayStallAtPath:path]) {
    watch.remoteToken = [_remote watchPath:path handler:handler];
  }
  /* The stream's context holds no reference: the token's owner decides how
   * long the watch lives, and unwatch: ends the stream before it goes.  It
   * gathers what the system reports over a fraction of the quiet period,
   * so a burst wakes the main thread a few times, not once per file. */
  FSEventStreamContext context = { 0, (__bridge void *)watch, NULL, NULL, NULL };
  FSEventStreamRef stream =
      FSEventStreamCreate(GW_ALLOCATOR_DEFAULT, GWEventsCallback, &context, GW_CF_ARRAY(@[ path ]),
                          kFSEventStreamEventIdSinceNow, GWQuietPeriod / 2,
                          kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot |
                              kFSEventStreamCreateFlagFileEvents);
  if (stream != NULL) {
    GWEventStreamSetRecursive(stream, 0);
    FSEventStreamScheduleWithRunLoop(stream, GW_CF_RUNLOOP([NSRunLoop mainRunLoop]),
                                     GW_RUNLOOP_DEFAULT_MODE);
    if (FSEventStreamStart(stream)) {
      watch.stream = stream;
      return watch;
    }
    FSEventStreamInvalidate(stream);
    FSEventStreamRelease(stream);
  }
  /* Where the remote looks already run, a second timer adds nothing. */
  if (watch.remoteToken == nil) {
    watch.fallbackToken = [_fallback watchPath:path handler:handler];
  }
  return watch;
}

- (void)unwatch:(id)token
{
  GWEventsWatch *watch = token;
  if (watch.fallbackToken != nil) {
    [_fallback unwatch:watch.fallbackToken];
    watch.fallbackToken = nil;
  }
  if (watch.remoteToken != nil) {
    [_remote unwatch:watch.remoteToken];
    watch.remoteToken = nil;
  }
  [watch close];
}

@end
