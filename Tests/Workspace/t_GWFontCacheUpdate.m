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

  /* Fonts added while the cache is rebuilt: one more run after it, not a
   * second copy beside it, however many changes came meanwhile. */
  {
    NSString *runs = [tool stringByAppendingString:@".runs"];
    NSString *counted = [NSString stringWithFormat:@"%@-counting", tool];
    NSString *log;

    [[NSString stringWithFormat:@"#!/bin/sh\necho start >> '%@'\nsleep 1\n"
                                @"echo end >> '%@'\nexit 0\n", runs, runs]
      writeToFile:counted atomically:NO];
    chmod([counted fileSystemRepresentation], 0755);
    unlink([runs fileSystemRepresentation]);
    [watcher runFontCacheTool:counted];
    [watcher runFontCacheTool:counted];
    [watcher runFontCacheTool:counted];
    limit = [NSDate dateWithTimeIntervalSinceNow:10];
    while ([limit timeIntervalSinceNow] > 0) {
      log = [NSString stringWithContentsOfFile:runs encoding:NSUTF8StringEncoding error:NULL];
      /* Two "end" lines split the log in three. */
      if ([[log componentsSeparatedByString:@"end"] count] >= 3) {
        break;
      }
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    /* Let a third copy show itself if one was started. */
    limit = [NSDate dateWithTimeIntervalSinceNow:1.5];
    while ([limit timeIntervalSinceNow] > 0) {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
    log = [NSString stringWithContentsOfFile:runs encoding:NSUTF8StringEncoding error:NULL];
    PASS([log isEqual:@"start\nend\nstart\nend\n"],
         "three requests while one runs give that run and one more, one after the other");
    unlink([runs fileSystemRepresentation]);
    unlink([counted fileSystemRepresentation]);
  }

  unlink([tool fileSystemRepresentation]);
  unlink([seen fileSystemRepresentation]);
  [arp release];
  return 0;
}
