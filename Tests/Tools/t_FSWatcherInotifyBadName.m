/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
/* t_FSWatcherInotifyBadName.m - a file whose name is not valid UTF-8, made
 * in a watched folder, must not end the daemon's reading of inotify events.
 *
 * -[FSWatcher inotifyDataReady:] built the name with +stringWithUTF8String:,
 * which answers nil for such a name; putting nil into the array of names
 * raised, the exception ended the method before it asked for the next
 * read, and fswatcher never heard of a change again.  The names that
 * decode, before and after the odd one, are still reported.
 *
 * Linux-only; on other platforms this tool records a stub pass.
 */
#import "Testing.h"
#import <Foundation/Foundation.h>

#ifdef __linux__

#include <fcntl.h>
#include <objc/runtime.h>
#include <poll.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <unistd.h>

#define main fswatcher_inotify_unused_main
#include "../../Tools/fswatcher/fswatcher-descriptor.m"
#include "../../Tools/fswatcher/fswatcher-inotify.m"
#include "../../Tools/fswatcher/fswatcher.m"
#undef main

#include "FSWatcherInotifyTesting.h"

static NSMutableArray *clientEvents;

static void recordClient(id self, SEL _cmd, NSDictionary *info)
{
  [clientEvents addObject:info];
}

static void recordGlobal(id self, SEL _cmd, NSDictionary *info) {}

static NSData *queuedEvents(int fd)
{
  NSMutableData *all = [NSMutableData data];
  struct pollfd p = { fd, POLLIN, 0 };

  while (poll(&p, 1, 200) > 0) {
    uint8_t buf[4096];
    ssize_t n = read(fd, buf, sizeof(buf));

    if (n <= 0) {
      break;
    }
    [all appendBytes:buf length:(NSUInteger)n];
  }
  return all;
}

static void makeFile(NSString *dir, const char *name)
{
  char path[1024];
  int fd;

  snprintf(path, sizeof(path), "%s/%s", [dir fileSystemRepresentation], name);
  fd = open(path, O_CREAT | O_WRONLY, 0644);
  if (fd >= 0) {
    close(fd);
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_fswbadname_%d", (int)getpid()]];
  NSMutableArray *names = [NSMutableArray array];
  NSDictionary *info;
  NSDictionary *event;
  BOOL raised = NO;
  int ifd, wd;
  FSWatcher *fsw;
  Watcher *watcher;
  NSFileHandle *handle;

  clientEvents = [NSMutableArray new];
  class_replaceMethod([FSWatcher class], @selector(notifyClients:), (IMP)recordClient, "v@:@");
  class_replaceMethod([FSWatcher class], @selector(notifyGlobalWatchingClients:), (IMP)recordGlobal,
                      "v@:@");

  [fm removeItemAtPath:dir error:NULL];
  PASS([fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL],
       "temp directory");

  ifd = inotify_init();
  fsw = [FSWatcher alloc];
  [fsw test_setUpForTesting];
  handle = [[NSFileHandle alloc] initWithFileDescriptor:ifd closeOnDealloc:YES];
  wd = inotify_add_watch(ifd, [dir fileSystemRepresentation], GW_INOTIFY_DIRMASK);
  PASS(wd != -1, "folder watch");
  watcher = [[Watcher alloc] initWithWatchedPath:dir watchDescriptor:wd fswatcher:fsw];
  [fsw test_installWatcher:watcher forPath:dir wd:wd];
  RELEASE(watcher);

  makeFile(dir, "before.txt");
  makeFile(dir, "odd\351name.txt"); /* Latin-1 e acute: not UTF-8 */
  makeFile(dir, "after.txt");

  info = [NSDictionary dictionaryWithObject:queuedEvents(ifd)
                                     forKey:NSFileHandleNotificationDataItem];
  NS_DURING
  [fsw inotifyDataReady:[NSNotification notificationWithName:NSFileHandleReadCompletionNotification
                                                      object:handle
                                                    userInfo:info]];
  NS_HANDLER
  raised = YES;
  NS_ENDHANDLER
  PASS(!raised, "a name that is not UTF-8 raises nothing out of the event handler");

  for (event in clientEvents) {
    [names addObjectsFromArray:[event objectForKey:@"files"]];
  }
  PASS([names containsObject:@"before.txt"], "the name before the odd one is reported");
  PASS([names containsObject:@"after.txt"], "the name after the odd one is reported");

  RELEASE(handle);
  RELEASE(fsw);
  [fm removeItemAtPath:dir error:NULL];
  RELEASE(arp);
  return 0;
}

#else

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS(1, "fswatcher-inotify.m is Linux-only (fswatcher-kqueue.m reads the folder again)");

  RELEASE(arp);
  return 0;
}

#endif
