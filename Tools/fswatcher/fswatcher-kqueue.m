/* fswatcher-kqueue.m
 *
 * Copyright (C) 2007-2015 Free Software Foundation, Inc.
 *
 * kqueue (BSD) backend for fswatcher, mirroring the inotify backend's
 * client/protocol behaviour.  Only compiled on systems with <sys/event.h>.
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import "fswatcher-descriptor.h"
#include <sys/types.h>
#include <sys/event.h>
#include "config.h"
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <stdint.h>


@interface FSWatcher ()
{
  int kq;
  NSMapTable *watchDescrMap;
  /* Guards watchers / watchDescrMap, which are read from the kqueue monitor
   * thread (handleKevent) and written from the main thread (add/remove). */
  NSLock *watchersLock;
}

- (Watcher *)watcherWithWatchDescriptor:(int)fd;

/* Runs on the main thread (marshalled from the kqueue monitor thread) so the
 * client DO proxies are invoked on the thread that created them. */
- (void)deliverNotification:(NSDictionary *)info;

- (void)deliverChangesInDirectory:(Watcher *)watcher;

/* kqueue monitor loop, run on a dedicated background thread. */
- (void)kqueueLoop;

- (void)handleKevent:(struct kevent *)ev;

@end




@implementation	FSWatcher

- (void)dealloc
{
  [self stopServingClients];
  if (kq != -1)
    {
      close (kq);
    }
  if (watchDescrMap)
    {
      NSFreeMapTable (watchDescrMap);
    }
  RELEASE (watchersLock);

  [super dealloc];
}

- (id)init
{
  self = [super init];
  if (self == nil)
    {
      return nil;
    }

  watchersLock = [NSLock new];
  watchDescrMap = NSCreateMapTable(NSIntMapKeyCallBacks,
                                   NSNonOwnedPointerMapValueCallBacks, 0);
  kq = kqueue();

  if (kq == -1 || [self startServingClients] == NO)
    {
      DESTROY (self);
      return nil;
    }

  /* The kqueue monitor runs on its own thread for the life of the process. */
  [NSThread detachNewThreadSelector: @selector (kqueueLoop)
                           toTarget: self
                         withObject: nil];
  return self;
}

- (Watcher *)startWatchingPath:(NSString *)path
{
  /* O_EVTONLY (Darwin) opens for event monitoring without blocking
   * unmount; it is not present on all *BSD kqueue systems, so fall
   * back to a plain O_RDONLY open there. */
  int openflags = O_RDONLY;
  struct kevent change;
  Watcher *watcher;
  int fd;

#ifdef O_EVTONLY
  openflags |= O_EVTONLY;
#endif
  if ([fm fileExistsAtPath: path] == NO)
    {
      return nil;
    }
  fd = open([path UTF8String], openflags);
  if (fd == -1)
    {
      return nil;
    }
  EV_SET(&change, fd, EVFILT_VNODE,
         EV_ADD | EV_CLEAR,
         NOTE_DELETE | NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB
           | NOTE_LINK | NOTE_RENAME | NOTE_REVOKE,
         0, 0);
  if (kevent(kq, &change, 1, NULL, 0, NULL) == -1)
    {
      close(fd);
      return nil;
    }
  watcher = [[Watcher alloc] initWithWatchedPath: path
                                 watchDescriptor: fd
                                       fswatcher: self];
  [watchersLock lock];
  NSMapInsert (watchers, path, watcher);
  NSMapInsert (watchDescrMap, (void *)(intptr_t)fd, (void *)watcher);
  [watchersLock unlock];
  return AUTORELEASE (watcher);
}

/* The other thread may drop the watcher from the maps (and so free it) while
 * the caller still uses it, hence the retain under the lock. */
- (Watcher *)watcherForPath:(NSString *)path
{
  Watcher *w;
  [watchersLock lock];
  w = RETAIN ((Watcher *)NSMapGet(watchers, path));
  [watchersLock unlock];
  return AUTORELEASE (w);
}

- (Watcher *)watcherWithWatchDescriptor:(int)fd
{
  Watcher *w;
  [watchersLock lock];
  w = RETAIN ((Watcher *)NSMapGet(watchDescrMap, (void *)(intptr_t)fd));
  [watchersLock unlock];
  return AUTORELEASE (w);
}

/* The monitor thread drops a watcher whose path went away while a client
 * may be dropping the same one. Only the caller that takes it out of the
 * maps closes its descriptor: closed once already, the number may belong
 * to a newer watch by then. */
