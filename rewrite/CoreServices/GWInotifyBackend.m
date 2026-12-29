/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWEventBackend.h"

#if defined(__linux__)

#include <errno.h>
#include <fcntl.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <unistd.h>

/* inotify watches one directory, not a tree, so a recursive stream keeps
 * one watch per directory and follows directories as they come and go. */
@interface GWInotifyBackend : NSObject <GWEventBackend>
@end

@implementation GWInotifyBackend {
  int _fd;
  BOOL _recursive;
  BOOL _watchRoot;
  BOOL _namesEntries;
  NSArray *_roots;
  NSMutableDictionary *_paths;    /* watch descriptor -> directory path */
  NSMutableDictionary *_parents;  /* watch descriptor -> roots it is the parent of */
  NSMutableArray *_startupLosses; /* directories that could not be watched */
}

- (instancetype)initWithPaths:(NSArray *)paths recursive:(BOOL)recursive watchRoot:(BOOL)watchRoot
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _fd = inotify_init1(IN_NONBLOCK | IN_CLOEXEC);
  if (_fd < 0) {
    return nil;
  }
  _recursive = recursive;
  _watchRoot = watchRoot;
  _roots = [paths copy];
  _paths = [[NSMutableDictionary alloc] init];
  _parents = [[NSMutableDictionary alloc] init];
  _startupLosses = [[NSMutableArray alloc] init];
  for (NSString *root in _roots) {
    if (![self addTree:root top:YES]) {
      [self close];
      return nil;
    }
  }
  if (_watchRoot) {
    for (NSString *root in _roots) {
      [self watchParentOf:root];
    }
  }
  return self;
}

/* The watch of a directory reports its deletion only once the last
 * process holding it open (a descriptor, a working directory) lets go, so
 * the parent reports a root's removal as it happens. */
- (void)watchParentOf:(NSString *)root
{
  NSString *parent = [root stringByDeletingLastPathComponent];
  if ([parent length] == 0 || [parent isEqualToString:root]) {
    return;
  }
  /* IN_MASK_ADD keeps a tree watch on the same directory intact. */
  int wd = inotify_add_watch(_fd, [parent fileSystemRepresentation],
                             IN_DELETE | IN_MOVED_FROM | IN_ONLYDIR | IN_MASK_ADD);
  if (wd < 0) {
    return;
  }
  NSMutableArray *roots = [_parents objectForKey:@(wd)];
  if (roots == nil) {
    roots = [NSMutableArray array];
    [_parents setObject:roots forKey:@(wd)];
  }
  [roots addObject:root];
}

- (void)dealloc
{
  [self close];
}

- (int)descriptor
{
  return _fd;
}

- (void)close
{
  if (_fd >= 0) {
    close(_fd);
    _fd = -1;
  }
  [_paths removeAllObjects];
  [_parents removeAllObjects];
}

/* Watches path and, for a recursive stream, every directory below it.  A
 * directory that cannot be watched below the top is not fatal: it is
 * remembered and reported as lost so the client scans it itself. */
- (BOOL)addTree:(NSString *)path top:(BOOL)top
{
  uint32_t mask = IN_MODIFY | IN_ATTRIB | IN_CREATE | IN_DELETE | IN_MOVED_FROM | IN_MOVED_TO |
                  IN_DELETE_SELF | IN_MOVE_SELF | IN_ONLYDIR;
  if (!top) {
    mask |= IN_DONT_FOLLOW;
  }
  int wd = inotify_add_watch(_fd, [path fileSystemRepresentation], mask);
  if (wd < 0) {
    if (!top) {
      [_startupLosses addObject:path];
    }
    return !top;
  }
  [_paths setObject:path forKey:@(wd)];
  if (!_recursive) {
    return YES;
  }
  NSArray *names = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:path error:NULL];
  for (NSString *name in names) {
    NSString *child = [path stringByAppendingPathComponent:name];
    struct stat st;
    if (lstat([child fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode)) {
      [self addTree:child top:NO];
    }
  }
  return YES;
}

- (void)dropTree:(NSString *)path
{
  NSString *below = [path stringByAppendingString:@"/"];
  for (NSNumber *wd in [_paths allKeys]) {
    NSString *watched = [_paths objectForKey:wd];
    if ([watched isEqualToString:path] || [watched hasPrefix:below]) {
      inotify_rm_watch(_fd, [wd intValue]);
      [_paths removeObjectForKey:wd];
    }
  }
}

- (void)setNamesEntries:(BOOL)namesEntries
{
  _namesEntries = namesEntries;
}

/* The event as one about the entry it names; NO when it names none, or a
 * name that is no text, and the folder is reported instead. */
