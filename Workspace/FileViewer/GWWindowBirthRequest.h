/* GWWindowBirthRequest.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_WINDOW_BIRTH_REQUEST_H
#define GW_WINDOW_BIRTH_REQUEST_H

#import <Foundation/Foundation.h>

/* Where the next folder window grows from: the screen rect of the icon the
 * user opened. It belongs to one open request only. Before it was a rect
 * plus a flag that only the making of a window cleared, so an open that
 * found its window already there left the rect behind, and the next window
 * made for anything else grew out of that old icon.
 *
 * States: Empty, Armed.
 * Transitions:
 *   Arm (a rect)            any -> Armed (the newer icon wins)
 *   Arm (NSZeroRect)        no change (no icon found: nothing to grow from)
 *   Take                    Armed -> Empty, giving the rect; Empty stays
 *   Drop                    any -> Empty (the request is over)
 *
 * Foundation-only so the table can be walked headless
 * (t_GWWindowBirthRequest). */

typedef enum {
  GWWindowBirthEmpty = 0,
  GWWindowBirthArmed
} GWWindowBirthState;

typedef struct {
  GWWindowBirthState state;
  NSRect rect;
} GWWindowBirthRequest;

/* The smallest source the window manager draws a growing window from: a
 * zero-height list row would otherwise give it nothing to scale. */
#define GW_WINDOW_BIRTH_MIN_SIDE 16

static inline void
GWWindowBirthArm(GWWindowBirthRequest *request, NSRect rect)
{
  if (NSEqualRects(rect, NSZeroRect)) {
    return;
  }
  request->state = GWWindowBirthArmed;
  request->rect = rect;
}

static inline BOOL
GWWindowBirthTake(GWWindowBirthRequest *request, NSRect *rect)
{
  if (request->state != GWWindowBirthArmed) {
    return NO;
  }
  *rect = request->rect;
  if (rect->size.width < GW_WINDOW_BIRTH_MIN_SIDE) {
    rect->size.width = GW_WINDOW_BIRTH_MIN_SIDE;
  }
  if (rect->size.height < GW_WINDOW_BIRTH_MIN_SIDE) {
    rect->size.height = GW_WINDOW_BIRTH_MIN_SIDE;
  }
  request->state = GWWindowBirthEmpty;
  request->rect = NSZeroRect;
  return YES;
}

static inline void
GWWindowBirthDrop(GWWindowBirthRequest *request)
{
  request->state = GWWindowBirthEmpty;
  request->rect = NSZeroRect;
}

#endif
