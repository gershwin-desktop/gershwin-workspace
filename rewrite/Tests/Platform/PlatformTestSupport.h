/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A private X server for the window server tests, on a free display in
 * :80 to :89, stopped by the test that started it and by no one else. */

#import <Foundation/Foundation.h>
#include <X11/Xlib.h>
#include <unistd.h>

static NSTask *privateServer;

/* The display name, or nil when no Xvfb could start. */
static inline NSString *StartPrivateServer(void)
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
    [privateServer setLaunchPath:@"/usr/bin/Xvfb"];
    [privateServer setArguments:@[ name, @"-screen", @"0", @"1024x768x24", @"-nolisten", @"tcp" ]];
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
        XCloseDisplay(probe);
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

static inline void StopPrivateServer(void)
{
  if (privateServer != nil) {
    [privateServer terminate];
    [privateServer waitUntilExit];
    [privateServer release];
    privateServer = nil;
  }
}
