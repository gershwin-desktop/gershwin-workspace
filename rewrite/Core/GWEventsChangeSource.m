/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWEventsChangeSource.h"
#import "../CoreServices/GWEventStream.h"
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

/* One watch: the stream, or the timer source's token when the stream could
 * not start, and the remote looks' token on a volume that can stall. */
@interface GWEventsWatch : NSObject
@property (nonatomic) FSEventStreamRef stream;
@property (nonatomic, copy) GWChangeHandler handler;
@property (nonatomic, strong) id fallbackToken;
@property (nonatomic, strong) id remoteToken;
@end

@implementation GWEventsWatch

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
  _handler = nil;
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
   * stream names a folder, not an entry, so the model compares listings
   * (S-CORE-040). */
  NSSet *names = nil;
  if (!(all & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagKernelDropped)) &&
      (all & kFSEventStreamEventFlagRootChanged)) {
    names = [NSSet set];
  }
  GWChangeHandler handler = watch.handler;
  if (handler != nil) {
    handler(names);
  }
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
  if ([GWStallGuard mayStallAtPath:path]) {
    watch.remoteToken = [_remote watchPath:path handler:handler];
  }
  /* The stream's context holds no reference: the token's owner decides how
   * long the watch lives, and unwatch: ends the stream before it goes. */
  FSEventStreamContext context = { 0, (__bridge void *)watch, NULL, NULL, NULL };
  FSEventStreamRef stream = FSEventStreamCreate(
      GW_ALLOCATOR_DEFAULT, GWEventsCallback, &context, GW_CF_ARRAY(@[ path ]),
      kFSEventStreamEventIdSinceNow,
      _latency, kFSEventStreamCreateFlagNoDefer | kFSEventStreamCreateFlagWatchRoot);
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
