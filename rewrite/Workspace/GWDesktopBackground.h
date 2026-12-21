/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop's background (Desktop.md 1.5): a colour, or a picture over a
 * colour, rendered once per monitor and drawn 1:1 (S-DESK-027,
 * S-DESK-028).  Pure functions, so the drawing is tested without the
 * desktop (T-039). */

#import <AppKit/AppKit.h>

/* The stored background codes of `imagestyle` (S-DESK-027). */
typedef NS_ENUM(NSInteger, GWBackgroundStyle) {
  GWBackgroundCenter = 0,
  GWBackgroundFit = 1,
  GWBackgroundTile = 2,
  GWBackgroundScale = 3
};

/* Where the picture of one monitor goes, in the monitor's own points, for
 * a picture of imageSize points (S-DESK-027).  Tiling answers the first
 * tile; a picture not smaller than the monitor is centred instead. */
NSRect GWBackgroundPictureRect(NSSize imageSize, NSRect monitor, GWBackgroundStyle style);

/* The colour of a stored `backcolor` record (red, green, blue, alpha; a
 * missing alpha is opaque) and the record of a colour: the one conversion
 * of the desktop and of the Preferences window (S-DESK-029). */
NSColor *GWBackgroundColorFromRecord(NSDictionary *record);
NSDictionary *GWBackgroundRecordFromColor(NSColor *color);

/* The picture in a layout the drawing backend takes without converting
 * every pixel, or the picture itself when it already is one. */
NSImage *GWDrawablePicture(NSImage *picture);

/* The colour and the picture (pictureSize points, nil for none) composed
 * for one monitor of monitorSize points. */
NSImage *GWBackgroundRendering(NSImage *picture, NSSize pictureSize, NSColor *color,
                               NSSize monitorSize, GWBackgroundStyle style);

/* Draws a rendering into monitor in the focused view, upright whether the
 * view is flipped or not: the rendering is a cached image, which the
 * toolkit would otherwise draw upside down into a flipped view. */
void GWDrawBackgroundRendering(NSImage *rendering, NSRect monitor);
