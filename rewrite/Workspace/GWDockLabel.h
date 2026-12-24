/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The name label of a Dock tile (S-DOCK-056): a rounded box with a small
 * arrow at the tile, in a window that is never key or main, takes no
 * clicks and keeps a clear border, left out of the window manager's care
 * so it never draws a shadow around it (S-PLAT-313). */

#import <AppKit/AppKit.h>
#import <GWPlatform/GWGeometry.h>

@interface GWDockLabel : NSObject
@property (nonatomic, readonly) BOOL visible;
/* Shows text for the tile at tile (screen coordinates) of a Dock at edge,
 * kept inside screen; moves the label when it is up already. */
- (void)showText:(NSString *)text
         forTile:(NSRect)tile
            edge:(GWScreenEdge)edge
          screen:(NSRect)screen;
- (void)hide;
@end
