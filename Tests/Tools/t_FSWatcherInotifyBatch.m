/* t_FSWatcherInotifyBatch.m - files created or deleted together in a
 * watched folder reach the viewers as one notification per run of the same
 * event, not one per file: an open folder that got 17000 new files took
 * minutes to show them, one icon and one layout pass at a time.
 *
 * Linux-only; on other platforms this tool records a stub pass
 * (fswatcher-kqueue.m reads the folder again and reports the difference).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

#ifdef __linux__

#include <sys/inotify.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <poll.h>
#include <objc/runtime.h>

#define main fswatcher_inotify_unused_main
#include "../../Tools/fswatcher/fswatcher.m"
#include "../../Tools/fswatcher/fswatcher-inotify.m"
#include "../../Tools/fswatcher/fswatcher-descriptor.m"
#undef main

#include "FSWatcherInotifyTesting.h"

static NSMutableArray *clientEvents;
static NSMutableArray *globalEvents;

static void
recordClient(id self, SEL _cmd, NSDictionary *info)
{
  [clientEvents addObject: info];
}

static void
recordGlobal(id self, SEL _cmd, NSDictionary *info)
{
  [globalEvents addObject: info];
}

@interface FSWatcher (BatchTesting)
- (void)test_includePath:(NSString *)path;
@end

@implementation FSWatcher (BatchTesting)
- (void)test_includePath:(NSString *)path
{
  insertComponentsOfPath(path, includePathsTree);
}
@end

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

static NSArray *
eventsOfType(NSArray *events, NSString *type)
{
  NSMutableArray *found = [NSMutableArray array];
  NSDictionary *d;

  for (d in events)
    {
      if ([[d objectForKey: @"event"] isEqual: type])
        {
          [found addObject: d];
        }
    }
  return found;
}

static NSString *
nameOfIndex(NSUInteger i)
{
  return [NSString stringWithFormat: @"f%04lu", (unsigned long)i];
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_fswbatch_%d", (int)getpid()]];
  NSMutableArray *created = [NSMutableArray array];
  NSArray *seen;
  NSUInteger i;
  int ifd, wd;
  FSWatcher *fsw;
  Watcher *watcher;
  NSFileHandle *handle;

  clientEvents = [NSMutableArray new];
  globalEvents = [NSMutableArray new];
  class_replaceMethod([FSWatcher class], @selector(notifyClients:),
                      (IMP)recordClient, "v@:@");
  class_replaceMethod([FSWatcher class], @selector(notifyGlobalWatchingClients:),
                      (IMP)recordGlobal, "v@:@");

  [fm removeItemAtPath: dir error: NULL];
  PASS([fm createDirectoryAtPath: dir withIntermediateDirectories: YES
             attributes: nil error: NULL], "temp directory");

  ifd = inotify_init();
  fsw = [FSWatcher alloc];
  [fsw test_setUpForTesting];
  [fsw test_includePath: dir];
  handle = [[NSFileHandle alloc] initWithFileDescriptor: ifd
                                         closeOnDealloc: YES];
  wd = inotify_add_watch(ifd, [dir fileSystemRepresentation], GW_INOTIFY_DIRMASK);
  PASS(wd != -1, "folder watch");
  watcher = [[Watcher alloc] initWithWatchedPath: dir watchDescriptor: wd
                                       fswatcher: fsw];
  [fsw test_installWatcher: watcher forPath: dir wd: wd];
  RELEASE(watcher);

  for (i = 0; i < 100; i++)
    {
      [fm createFileAtPath: [dir stringByAppendingPathComponent: nameOfIndex(i)]
                  contents: nil attributes: nil];
      [created addObject: nameOfIndex(i)];
    }
  deliver(fsw, handle, queuedEvents(ifd));
  seen = eventsOfType(clientEvents, GWFileCreatedInWatchedDirectory);
  PASS([seen count] == 1, "100 new files are one notification (got %lu)",
       (unsigned long)[seen count]);
  PASS_EQUAL([[seen lastObject] objectForKey: @"files"], created,
             "it names every file, in the order they were made");
  PASS([eventsOfType(globalEvents, GWFileCreatedInWatchedDirectory) count] == 100,
       "the indexer still hears of each file on its own");

  /* Create, delete, create: three runs, so a viewer never sees a file
   * before it was made or after it went away. */
  [clientEvents removeAllObjects];
  [fm createFileAtPath: [dir stringByAppendingPathComponent: @"a"] contents: nil attributes: nil];
  [fm removeItemAtPath: [dir stringByAppendingPathComponent: nameOfIndex(0)] error: NULL];
  [fm removeItemAtPath: [dir stringByAppendingPathComponent: @"a"] error: NULL];
  [fm createFileAtPath: [dir stringByAppendingPathComponent: @"b"] contents: nil attributes: nil];
  deliver(fsw, handle, queuedEvents(ifd));
  PASS([clientEvents count] == 3, "alternating events stay three notifications (got %lu)",
       (unsigned long)[clientEvents count]);
  if ([clientEvents count] == 3)
    {
      PASS_EQUAL([[clientEvents objectAtIndex: 0] objectForKey: @"files"],
                 [NSArray arrayWithObject: @"a"], "first the creation");
      PASS_EQUAL([[clientEvents objectAtIndex: 1] objectForKey: @"files"],
                 ([NSArray arrayWithObjects: nameOfIndex(0), @"a", nil]),
                 "then both deletions together");
      PASS_EQUAL([[clientEvents objectAtIndex: 2] objectForKey: @"event"],
                 GWFileCreatedInWatchedDirectory, "then the last creation");
    }

  RELEASE(handle);
  RELEASE(fsw);
  [fm removeItemAtPath: dir error: NULL];
  RELEASE(arp);
  return 0;
}

#else

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS(1, "fswatcher-inotify.m is Linux-only (fswatcher-kqueue.m reports a folder's difference)");
  RELEASE(arp);
  return 0;
}

#endif
