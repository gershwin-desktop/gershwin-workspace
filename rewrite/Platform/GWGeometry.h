/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Pure geometry of the platform layer: coordinate conversion, the primary
 * monitor rule, struts and the animation property.  No window system is
 * needed, so every rule here is tested without a display. */

#ifndef GW_GEOMETRY_H
#define GW_GEOMETRY_H

#import <Foundation/Foundation.h>

/* Which root edge a panel (the Dock) is attached to. */
typedef NS_ENUM(NSInteger, GWScreenEdge) {
  GWScreenEdgeTop,
  GWScreenEdgeBottom,
  GWScreenEdgeLeft,
  GWScreenEdgeRight
};

/* S-PLAT-202: between root coordinates (top left origin, Y down) and the
 * toolkit's (bottom left origin, Y up) of a root rootHeight tall.  It is
 * its own inverse. */
NSRect GWFlipRect(NSRect rect, CGFloat rootHeight);

/* The smallest rectangle of whole pixels that contains rect. */
NSRect GWRoundRectOutward(NSRect rect);

/* S-PLAT-202, S-PLAT-206: a rectangle in the toolkit's screen coordinates
 * (window frames, screen frames: device pixels, Y up) as root coordinates,
 * rounded to whole pixels.  rootHeight must be the server's current one. */
NSRect GWRootRectFromScreenRect(NSRect screenRect, CGFloat rootHeight);

/* The inverse of GWRootRectFromScreenRect, without rounding. */
NSRect GWScreenRectFromRootRect(NSRect rootRect, CGFloat rootHeight);

/* S-PLAT-206: rect with its place and size multiplied by factor (a factor
 * of zero or less counts as 1).  A layout in points is the toolkit's screen
 * divided by the scale; this is the one conversion between the two. */
NSRect GWScaledRect(NSRect rect, CGFloat factor);

/* S-PLAT-206: a rectangle of a view that fills a window, in points, as
 * the toolkit's screen coordinates, for a window whose frame (device
 * pixels) starts at windowOrigin; and a screen point back in that view. */
NSRect GWScreenRectFromViewRect(NSRect viewRect, NSPoint windowOrigin, CGFloat scale);
NSPoint GWViewPointFromScreenPoint(NSPoint screenPoint, NSPoint windowOrigin, CGFloat scale);

/* S-PLAT-206: the frame (device pixels, whole pixels) of a window along
 * edge of monitor (the toolkit's screen coordinates): start and length
 * along the edge, from its left or top end, and thickness across, all in
 * points.  The window touches the edge exactly whatever the scale. */
NSRect GWEdgeWindowFrame(NSRect monitor, GWScreenEdge edge, CGFloat start, CGFloat length,
                         CGFloat thickness, CGFloat scale);

/* S-PLAT-201: the index of the primary monitor among the lit monitors
 * (root coordinates), given the index of the RandR primary output among
 * them or -1.  -1 only for no monitors, where the whole screen is used. */
NSInteger GWPrimaryMonitorIndex(const NSRect *monitors, NSUInteger count, NSInteger randrPrimary);

/* S-PLAT-201: the part of a crtc (root coordinates) that the root of
 * rootSize holds, empty when none.  Some servers report a crtc larger than
 * the root (Xvfb on Arch: 1280 by 1024 on a 1024 by 768 root), and nothing
 * beyond the root can be shown. */
NSRect GWMonitorRectOnRoot(NSRect crtc, NSSize rootSize);

/* S-PLAT-103: the twelve values of _NET_WM_STRUT_PARTIAL (the first four
 * are _NET_WM_STRUT) that reserve exactly barRect (root coordinates) at
 * edge of a root of rootSize.  Measured from the root edge, limited to the
 * bar's own extent, so a monitor that does not reach the root edge keeps
 * its neighbours' space. */
void GWStrutForBar(NSRect barRect, NSSize rootSize, GWScreenEdge edge, long strut[12]);

/* S-VIEW-329: the geometry a folder's window is stored with, measured on
 * Finder 10.6.8 (evidence E7, E30).  The record is in points; frames in this
 * application are device pixels, so every conversion takes the scale factor
 * (a value of zero or less counts as 1).  Results are whole numbers: whole
 * points for the record, whole pixels for the content rectangle, so a trip
 * through the record settles after one round and then never drifts.
 *
 * The content rectangle is the window without title bar and border, origin
 * bottom left of the screen, y up, in pixels.  The `bwsp` `WindowBounds`
 * rectangle has the same origin and width, and is 22 points taller: the
 * height of Finder's own title bar, a constant of the format that has
 * nothing to do with the title bar of this window manager.  The legacy
 * `fwi0` rectangle and the folder's FinderInfo `frRect` (top, left, bottom,
 * right) name the same content rectangle counted from the top of the
 * screen, y down; they are passed as origin (left, top) and size, in
 * points, and screenHeight is the screen's height in pixels. */
extern const CGFloat GWStoredTitleBarHeight;

NSRect GWContentRectFromStoredBounds(NSRect stored, CGFloat scale);
NSRect GWStoredBoundsFromContentRect(NSRect content, CGFloat scale);
NSRect GWContentRectFromLegacyRect(NSRect legacy, CGFloat screenHeight, CGFloat scale);
NSRect GWLegacyRectFromContentRect(NSRect content, CGFloat screenHeight, CGFloat scale);

/* S-PLAT-309: the nine values of the birth animation property: the source
 * rectangle (at least 16 by 16, grown about its centre), the target
 * rectangle, both x, y, width, height in root pixels, and the type.  The
 * values are longs because Xlib reads 32-bit property data from long
 * elements. */
void GWBirthAnimationValues(NSRect source, NSRect target, long type, long values[9]);

/* S-PLAT-310: the five values of the close animation message: the type
 * (0 shrinks into target, 2 is a plain fade, which an empty target asks
 * for) and the target rectangle in root pixels, zero for a fade.  The
 * window manager reads them in this order. */
void GWCloseAnimationValues(NSRect target, long values[5]);

/* S-PLAT-402: whether the Dock should read the pointer every frame.  It
 * does while the pointer is within nearDistance of the bar, and also
 * further away while it moves faster than about 1000 pixels per second
 * towards it, since it may arrive before the next slow reading. */
BOOL GWPointerIsNearBar(NSRect barRect, NSPoint pointer, NSPoint previous, NSTimeInterval elapsed,
                        CGFloat nearDistance);

/* The bound of S-PLAT-402, in pixels per second. */
extern const CGFloat GWPointerApproachSpeed;

#endif
