/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application's icon on the corner of a window miniature (S-DOCK-069).
 * It is a window of its own, above the Dock, because the window manager
 * paints the live miniature over whatever the Dock draws there. */

#import <AppKit/AppKit.h>

@interface GWDockBadge : NSObject
/* Shows image in rect (screen coordinates); the pointer goes through. */
- (void)showImage:(NSImage *)image inRect:(NSRect)rect;
- (void)hide;
@end
