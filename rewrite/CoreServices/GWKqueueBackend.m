/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWEventBackend.h"

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)

#include <errno.h>
#include <fcntl.h>
#include <sys/event.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <unistd.h>

/* kqueue watches an open vnode.  A directory reports that its entries
 * changed (never which), so only directories are watched and a changed
 * file's own content or attributes do not show up; the directory listing
 * the client takes on each event is what finds the rest. */
@interface GWKqueueBackend : NSObject <GWEventBackend>
@end

@implementation GWKqueueBackend {
  int _queue;
  BOOL _recursive;
  BOOL _watchRoot;
  NSArray *_roots;
  NSMutableDictionary *_paths; /* open descriptor -> directory path */
  NSMutableArray *_startupLosses;
}

- (instancetype)initWithPaths:(NSArray *)paths recursive:(BOOL)recursive watchRoot:(BOOL)watchRoot
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _queue = kqueue();
  if (_queue < 0) {
    return nil;
  }
  _recursive = recursive;
  _watchRoot = watchRoot;
  _roots = [paths copy];
  _paths = [[NSMutableDictionary alloc] init];
  _startupLosses = [[NSMutableArray alloc] init];
  for (NSString *root in _roots) {
    if (![self addTree:root top:YES]) {
      [self close];
      return nil;
    }
  }
  return self;
}

- (void)dealloc
{
  [self close];
}

- (int)descriptor
{
  return _queue;
}

- (void)close
{
  for (NSNumber *fd in _paths) {
    close([fd intValue]);
  }
  [_paths removeAllObjects];
  if (_queue >= 0) {
    close(_queue);
    _queue = -1;
  }
}

- (BOOL)isWatched:(NSString *)path
{
  return [[_paths allKeysForObject:path] count] > 0;
}

- (BOOL)addTree:(NSString *)path top:(BOOL)top
{
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_CLOEXEC | (top ? 0 : O_NOFOLLOW));
  struct kevent change;
  if (fd >= 0) {
    EV_SET(&change, fd, EVFILT_VNODE, EV_ADD | EV_CLEAR,
           NOTE_WRITE | NOTE_DELETE | NOTE_RENAME | NOTE_REVOKE | NOTE_ATTRIB | NOTE_EXTEND |
               NOTE_LINK,
           0, NULL);
    if (kevent(_queue, &change, 1, NULL, 0, NULL) < 0) {
      close(fd);
      fd = -1;
    }
  }
  if (fd < 0) {
    if (!top) {
      [_startupLosses addObject:path];
    }
    return !top;
  }
  [_paths setObject:path forKey:@(fd)];
  if (_recursive) {
    [self addNewDirectoriesBelow:path emit:nil];
  }
  return YES;
}

/* A write to a directory means entries came or went; the new directories
 * among them need watches of their own. */
- (void)addNewDirectoriesBelow:(NSString *)path emit:(GWEventEmit)emit
{
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL];
  for (NSString *name in names) {
    NSString *child = [path stringByAppendingPathComponent:name];
    struct stat st;
    if (lstat([child fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode) &&
        ![self isWatched:child] && [self addTree:child top:NO] && emit != nil) {
      emit(child, kFSEventStreamEventFlagNone);
    }
  }
}

- (void)drain:(GWEventEmit)emit
{
  for (NSString *lost in _startupLosses) {
    emit(lost, kFSEventStreamEventFlagMustScanSubDirs);
  }
  [_startupLosses removeAllObjects];

  struct kevent events[32];
  struct timespec none = { 0, 0 };
  while (_queue >= 0) {
    int count = kevent(_queue, NULL, 0, events, 32, &none);
    if (count < 0 && errno == EINTR) {
      continue;
    }
    if (count <= 0) {
      break;
    }
    for (int i = 0; i < count; i++) {
      [self handle:&events[i] emit:emit];
    }
  }
}

- (void)handle:(struct kevent *)event emit:(GWEventEmit)emit
{
  NSNumber *key = @((int)event->ident);
  NSString *directory = [_paths objectForKey:key];
  if (directory == nil) {
    return;
  }
  if (event->fflags & (NOTE_DELETE | NOTE_RENAME | NOTE_REVOKE)) {
    BOOL isRoot = [_roots containsObject:directory];
    if (isRoot && _watchRoot) {
      emit(directory, kFSEventStreamEventFlagRootChanged);
    }
    else if (!isRoot) {
      /* The parent's own write event reports it; the watch is useless. */
      emit(directory, kFSEventStreamEventFlagNone);
      close((int)event->ident);
      [_paths removeObjectForKey:key];
    }
    return;
  }
  emit(directory, kFSEventStreamEventFlagNone);
  if (_recursive && (event->fflags & NOTE_WRITE)) {
    [self addNewDirectoriesBelow:directory emit:emit];
  }
}

@end

id<GWEventBackend> GWMakeKqueueBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  return [[GWKqueueBackend alloc] initWithPaths:paths recursive:recursive watchRoot:watchRoot];
}

#else

id<GWEventBackend> GWMakeKqueueBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  return nil;
}

#endif
