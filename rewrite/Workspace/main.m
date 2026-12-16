/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppDelegate.h"
#import <AppKit/AppKit.h>

int main(int argc, const char *argv[])
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    /* NSApp keeps its delegate unretained. */
    GWAppDelegate *delegate = [[GWAppDelegate alloc] init];
    [NSApp setDelegate:delegate];
    [NSApp run];
  }
  return 0;
}
