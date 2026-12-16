/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPollingChangeSource.h"

#include <sys/stat.h>

/* A folder's own times move when an entry is added, removed or renamed,
 * but not when an entry's metadata alone changes.  Every few looks the
 * watch asks for a comparison anyway, so a label written by another tool
 * still shows up within seconds (S-CORE-036). */
static const NSUInteger GWForcedLookEvery = 4;

@interface GWPollWatch : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) GWChangeHandler handler;
@property (nonatomic, strong) NSTimer *timer;
@end

@implementation GWPollWatch {
  struct timespec _modified, _changed;
  BOOL _readable;
  NSUInteger _looks;
}

- (void)remember
{
  struct stat st;
  _readable = stat([_path fileSystemRepresentation], &st) == 0;
  if (_readable) {
#if defined(__linux__)
    _modified = st.st_mtim;
    _changed = st.st_ctim;
#else
    _modified = st.st_mtimespec;
    _changed = st.st_ctimespec;
#endif
  }
}

- (void)look:(NSTimer *)timer
{
  struct timespec modified = _modified, changed = _changed;
  BOOL wasReadable = _readable;
  [self remember];
  BOOL moved = modified.tv_sec != _modified.tv_sec || modified.tv_nsec != _modified.tv_nsec ||
               changed.tv_sec != _changed.tv_sec || changed.tv_nsec != _changed.tv_nsec;
  /* An unreadable folder is reported once; the model decides it is gone. */
  BOOL vanished = wasReadable && !_readable;
  if (moved || vanished || ++_looks % GWForcedLookEvery == 0) {
    self.handler(nil);
  }
}

@end

@implementation GWPollingChangeSource

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _interval = 1.0;
  }
  return self;
}

- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler
{
  GWPollWatch *watch = [[GWPollWatch alloc] init];
  watch.path = path;
  watch.handler = handler;
  [watch remember];
  watch.timer = [NSTimer scheduledTimerWithTimeInterval:_interval
                                                 target:watch
                                               selector:@selector(look:)
                                               userInfo:nil
                                                repeats:YES];
  return watch;
}

- (void)unwatch:(id)token
{
  GWPollWatch *watch = token;
  [watch.timer invalidate];
  watch.timer = nil;
  watch.handler = nil;
}

@end
