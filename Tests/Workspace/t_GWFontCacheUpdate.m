/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Rebuilding the font cache after fonts were added can take long, so
 * Workspace does not wait for it, and the tool gets the session's own
 * environment: without HOME it cannot find the user's fonts or its cache. */

#import <AppKit/AppKit.h>
#import "Testing.h"

#include "GWFontWatcher.m"

#include <sys/stat.h>

@interface Listener : NSObject {
@public
  BOOL heard;
}
@end

@implementation Listener
- (void)cacheDidChange:(NSNotification *)n
{
  heard = YES;
}
@end

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GWFontWatcher *watcher;
  Listener *listener = [[Listener new] autorelease];
  NSString *tool = [NSTemporaryDirectory()
    stringByAppendingPathComponent:[NSString stringWithFormat:@"fc-cache-%d", getpid()]];
  NSString *seen = [tool stringByAppendingString:@".env"];
  NSString *environment;
  NSDate *start;
  NSDate *limit;

  [NSApplication sharedApplication];
  watcher = [[[GWFontWatcher alloc] initWithWorkspace:nil] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:listener
                                           selector:@selector(cacheDidChange:)
                                               name:GWFontCacheDidChangeNotification
                                             object:nil];
  [[NSString stringWithFormat:@"#!/bin/sh\nenv > '%@'\nsleep 1\nexit 0\n", seen]
    writeToFile:tool atomically:NO];
  chmod([tool fileSystemRepresentation], 0755);

  start = [NSDate date];
  [watcher runFontCacheTool:tool];
  PASS(-[start timeIntervalSinceNow] < 0.5, "Workspace does not wait for the font cache");

  limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (listener->heard == NO && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  }
  PASS(listener->heard, "and announces the new fonts once the cache is rebuilt");

  environment = [NSString stringWithContentsOfFile:seen encoding:NSUTF8StringEncoding error:NULL];
  PASS(([environment rangeOfString:[NSString stringWithFormat:@"HOME=%s\n", getenv("HOME")]]
          .location != NSNotFound),
       "the tool knows the user's home");
  PASS([environment rangeOfString:@"FONTCONFIG_PATH=/System/Library/Preferences\n"].location
         != NSNotFound,
       "and Gershwin's font configuration");

  unlink([tool fileSystemRepresentation]);
  unlink([seen fileSystemRepresentation]);
  [arp release];
  return 0;
}
