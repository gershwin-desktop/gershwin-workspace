/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A private X server for the window server tests, on a free display in
 * :80 to :89, stopped by the test that started it and by no one else (or,
 * for an application, by its own exit: ApplicationTestSupport.h). */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>
#include <unistd.h>

static NSTask *privateServer;

/* While an application server is being handed over, the connection that
 * keeps it alive until the application holds its own. */
static Display *handoverConnection;

/* Xvfb where PATH has it (NetBSD and OpenBSD keep the X programs in a
 * directory of their own), otherwise the usual place. */
static inline NSString *XvfbPath(void)
{
  NSString *path = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  NSString *directory;

  for (directory in [path componentsSeparatedByString:@":"]) {
    NSString *candidate = [directory stringByAppendingPathComponent:@"Xvfb"];

    if ([directory length] > 0 &&
        [[NSFileManager defaultManager] isExecutableFileAtPath:candidate]) {
      return candidate;
    }
  }
  return @"/usr/bin/Xvfb";
}

/* The display name, or nil when no Xvfb could start.  A server for an
 * application (forApplication) ends with its last client instead: the
 * application's connection cannot be closed before the process exits, and
 * stopping the server under it is fatal to the process. */
static inline NSString *StartServer(BOOL forApplication)
{
  NSFileManager *manager = [NSFileManager defaultManager];
  int number;

  for (number = 80; number <= 89; number++) {
    NSString *lock = [NSString stringWithFormat:@"/tmp/.X%d-lock", number];
    NSString *socket = [NSString stringWithFormat:@"/tmp/.X11-unix/X%d", number];
    NSString *name = [NSString stringWithFormat:@":%d", number];
    int wait;

    if ([manager fileExistsAtPath:lock] || [manager fileExistsAtPath:socket]) {
      continue;
    }
    privateServer = [[NSTask alloc] init];
    [privateServer setLaunchPath:XvfbPath()];
    NSMutableArray *arguments = [NSMutableArray
        arrayWithObjects:name, @"-screen", @"0", @"1024x768x24", @"-nolisten", @"tcp", nil];
    /* A private server would otherwise reset when the probe below, its
     * only client, disconnects, and refuse the test's own connection while
     * it does. */
    [arguments addObject:forApplication ? @"-terminate" : @"-noreset"];
    [privateServer setArguments:arguments];
    [privateServer setStandardError:[NSFileHandle fileHandleWithNullDevice]];
    @try {
      [privateServer launch];
    }
    @catch (NSException *exception) {
      [privateServer release];
      privateServer = nil;
      return nil;
    }
    for (wait = 0; wait < 100; wait++) {
      Display *probe;
      usleep(50000);
      if (![privateServer isRunning]) {
        break; /* lost a race for this display: try the next one */
      }
      probe = XOpenDisplay([name UTF8String]);
      if (probe != NULL) {
        if (forApplication) {
          handoverConnection = probe;
        }
        else {
          XCloseDisplay(probe);
        }
        return name;
      }
    }
    if ([privateServer isRunning]) {
      [privateServer terminate];
      [privateServer waitUntilExit];
    }
    [privateServer release];
    privateServer = nil;
  }
  return nil;
}

static inline NSString *StartPrivateServer(void)
{
  return StartServer(NO);
}

static inline void StopPrivateServer(void)
{
  if (privateServer != nil) {
    [privateServer terminate];
    [privateServer waitUntilExit];
    [privateServer release];
    privateServer = nil;
  }
}
