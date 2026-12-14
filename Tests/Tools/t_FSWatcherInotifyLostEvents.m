/* t_FSWatcherInotifyLostEvents.m - ObjectTesting coverage for fswatcher-inotify.m
 * events that left viewers stale: a watched folder that is moved away, and
 * changes the kernel dropped when its event queue overflowed.
 *
 * Linux-only; on other platforms this tool records a stub pass.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#ifdef __linux__

#include <sys/inotify.h>
#include <unistd.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <objc/runtime.h>

#define main fswatcher_inotify_unused_main
#include "../../Tools/fswatcher/fswatcher.m"
#include "../../Tools/fswatcher/fswatcher-inotify.m"
#include "../../Tools/fswatcher/fswatcher-descriptor.m"
#undef main

#include "FSWatcherInotifyTesting.h"

static NSMutableArray *clientEvents;

static void
recordClient(id self, SEL _cmd, NSDictionary *info)
{
  [clientEvents addObject: info];
}

static void
ignoreGlobal(id self, SEL _cmd, NSDictionary *info)
{
}

/* Everything the kernel has queued so far. */
static NSData *
queuedEvents(int fd)
{
  NSMutableData *all = [NSMutableData data];
  struct pollfd p = { fd, POLLIN, 0 };

  while (poll(&p, 1, 200) > 0)
    {
      uint8_t buf[4096];
      ssize_t n = read(fd, buf, sizeof(buf));

      if (n <= 0)
        {
          break;
        }
      [all appendBytes: buf length: (NSUInteger)n];
    }
  return all;
}

static void
deliver(FSWatcher *fsw, NSFileHandle *handle, NSData *bytes)
{
  NSDictionary *info = [NSDictionary dictionaryWithObject: bytes
                          forKey: NSFileHandleNotificationDataItem];

  [fsw inotifyDataReady: [NSNotification
    notificationWithName: NSFileHandleReadCompletionNotification
                  object: handle userInfo: info]];
}

static BOOL
hasEvent(NSString *event, NSString *path)
{
  NSDictionary *d;

  for (d in clientEvents)
    {
      if ([[d objectForKey: @"path"] isEqual: path]
          && [[d objectForKey: @"event"] isEqual: event])
        {
          return YES;
        }
    }
  return NO;
}

static BOOL
hasFiles(NSString *event, NSString *path, NSArray *files)
{
  NSDictionary *d;

  for (d in clientEvents)
    {
      if ([[d objectForKey: @"path"] isEqual: path]
          && [[d objectForKey: @"event"] isEqual: event])
        {
          NSSet *got = [NSSet setWithArray: [d objectForKey: @"files"]];

          return [got isEqual: [NSSet setWithArray: files]];
        }
    }
  return NO;
}

/* What the kernel queues when it had to drop events. */
static NSData *
overflowEvent(void)
{
  struct inotify_event ev;

  memset(&ev, 0, sizeof(ev));
  ev.wd = -1;
  ev.mask = IN_Q_OVERFLOW;
  return [NSData dataWithBytes: &ev length: sizeof(ev)];
}

static void
touch(NSString *path)
{
  [[NSFileManager defaultManager] createFileAtPath: path contents: [NSData data]
                                        attributes: nil];
}

static Watcher *
watchFolder(FSWatcher *fsw, int ifd, NSString *dir)
{
  int wd = inotify_add_watch(ifd, [dir fileSystemRepresentation], GW_INOTIFY_DIRMASK);
  Watcher *watcher = [[Watcher alloc] initWithWatchedPath: dir watchDescriptor: wd
                                                fswatcher: fsw];

  [fsw test_installWatcher: watcher forPath: dir wd: wd];
  return AUTORELEASE(watcher);
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *top = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_fswlost_%d", (int)getpid()]];
  NSString *dir = [top stringByAppendingPathComponent: @"watched"];
  int ifd = inotify_init();
  FSWatcher *fsw = [FSWatcher alloc];
  NSFileHandle *handle = [[NSFileHandle alloc] initWithFileDescriptor: ifd
                                                       closeOnDealloc: YES];

  clientEvents = [NSMutableArray new];
  class_replaceMethod([FSWatcher class], @selector(notifyClients:),
                      (IMP)recordClient, "v@:@");
  class_replaceMethod([FSWatcher class], @selector(notifyGlobalWatchingClients:),
                      (IMP)ignoreGlobal, "v@:@");
  [fsw test_setUpForTesting];
  [fm removeItemAtPath: top error: NULL];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];

  /* --- a watched folder moved away is gone from where it was shown --- */
  watchFolder(fsw, ifd, dir);
  PASS(rename([dir fileSystemRepresentation],
              [[top stringByAppendingPathComponent: @"moved"] fileSystemRepresentation]) == 0,
       "the watched folder is moved");
  deliver(fsw, handle, queuedEvents(ifd));
  PASS(hasEvent(GWWatchedPathDeleted, dir),
       "its viewers are told the folder is no longer at its path");
  PASS([fsw test_hasWatcherForPath: dir] == NO,
       "its watch is dropped, so a new folder at that path can be watched");

  /* --- after an overflow, the changes whose events were lost are told --- */
  {
    NSString *busy = [top stringByAppendingPathComponent: @"busy"];

    [fm createDirectoryAtPath: busy withIntermediateDirectories: YES attributes: nil
                        error: NULL];
    touch([busy stringByAppendingPathComponent: @"gone"]);
    touch([busy stringByAppendingPathComponent: @"kept"]);
    watchFolder(fsw, ifd, busy);

    touch([busy stringByAppendingPathComponent: @"seen"]);
    deliver(fsw, handle, queuedEvents(ifd));

    touch([busy stringByAppendingPathComponent: @"a"]);
    touch([busy stringByAppendingPathComponent: @"b"]);
    [fm removeItemAtPath: [busy stringByAppendingPathComponent: @"gone"] error: NULL];
    queuedEvents(ifd);
    [clientEvents removeAllObjects];
    deliver(fsw, handle, overflowEvent());

    PASS(hasFiles(GWFileCreatedInWatchedDirectory, busy, @[ @"a", @"b" ]),
         "the files made while events were lost are told as created, and only they");
    PASS(hasFiles(GWFileDeletedInWatchedDirectory, busy, @[ @"gone" ]),
         "the file removed while events were lost is told as deleted");
  }

  [fm removeItemAtPath: top error: NULL];
  RELEASE(handle);
  RELEASE(fsw);
  RELEASE(arp);
  return 0;
}

#else /* !__linux__ */

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS(1, "fswatcher-inotify.m is Linux-only (fswatcher-kqueue.m covers the BSDs)");

  RELEASE(arp);
  return 0;
}

#endif
