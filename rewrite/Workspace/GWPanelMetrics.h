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

/* The preferences window lays out each pane as a form, as Mail's does
 * (S-PREF-201): labels right-aligned in a column that ends at
 * GWPrefsLabelColumn (or further for a longer label), their controls in the
 * column beside it, pop-ups and sliders one width. */
static const CGFloat GWPrefsTopMargin = 15;
static const CGFloat GWPrefsSideMargin = 24;
static const CGFloat GWPrefsBottomMargin = 20;
static const CGFloat GWPrefsLabelColumn = 200;
static const CGFloat GWPrefsLabelGap = 8;
static const CGFloat GWPrefsPopUpWidth = 220;
/* Between rows, between the switches of one group, and before a group. */
static const CGFloat GWPrefsRowGap = 12;
static const CGFloat GWPrefsLineGap = 8;
static const CGFloat GWPrefsGroupGap = 16;
static const CGFloat GWPrefsCheckboxHeight = 18;
static const CGFloat GWPrefsFontSize = 13;
static const CGFloat GWPrefsNoteFontSize = 11;
/* A pane is never narrower than its two columns. */
static const CGFloat GWPrefsMinimumWidth =
    GWPrefsLabelColumn + GWPrefsLabelGap + GWPrefsPopUpWidth + GWPrefsSideMargin;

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
