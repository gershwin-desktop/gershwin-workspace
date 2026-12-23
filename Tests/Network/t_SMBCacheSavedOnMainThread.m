/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The SMB host cache, saved by the discovery worker after each round, is
 * written to the defaults on the main thread.  Synchronizing the defaults
 * reads what other processes stored meanwhile and posts
 * NSUserDefaultsDidChangeNotification on the calling thread; Workspace lays
 * the Dock and the desktop out again from its observers, which only the
 * main thread may do.  A Dock position written with defaults write while the
 * worker saved its cache moved the Dock window from the worker thread, and
 * Workspace crashed drawing it. */

#import "SMBDiscovery.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface SMBDiscovery (UnderTest)
- (void)saveCache;
@end

@interface ChangeWatcher : NSObject {
@public
  int onMain;
  int offMain;
}
- (void)defaultsDidChange:(NSNotification *)notif;
@end

@implementation ChangeWatcher
- (void)defaultsDidChange:(NSNotification *)notif
{
  if ([NSThread isMainThread]) {
    onMain++;
  }
  else {
    offMain++;
  }
}
@end

@interface Worker : NSObject {
@public
  SMBDiscovery *discovery;
  volatile BOOL done;
}
- (void)run:(id)arg;
@end

@implementation Worker
- (void)run:(id)arg
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [discovery saveCache];
  done = YES;
  [pool release];
}
@end

/* Stores a value the way another process does: the defaults tool writes
 * the file, and this process only learns of it when it synchronizes. */
static int OutsideWrite(NSString *domain, NSString *value)
{
  NSString *cmd =
      [NSString stringWithFormat:@"defaults write %@ GWTestOutsideWrite %@", domain, value];
  NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/bin/sh"
                                          arguments:[NSArray arrayWithObjects:@"-c", cmd, nil]];

  [task waitUntilExit];
  return [task terminationStatus];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *domain = [[NSProcessInfo processInfo] processName];
  ChangeWatcher *watcher = [ChangeWatcher new];
  Worker *worker = [Worker new];
  NSDate *limit;

  START_SET("the SMB host cache is saved on the main thread")
  [[NSNotificationCenter defaultCenter] addObserver:watcher
                                           selector:@selector(defaultsDidChange:)
                                               name:NSUserDefaultsDidChangeNotification
                                             object:nil];
  [defaults synchronize];
  PASS(OutsideWrite(domain, [[NSProcessInfo processInfo] globallyUniqueString]) == 0,
       "another process changes the defaults")

  worker->discovery = [SMBDiscovery sharedDiscovery];
  [NSThread detachNewThreadSelector:@selector(run:) toTarget:worker withObject:nil];
  limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
  while ((!worker->done || watcher->onMain + watcher->offMain == 0) &&
         [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }

  PASS(watcher->onMain + watcher->offMain > 0,
       "saving the cache picks up the change another process made")
  PASS(watcher->offMain == 0, "and announces it on the main thread only (%d times on the worker)",
       watcher->offMain)
  PASS([defaults dictionaryForKey:@"GWSMBHostCacheV1"] != nil, "the cache is stored")
  END_SET("the SMB host cache is saved on the main thread")

  [[NSNotificationCenter defaultCenter] removeObserver:watcher];
  system([[NSString stringWithFormat:@"defaults delete %@ >/dev/null 2>&1", domain] UTF8String]);
  [arp release];
  return 0;
}
