/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The pointer of a drag that would copy or link is the pointer of the user's
 * cursor theme, the one a move shows, with a badge added at its foot.  It
 * keeps that pointer's size, hot spot and every pixel away from the badge,
 * so the pointer does not change shape when a key is pressed mid-drag. */

#import "FSNDragPointer.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xcursor/Xcursor.h>
#include <X11/Xlib.h>

/* The theme pointer's pixel at x, y from the top left, premultiplied ARGB. */
static uint32_t themePixel(XcursorImage *theme, int x, int y)
{
  return theme->pixels[y * theme->width + x];
}

/* The pointer image's pixel at x, y from the top left, as premultiplied ARGB. */
static uint32_t pointerPixel(NSBitmapImageRep *rep, int x, int y)
{
  unsigned char *p = [rep bitmapData] + y * [rep bytesPerRow] + x * 4;

  return ((uint32_t)p[3] << 24) | ((uint32_t)p[0] << 16) | ((uint32_t)p[1] << 8) | p[2];
}

/* How many pixels differ from the theme pointer within, and outside of, the
 * square of the badge's bounds. */
static void compareWithTheme(NSCursor *cursor, XcursorImage *theme, NSRect badge, int *inside,
                             int *outside)
{
  NSBitmapImageRep *rep = (NSBitmapImageRep *)[[[cursor image] representations] objectAtIndex:0];
  int x;
  int y;

  *inside = 0;
  *outside = 0;
  for (y = 0; y < (int)theme->height; y++) {
    for (x = 0; x < (int)theme->width; x++) {
      if (pointerPixel(rep, x, y) != themePixel(theme, x, y)) {
        if (NSPointInRect(NSMakePoint(x + 0.5, y + 0.5), badge)) {
          (*inside)++;
        }
        else {
          (*outside)++;
        }
      }
    }
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Display *dpy;
  XcursorImage *theme;
  NSCursor *copy;
  NSCursor *link;
  NSRect badge;
  int inside;
  int outside;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  dpy = (Display *)[GSCurrentServer() serverDevice];
  theme = XcursorLibraryLoadImage("left_ptr", XcursorGetTheme(dpy), XcursorGetDefaultSize(dpy));
  if (theme == NULL) {
    printf("no cursor theme, skipping\n");
    [arp release];
    return 0;
  }

  PASS([FSNDragPointerForOperation(NSDragOperationMove) isEqual:[NSCursor arrowCursor]],
       "a move shows the theme's own pointer");
  PASS([FSNDragPointerForOperation(NSDragOperationNone) isEqual:[NSCursor arrowCursor]],
       "and so does a drop that is not possible");

  copy = FSNDragPointerForOperation(NSDragOperationCopy);
  link = FSNDragPointerForOperation(NSDragOperationLink);
  PASS(copy != nil && link != nil && copy != link, "a copy and a link have pointers of their own");
  PASS(FSNDragPointerForOperation(NSDragOperationCopy) == copy, "made once and kept");

  PASS(NSEqualSizes([[copy image] size], NSMakeSize(theme->width, theme->height)),
       "the pointer is as large as the theme's");
  PASS(NSEqualPoints([copy hotSpot], NSMakePoint(theme->xhot, theme->yhot)),
       "and points with the same tip");

  badge = FSNDragPointerBadgeRect(NSMakeSize(theme->width, theme->height));
  PASS(NSMaxX(badge) <= theme->width && NSMaxY(badge) <= theme->height &&
           NSMinX(badge) > theme->xhot && NSMinY(badge) > theme->yhot,
       "the badge sits at the foot of the pointer, away from its tip");

  compareWithTheme(copy, theme, badge, &inside, &outside);
  PASS(outside == 0, "away from the badge, the copy pointer is the theme's pointer");
  PASS(inside > 0, "and the badge is drawn on it");

  compareWithTheme(link, theme, badge, &inside, &outside);
  PASS(outside == 0, "away from the badge, the link pointer is the theme's pointer");
  PASS(inside > 0, "and the badge is drawn on it");

  XcursorImageDestroy(theme);
  [arp release];
  return 0;
}
