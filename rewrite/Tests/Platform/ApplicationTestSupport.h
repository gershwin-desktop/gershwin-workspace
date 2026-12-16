/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The shared application on a private X server, for tests that draw or
 * build menus without the session's display (the CI runs them with none). */

#import "PlatformTestSupport.h"
#import <AppKit/AppKit.h>

/* Starts the shared application on a private display, named in DISPLAY;
 * NO when no Xvfb could start.  The server goes when the test exits. */
static inline BOOL StartApplicationServer(void)
{
  NSString *name = StartServer(YES);
  if (name == nil) {
    return NO;
  }
  setenv("DISPLAY", [name UTF8String], 1);
  [NSApplication sharedApplication];
  XCloseDisplay(handoverConnection);
  handoverConnection = NULL;
  [privateServer release];
  privateServer = nil;
  return YES;
}
