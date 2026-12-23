/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPollingChangeSource.h"
#import "GWAskWithin.h"
#import "GWStallGuard.h"

#include <sys/stat.h>

/* What one look sees of the folder. */
typedef struct {
  struct timespec modified, changed;
  BOOL readable;
} GWPollStamp;

static GWPollStamp LookAt(NSString *path)
{
  GWPollStamp stamp;
  struct stat st;
  memset(&stamp, 0, sizeof(stamp));
  stamp.readable = stat([path fileSystemRepresentation], &st) == 0;
  if (stamp.readable) {
#if defined(__linux__)
    stamp.modified = st.st_mtim;
    stamp.changed = st.st_ctim;
#else
    stamp.modified = st.st_mtimespec;
    stamp.changed = st.st_ctimespec;
#endif
  }
  return stamp;
}

@interface GWPollWatch : NSObject
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) GWChangeHandler handler;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic) NSUInteger forcedLookEvery;
@property (nonatomic) BOOL detached;
@end

@implementation GWPollWatch {
  GWPollStamp _stamp;
  BOOL _known;    /* a first look has been taken */
  BOOL _lookOut;  /* a detached look has not come back yet */
  NSUInteger _looks;
}

- (void)remember
{
  _stamp = LookAt(_path);
  _known = YES;
}

/* A folder's own times move when an entry is added, removed or renamed,
 * but not when an entry's metadata alone changes.  Every few looks the
 * watch asks for a comparison anyway, so a label written by another tool
 * still shows up within seconds (S-CORE-036). */
- (void)compareWith:(GWPollStamp)now
{
  GWPollStamp before = _stamp;
  BOOL first = !_known;
  _stamp = now;
  _known = YES;
  if (first || self.handler == nil) {
    return;
  }
  BOOL moved = before.modified.tv_sec != now.modified.tv_sec ||
               before.modified.tv_nsec != now.modified.tv_nsec ||
               before.changed.tv_sec != now.changed.tv_sec ||
               before.changed.tv_nsec != now.changed.tv_nsec;
  /* An unreadable folder is reported once; the model decides it is gone. */
  BOOL vanished = before.readable && !now.readable;
  if (moved || vanished || ++_looks % MAX(_forcedLookEvery, 1) == 0) {
    self.handler(nil);
  }
}

- (void)look:(NSTimer *)timer
{
  if (!_detached) {
    [self compareWith:LookAt(_path)];
    return;
  }
  /* A volume that does not answer holds one thread, not one per look. */
  if (_lookOut || [GWStallGuard isStalledAtPath:_path]) {
    return;
  }
  _lookOut = YES;
  NSString *path = _path;
  __block GWPollStamp seen;
  GWDetach(
      ^{
        seen = LookAt(path);
      },
      ^{
        self->_lookOut = NO;
        [self compareWith:seen];
      });
}

@end

@implementation GWPollingChangeSource

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _interval = 1.0;
    _forcedLookEvery = 4;
  }
  return self;
}

- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler
{
  GWPollWatch *watch = [[GWPollWatch alloc] init];
  watch.path = path;
  watch.handler = handler;
  watch.forcedLookEvery = _forcedLookEvery;
  watch.detached = _detached;
  /* A detached watch takes its first look on its thread, at once. */
  if (_detached) {
    [watch look:nil];
  }
  else {
    [watch remember];
  }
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
