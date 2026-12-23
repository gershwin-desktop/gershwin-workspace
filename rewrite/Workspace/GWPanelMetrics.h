/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* UI metrics shared by the small panels (Rewind, Run, Go to Folder, the
 * operation questions). A panel keeps its own constant only where its value
 * differs on purpose, such as the button width. */

#import <AppKit/AppKit.h>

static const CGFloat GWPanelMargin = 20;
static const CGFloat GWPanelGap = 12;
static const CGFloat GWPanelFieldHeight = 22;
static const CGFloat GWPanelButtonHeight = 24;
static const CGFloat GWPanelMinimumButtonWidth = 72;

/* A small question panel opens centred near the top of the screen, under the menu bar, where the
 * progress window also opens (S-DESK-048, S-NET-201, S-OPS-202). */
static const CGFloat GWPanelBelowMenuBar = 14;
static const CGFloat GWPanelMenuBarHeight = 22;

/* The screen and the frame are device pixels, the distances points
 * (S-PLAT-206). */
static inline void GWPlacePanelBelowMenuBar(NSWindow *panel)
{
  NSRect screen = [[NSScreen mainScreen] frame];
  NSRect frame = [panel frame];
  CGFloat below = (GWPanelMenuBarHeight + GWPanelBelowMenuBar) * [panel userSpaceScaleFactor];
  [panel setFrameOrigin:NSMakePoint(floor(NSMidX(screen) - NSWidth(frame) / 2),
                                    round(NSMaxY(screen) - below - NSHeight(frame)))];
}