- (void)removeWatcher:(Watcher *)watcher
{
  NSString *path = RETAIN ([watcher watchedPath]);
  int fd = [watcher watchDescriptor];
  BOOL owned;

  [watchersLock lock];
  owned = (NSMapGet(watchDescrMap, (void *)(intptr_t)fd) == watcher);
  if (owned) {
    NSMapRemove(watchDescrMap, (void *)(intptr_t)fd);
    NSMapRemove(watchers, path);
  }
  [watchersLock unlock];

  if (owned && fd != -1) {
    struct kevent change;
    EV_SET(&change, fd, EVFILT_VNODE, EV_DELETE, 0, 0, 0);
    kevent(kq, &change, 1, NULL, 0, NULL);
    close(fd);
  }
  RELEASE (path);
}

/* Runs on the main thread (marshalled from the kqueue monitor thread) so the
 * client DO proxies are used on the thread that created them. */
- (void)deliverNotification:(NSDictionary *)info
{
  NSString *path = [info objectForKey: @"path"];
  Watcher *watcher = [self watcherForPath: path];

  /* Viewers and the Desktop only pick up entries that are named as created
   * or deleted; a bare "directory modified" would leave them stale. */
  if ([[info objectForKey: @"event"] isEqual: GWWatchedFileModified]
      && [watcher isDirWatcher]) {
    [self deliverChangesInDirectory: watcher];
    return;
  }

  [self notifyClients: info];

  if ([self isGlobalValidPath: path]) {
    [self notifyGlobalWatchingClients: info];
  }
}

- (void)deliverChangesInDirectory:(Watcher *)watcher
{
  NSString *path = [watcher watchedPath];
  NSArray *created = nil;
  NSArray *deleted = nil;

  if ([watcher getCreatedFiles: &created deletedFiles: &deleted]
      && ([created count] > 0 || [deleted count] > 0)) {
    [self deliverFiles: deleted
           inDirectory: path
                 event: GWFileDeletedInWatchedDirectory
           globalEvent: GWWatchedPathDeleted];
    [self deliverFiles: created
           inDirectory: path
                 event: GWFileCreatedInWatchedDirectory
           globalEvent: GWFileCreatedInWatchedDirectory];
    return;
  }

  /* No entry came or went: something inside an entry changed. */
  [self notifyClients: [NSDictionary dictionaryWithObjectsAndKeys:
                                       path, @"path",
                                       GWWatchedFileModified, @"event",
                                       nil]];
}

- (void)kqueueLoop
{
  while (1) {
    CREATE_AUTORELEASE_POOL(pool);
    struct kevent ev;
    int n;

    /* A single-event blocking wait; the loop lives for the process lifetime.
     * Registrations (add/remove) happen concurrently from the main thread via
     * kevent() on the same kq, which is safe. */
    n = kevent(kq, NULL, 0, &ev, 1, NULL);

    if (n < 0 && errno != EINTR) {
      RELEASE (pool);
      break;
    }
    if (n > 0) {
      [self handleKevent: &ev];
    }

    /* A pool per event: the loop never returns, so one pool around it would
     * keep every notification ever sent. */
    RELEASE (pool);
  }
}

- (void)handleKevent:(struct kevent *)ev
{
  int fd = (int)ev->ident;
  uint32_t fflags = ev->fflags;
  Watcher *watcher = [self watcherWithWatchDescriptor: fd];

  if (watcher == nil) {
    return;
  }

  NSString *path = [watcher watchedPath];
  NSMutableDictionary *notifdict = [NSMutableDictionary dictionary];
  [notifdict setObject: path forKey: @"path"];

  BOOL deleted = (fflags & (NOTE_DELETE | NOTE_RENAME | NOTE_REVOKE)) ? YES : NO;
  BOOL changed = (fflags & (NOTE_WRITE | NOTE_EXTEND | NOTE_ATTRIB
                              | NOTE_LINK)) ? YES : NO;

  if (deleted) {
    [notifdict setObject: GWWatchedPathDeleted forKey: @"event"];
    [self performSelectorOnMainThread: @selector (deliverNotification:)
                           withObject: notifdict
                        waitUntilDone: NO];
    /* The watched path itself is gone: drop our watch for it. */
    [self removeWatcher: watcher];
    return;
  }

  if (changed) {
    [notifdict setObject: GWWatchedFileModified forKey: @"event"];
    [self performSelectorOnMainThread: @selector (deliverNotification:)
                           withObject: notifdict
                        waitUntilDone: NO];
  }
}

@end
