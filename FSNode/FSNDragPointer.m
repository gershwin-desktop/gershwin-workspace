/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNDragPointer.h"
#import <GNUstepGUI/GSDisplayServer.h>

#include <math.h>

#ifndef _WIN32
#include <X11/Xcursor/Xcursor.h>
#include <X11/Xlib.h>
#endif

NSRect FSNDragPointerBadgeRect(NSSize size)
{
  /* Half the pointer, in its bottom right corner: below and
   * to the right of the arrow's body, where the classic badges sat. */
  CGFloat side = floor(size.width * 0.5);

  return NSMakeRect(size.width - side, size.height - side, side, side);
}

#ifndef _WIN32

/* The theme pointer as an image of its own pixels, with its hot spot.  The
 * size is the one libXcursor picks for the theme's arrow, so where the
 * backend shows the theme arrow at that size, the badged pointer matches it
 * pixel for pixel; on a scaled monitor the backend scales both. */
static NSImage *FSNThemePointerImage(NSPoint *hotSpot)
{
  Display *dpy = (Display *)[GSCurrentServer() serverDevice];
  XcursorImage *theme;
  NSBitmapImageRep *rep;
  NSImage *image;
  unsigned char *row;
  int x;
  int y;

  theme = XcursorLibraryLoadImage("left_ptr", XcursorGetTheme(dpy), XcursorGetDefaultSize(dpy));
  if (theme == NULL) {
    return nil;
  }

  rep = AUTORELEASE([[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                            pixelsWide:theme->width
                                                            pixelsHigh:theme->height
                                                         bitsPerSample:8
                                                       samplesPerPixel:4
                                                              hasAlpha:YES
                                                              isPlanar:NO
                                                        colorSpaceName:NSDeviceRGBColorSpace
                                                           bytesPerRow:theme->width * 4
                                                          bitsPerPixel:32]);
  /* Both are premultiplied; Xcursor packs a pixel as ARGB in one word. */
  for (y = 0; y < (int)theme->height; y++) {
    row = [rep bitmapData] + y * [rep bytesPerRow];
    for (x = 0; x < (int)theme->width; x++) {
      XcursorPixel p = theme->pixels[y * theme->width + x];

      row[x * 4] = (p >> 16) & 0xff;
      row[x * 4 + 1] = (p >> 8) & 0xff;
      row[x * 4 + 2] = p & 0xff;
      row[x * 4 + 3] = (p >> 24) & 0xff;
    }
  }

  image = AUTORELEASE([[NSImage alloc] initWithSize:[rep size]]);
  [image addRepresentation:rep];
  *hotSpot = NSMakePoint(theme->xhot, theme->yhot);
  XcursorImageDestroy(theme);
  return image;
}

/* The fills of the badges: a copy is green, a link black. */
static const CGFloat FSNCopyGreen[3] = { 0.18, 0.70, 0.27 };
static const CGFloat FSNLinkBlack[3] = { 0, 0, 0 };

/* What covers a point of the badge, in units of the badge's side counted
 * from its top left. */
typedef enum { FSNBadgeNothing, FSNBadgeRim, FSNBadgeFill, FSNBadgeGlyph } FSNBadgePart;

typedef FSNBadgePart (*FSNBadgeShape)(CGFloat x, CGFloat y);

/* A disc with a white rim that keeps it apart from the arrow it overlaps. */
static FSNBadgePart FSNBadgeDisc(CGFloat x, CGFloat y)
{
  CGFloat d = hypot(x - 0.5, y - 0.5);

  if (d > 0.5) {
    return FSNBadgeNothing;
  }
  return (d > 0.41) ? FSNBadgeRim : FSNBadgeFill;
}

/* A plus. */
static FSNBadgePart FSNCopyBadge(CGFloat x, CGFloat y)
{
  CGFloat dx = fabs(x - 0.5);
  CGFloat dy = fabs(y - 0.5);
  FSNBadgePart part = FSNBadgeDisc(x, y);

  if (part == FSNBadgeFill && ((dx <= 0.27 && dy <= 0.09) || (dx <= 0.09 && dy <= 0.27))) {
    return FSNBadgeGlyph;
  }
  return part;
}

/* An arrow bending up and to the right: what is dropped stays where it is
 * and is pointed to. */
static FSNBadgePart FSNLinkBadge(CGFloat x, CGFloat y)
{
  FSNBadgePart part = FSNBadgeDisc(x, y);
  /* The bend: a quarter of a ring, from its left to its top. */
  CGFloat bx = x - 0.54;
  CGFloat by = y - 0.72;
  BOOL onBend = (bx <= 0 && by <= 0 && fabs(hypot(bx, by) - 0.25) <= 0.1);
  /* The head, pointing right from the top of the bend. */
  BOOL onHead =
      (x >= 0.5 && y >= 0.22 + (x - 0.5) * (0.25 / 0.34) && y <= 0.72 - (x - 0.5) * (0.25 / 0.34));

  if (part == FSNBadgeFill && (onBend || onHead)) {
    return FSNBadgeGlyph;
  }
  return part;
}

/* Draws the badge of shape over the pixels of rep within badge (pixels from
 * the top left), each pixel covered as much as 4 x 4 samples of it are. */
static void FSNPaintBadge(NSBitmapImageRep *rep, NSRect badge, FSNBadgeShape shape,
                          const CGFloat fill[3])
{
  const int n = 4;
  int x;
  int y;

  for (y = (int)NSMinY(badge); y < (int)NSMaxY(badge); y++) {
    unsigned char *row = [rep bitmapData] + y * [rep bytesPerRow];

    for (x = (int)NSMinX(badge); x < (int)NSMaxX(badge); x++) {
      CGFloat rgb[3] = { 0, 0, 0 };
      CGFloat a = 0;
      unsigned char *px = row + x * 4;
      int i;
      int j;
      int k;

      for (j = 0; j < n; j++) {
        for (i = 0; i < n; i++) {
          CGFloat sx = (x + (i + 0.5) / n - NSMinX(badge)) / badge.size.width;
          CGFloat sy = (y + (j + 0.5) / n - NSMinY(badge)) / badge.size.height;
          FSNBadgePart part = shape(sx, sy);

          if (part == FSNBadgeNothing) {
            continue;
          }
          for (k = 0; k < 3; k++) {
            rgb[k] += (part == FSNBadgeFill) ? fill[k] : 1.0;
          }
          a += 1;
        }
      }
      if (a == 0) {
        continue;
      }
      /* The badge over the pointer, both premultiplied. */
      for (k = 0; k < 3; k++) {
        px[k] = (unsigned char)lrint(rgb[k] / (n * n) * 255 + px[k] * (1 - a / (n * n)));
      }
      px[3] = (unsigned char)lrint(a / (n * n) * 255 + px[3] * (1 - a / (n * n)));
    }
  }
}

/* The theme pointer with the badge of shape, filled with fill, at its
 * foot. */
static NSCursor *FSNBadgedPointer(FSNBadgeShape shape, const CGFloat fill[3])
{
  NSPoint hotSpot;
  NSImage *image = FSNThemePointerImage(&hotSpot);

  if (image == nil) {
    return nil;
  }
  FSNPaintBadge((NSBitmapImageRep *)[[image representations] objectAtIndex:0],
                FSNDragPointerBadgeRect([image size]), shape, fill);
  return [[NSCursor alloc] initWithImage:image hotSpot:hotSpot];
}

static NSCursor *FSNCopyPointer(void)
{
  static NSCursor *pointer = nil;

  if (pointer == nil) {
    pointer = FSNBadgedPointer(FSNCopyBadge, FSNCopyGreen);
  }
  return pointer;
}

static NSCursor *FSNLinkPointer(void)
{
  static NSCursor *pointer = nil;

  if (pointer == nil) {
    pointer = FSNBadgedPointer(FSNLinkBadge, FSNLinkBlack);
  }
  return pointer;
}

#else

/* Windows draws its own pointer, which cannot be read back to draw on;
 * GNUstep's drag cursors carry the badges there. */
static NSCursor *FSNCopyPointer(void)
{
  return [NSCursor dragCopyCursor];
}

static NSCursor *FSNLinkPointer(void)
{
  return [NSCursor dragLinkCursor];
}

#endif

NSCursor *FSNDragPointerForOperation(NSDragOperation operation)
{
  /* In the order a drop picks its operation: a view that allows several
   * does what the held keys ask for first. */
  if (operation & NSDragOperationMove) {
    return [NSCursor arrowCursor];
  }
  if (operation & NSDragOperationCopy) {
    return FSNCopyPointer();
  }
  if (operation & NSDragOperationLink) {
    return FSNLinkPointer();
  }
  return [NSCursor arrowCursor];
}
