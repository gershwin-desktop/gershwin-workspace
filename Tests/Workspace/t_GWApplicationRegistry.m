/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* An application shows up in Open With and gets its document icons once
 * the file manager has shown it or it was launched, without logging out
 * and without watching any folder: Workspace then rebuilds the
 * application list, but only when the list does not know the application
 * yet or its Info.plist changed since, and tells every running
 * application to read the list again. */

#import <AppKit/AppKit.h>
#import "Testing.h"

#include "GWApplicationRegistry.m"

#include <sys/stat.h>
#include <utime.h>

@interface ListeningRegistry : GWApplicationRegistry {
@public
  BOOL announced;
}
@end

@implementation ListeningRegistry
- (void)announceApplicationsChanged
{
  announced = YES;
}
@end

static BOOL waitFor(ListeningRegistry *registry)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];

  while (registry->announced == NO && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  }
  return registry->announced;
}

static NSString *writeTool(NSString *dir, NSString *name, int status)
{
  NSString *tool = [dir stringByAppendingPathComponent:name];

  [[NSString stringWithFormat:@"#!/bin/sh\nsleep 1\nexit %d\n", status]
    writeToFile:tool atomically:NO];
  chmod([tool fileSystemRepresentation], 0755);
  return tool;
}

static NSString *makeBundle(NSString *dir, NSString *name)
{
  NSString *app = [dir stringByAppendingPathComponent:name];
  NSString *resources = [app stringByAppendingPathComponent:@"Resources"];

  [[NSFileManager defaultManager] createDirectoryAtPath:resources
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"{}" writeToFile:[resources stringByAppendingPathComponent:@"Info-gnustep.plist"]
          atomically:NO];
  return app;
}

static void setAge(NSString *path, int secondsAgo)
{
  struct utimbuf times;

  times.actime = times.modtime = time(NULL) - secondsAgo;
  utime([path fileSystemRepresentation], &times);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat:@"t_GWApplicationRegistry-%d", getpid()]];
  NSString *list = [dir stringByAppendingPathComponent:@".GNUstepAppList"];
  NSString *known, *unknown, *changed;
  GWApplicationRegistry *registry;
  ListeningRegistry *listening;
  NSString *tool;
  NSString *quiet;
  NSString *runs;
  NSArray *present;
  NSDate *start;

  [NSApplication sharedApplication];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  known = makeBundle(dir, @"Known.app");
  unknown = makeBundle(dir, @"Unknown.app");
  changed = makeBundle(dir, @"Changed.app");
  setAge([known stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"], 60);
  [[NSSerializer serializePropertyList:
    [NSDictionary dictionaryWithObjectsAndKeys:
      known, @"Known.app",
      changed, @"Changed.app",
      [NSDictionary dictionary], @"GSExtensionsMap", nil]]
    writeToFile:list atomically:NO];
  setAge(list, 30);

  PASS_EQUAL([GWApplicationRegistry defaultListPath],
             [[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES)
                objectAtIndex:0] stringByAppendingPathComponent:@"Services/.GNUstepAppList"],
             "the list is the one make_services writes for the user");

  quiet = writeTool(dir, @"make_services_quiet", 0);
  registry = [[[GWApplicationRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  PASS([registry needsRegistering:known] == NO,
       "an application the list knows needs nothing");
  PASS([registry needsRegistering:unknown],
       "an application the list does not know is registered");
  PASS([registry needsRegistering:changed],
       "and one whose Info.plist changed after the list was written");
  PASS([registry needsRegistering:[dir stringByAppendingPathComponent:@"Gone.app"]] == NO,
       "an application that is not there is left alone");

  PASS([registry isUpdatePending] == NO, "nothing is pending before an application is seen");
  PASS([registry noteApplicationAtPath:known] == NO, "seeing a known application does nothing");
  PASS([registry isUpdatePending] == NO, "so no rebuild is pending");
  PASS([registry noteApplicationAtPath:unknown], "seeing a new application asks for a rebuild");
  PASS([registry isUpdatePending], "which waits for more of a folder's applications to be seen");
  PASS([registry noteApplicationAtPath:unknown] == NO,
       "seeing it again asks for nothing more, even if the list still lacks it");

  /* A deleted application leaves the menus the moment one opens. */
  [[NSSerializer serializePropertyList:
    [NSDictionary dictionaryWithObjectsAndKeys:
      known, @"Known.app",
      [dir stringByAppendingPathComponent:@"Gone.app"], @"Gone.app", nil]]
    writeToFile:list atomically:NO];
  setAge(list, 20);
  registry = [[[GWApplicationRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  present = [registry presentApplications:
    [NSArray arrayWithObjects:@"Known.app", @"Gone.app", @"Other.app", nil]];
  PASS_EQUAL(present, ([NSArray arrayWithObjects:@"Known.app", @"Other.app", nil]),
             "an application the list names but that is gone is left out");
  PASS([registry isUpdatePending], "and the list is rebuilt without it");
  listening = [[[ListeningRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  [listening presentApplications:[NSArray arrayWithObject:@"Gone.app"]];
  PASS(waitFor(listening), "the rebuild is announced");
  PASS([[listening presentApplications:[NSArray arrayWithObject:@"Gone.app"]] count] == 0
         && [listening isUpdatePending] == NO,
       "while the list still names it, opening another menu asks for no more rebuilds");

  listening = [[[ListeningRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  tool = writeTool(dir, @"make_services", 0);
  start = [NSDate date];
  [listening rebuildWithTool:tool];
  PASS(-[start timeIntervalSinceNow] < 0.5, "Workspace does not wait for the rebuild");
  PASS(listening->announced == NO, "nothing is announced before the list is written");
  PASS(waitFor(listening), "the new list is announced once it is written");

  listening = [[[ListeningRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  [listening rebuildWithTool:writeTool(dir, @"make_services_fails", 1)];
  PASS(waitFor(listening) == NO, "a failed rebuild announces nothing");

  /* make_services can take a while: applications seen meanwhile must not
   * start more copies of it, yet the list must still end up knowing them. */
  listening = [[[ListeningRegistry alloc] initWithListPath:list servicesTool:quiet] autorelease];
  runs = [dir stringByAppendingPathComponent:@"runs"];
  tool = [dir stringByAppendingPathComponent:@"make_services_slow"];
  [[NSString stringWithFormat:@"#!/bin/sh\necho start >> '%@'\nsleep 1\necho end >> '%@'\n",
                              runs, runs]
    writeToFile:tool atomically:NO];
  chmod([tool fileSystemRepresentation], 0755);
  [listening rebuildWithTool:tool];
  [listening rebuildWithTool:tool];
  [listening rebuildWithTool:tool];
  PASS(waitFor(listening), "the list is announced");
  listening->announced = NO;
  PASS(waitFor(listening), "and announced again after the applications seen meanwhile");
  PASS_EQUAL([NSString stringWithContentsOfFile:runs encoding:NSUTF8StringEncoding error:NULL],
             @"start\nend\nstart\nend\n",
             "make_services runs once more, after the first run, never twice at once");

  system([[NSString stringWithFormat:@"rm -rf '%@'", dir] UTF8String]);
  [arp release];
  return 0;
}
