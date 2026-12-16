/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopWindowController.h"

@implementation GWDesktopWindowController

- (instancetype)init
{
  self = [super initWithWindow:nil];
  if (self != nil) {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:[[NSScreen mainScreen] frame]
                                                   styleMask:NSBorderlessWindowMask
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    [window setReleasedWhenClosed:NO];
    [window setTitle:@"Desktop"];
    [window setLevel:NSDesktopWindowLevel];
    [window setBackgroundColor:[NSColor colorWithCalibratedWhite:0.35 alpha:1.0]];
    [self setWindow:window];
  }
  return self;
}

@end
