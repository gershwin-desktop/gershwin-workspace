/* GWFunctions.h
 *  
 * Copyright (C) 2003-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: August 2001
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#ifndef FUNCTIONS_H
#define FUNCTIONS_H

#include "config.h"

@class NSString;
@class NSMenuItem;


#ifndef MAKE_LABEL
#define MAKE_LABEL(label, rect, str, align, release, view) { \
label = [[NSTextField alloc] initWithFrame: rect];	\
[label setFont: [NSFont systemFontOfSize: 12]]; \
if (align == 'c') [label setAlignment: NSCenterTextAlignment]; \
else if (align == 'r') [label setAlignment: NSRightTextAlignment]; \
else [label setAlignment: NSLeftTextAlignment]; \
[label setBackgroundColor: [NSColor windowBackgroundColor]]; \
[label setBezeled: NO]; \
[label setEditable: NO]; \
[label setSelectable: NO]; \
if (str) [label setStringValue: str]; \
[view addSubview: label]; \
if (release) RELEASE (label); \
}
#endif


#ifndef STROKE_LINE
#define STROKE_LINE(c, x1, y1, x2, y2) { \
[[NSColor c] set]; \
[NSBezierPath strokeLineFromPoint: NSMakePoint(x1, y1) \
toPoint: NSMakePoint(x2, y2)]; \
}
#endif

#ifndef ICONCENTER
#define ICONCENTER(v, i, p) \
{ \
  NSSize ss = [v bounds].size; \
  NSSize is = [i size]; \
  p = NSMakePoint((ss.width - is.width) / 2, (ss.height - is.height) / 2); \
}
#endif

#ifndef ICNMAX
#define ICNMAX 48
#endif


/* The content rect a folder window with no place of its own opens in (see
 * GWCascadedWindowRect), among the windows otherwins.  proposedRect's size
 * is in pixels, scale the window's user space scale factor. */
NSRect rectForWindow(NSArray *otherwins, NSRect proposedRect, CGFloat scale);

/* The frame of a window whose content area covers the given rect in screen
 * pixels, the unit X reports and viewer geometry is kept in. */
NSRect frameRectForScreenContentRect(NSWindow *window, NSRect content);

/* A viewer's stored content rect (screen pixels) fitted, with the window's
 * title bar, into the work area the window manager keeps windows in: one
 * that does not fit it shrinks by its own rule, and the window then fights
 * it for its size.  A folder's window can have been stored on a larger
 * screen. */
NSRect contentRectFittingWorkArea(NSWindow *window, NSRect content);

void GWProcessStartupRunLoop(NSTimeInterval delay);

/* Whether to go on opening count items: asks first when there are many. */
BOOL GWConfirmOpeningCount(NSUInteger count);

/* Whether every one of nodes (FSNodes) can be opened with an application
 * the user picks: plain files and packages that are not applications. */
BOOL GWNodesCanOpenWith(NSArray *nodes);

#endif
