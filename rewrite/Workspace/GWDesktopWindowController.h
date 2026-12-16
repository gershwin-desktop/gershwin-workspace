/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop: a screen-sized window at the desktop level, so session
 * tools see that the application is up.  It holds no items yet. */

#import <AppKit/AppKit.h>

@interface GWDesktopWindowController : NSWindowController
- (instancetype)init;
@end