- (BOOL)emitEntryOf:(struct inotify_event *)event in:(NSString *)directory emit:(GWEventEmit)emit
{
  if (!_namesEntries || event->len == 0) {
    return NO;
  }
  NSString *name = [[NSString alloc] initWithBytes:event->name
                                            length:strlen(event->name)
                                          encoding:NSUTF8StringEncoding];
  if ([name length] == 0) {
    return NO;
  }
  FSEventStreamEventFlags flags = 0;
  if (event->mask & IN_CREATE) {
    flags |= kFSEventStreamEventFlagItemCreated;
  }
  if (event->mask & IN_DELETE) {
    flags |= kFSEventStreamEventFlagItemRemoved;
  }
  if (event->mask & (IN_MOVED_FROM | IN_MOVED_TO)) {
    flags |= kFSEventStreamEventFlagItemRenamed;
  }
  if (event->mask & IN_ATTRIB) {
    flags |= kFSEventStreamEventFlagItemInodeMetaMod;
  }
  if (event->mask & IN_MODIFY) {
    flags |= kFSEventStreamEventFlagItemModified;
  }
  if (flags == 0) {
    return NO;
  }
  emit([directory stringByAppendingPathComponent:name], flags);
  return YES;
}

- (void)drain:(GWEventEmit)emit
{
  for (NSString *lost in _startupLosses) {
    emit(lost, kFSEventStreamEventFlagMustScanSubDirs);
  }
  [_startupLosses removeAllObjects];

  char buffer[16384] __attribute__((aligned(__alignof__(struct inotify_event))));
  while (_fd >= 0) {
    ssize_t size = read(_fd, buffer, sizeof(buffer));
    if (size < 0 && errno == EINTR) {
      continue;
    }
    if (size <= 0) {
      break;
    }
    for (char *at = buffer; at < buffer + size;) {
      struct inotify_event *event = (struct inotify_event *)at;
      at += sizeof(struct inotify_event) + event->len;
      [self handle:event emit:emit];
    }
  }
}

- (void)handle:(struct inotify_event *)event emit:(GWEventEmit)emit
{
  if (event->mask & IN_Q_OVERFLOW) {
    for (NSString *root in _roots) {
      emit(root, kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagKernelDropped);
    }
    return;
  }
  NSArray *children = [_parents objectForKey:@(event->wd)];
  if (children != nil && event->len > 0 && (event->mask & (IN_DELETE | IN_MOVED_FROM))) {
    NSString *name = @(event->name);
    for (NSString *root in children) {
      if ([[root lastPathComponent] isEqualToString:name]) {
        emit(root, kFSEventStreamEventFlagRootChanged);
      }
    }
  }
  NSString *directory = [_paths objectForKey:@(event->wd)];
  if (directory == nil || (event->mask & IN_IGNORED)) {
    [_paths removeObjectForKey:@(event->wd)];
    if (event->mask & IN_IGNORED) {
      [_parents removeObjectForKey:@(event->wd)];
    }
    return;
  }
  if (event->mask & (IN_DELETE_SELF | IN_MOVE_SELF | IN_UNMOUNT)) {
    /* About the directory itself, so it names no entry.  Below the roots
     * the parent reports the same thing as an entry event. */
    if (_watchRoot && [_roots containsObject:directory]) {
      FSEventStreamEventFlags flags = kFSEventStreamEventFlagRootChanged;
      if (event->mask & IN_UNMOUNT) {
        flags |= kFSEventStreamEventFlagUnmount;
      }
      emit(directory, flags);
    }
    return;
  }
  if (![self emitEntryOf:event in:directory emit:emit]) {
    emit(directory, kFSEventStreamEventFlagNone);
  }
  if (_recursive && event->len > 0 && (event->mask & IN_ISDIR)) {
    NSString *child = [directory stringByAppendingPathComponent:@(event->name)];
    if (event->mask & (IN_CREATE | IN_MOVED_TO)) {
      /* Entries made before the watch existed were not seen. */
      if ([self addTree:child top:NO]) {
        emit(child, kFSEventStreamEventFlagNone);
      }
    }
    else if (event->mask & (IN_DELETE | IN_MOVED_FROM)) {
      [self dropTree:child];
    }
  }
}

@end

id<GWEventBackend> GWMakeInotifyBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  return [[GWInotifyBackend alloc] initWithPaths:paths recursive:recursive watchRoot:watchRoot];
}

#else

id<GWEventBackend> GWMakeInotifyBackend(NSArray *paths, BOOL recursive, BOOL watchRoot)
{
  return nil;
}

#endif
