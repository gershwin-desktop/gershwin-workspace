/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* BounceSupport.h - reading the bounce of a Dock tile off the screen
 * (S-DOCK-022): the tile's picture is grabbed again and again and compared
 * with the tile at rest, shifted up by every height, so nothing but what a
 * user sees is measured.  Shared by the tests that launch programs. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import <X11/Xatom.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>

/* Pixels above the tile that are grabbed too, for the icon in the air. */
#define LBAbove 48

typedef struct
{
  int x, y, w, h;
} LBRegion;

/* A window that goes away between two requests is no error of the test. */
static inline int LBIgnoreErrors(Display *d, XErrorEvent *e)
{
  return 0;
}

static inline double LBNow(void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

/* The grey levels of the region, one byte a pixel; nil when it could not be
 * read. */
static inline NSData *LBGrab(Display *d, LBRegion r)
{
  XImage *image = XGetImage(d, DefaultRootWindow(d), r.x, r.y, r.w, r.h, AllPlanes, ZPixmap);
  NSMutableData *grey;
  unsigned char *bytes;
  int i, j;

  if (image == NULL)
    {
      return nil;
    }
  grey = [NSMutableData dataWithLength: r.w * r.h];
  bytes = [grey mutableBytes];
  for (j = 0; j < r.h; j++)
    {
      for (i = 0; i < r.w; i++)
        {
          unsigned long p = XGetPixel(image, i, j);

          bytes[j * r.w + i] = (((p >> 16) & 255) * 3 + ((p >> 8) & 255) * 6 + (p & 255)) / 10;
        }
    }
  XDestroyImage(image);
  return grey;
}

/* How many pixels the icon in frame stands above where it is in rest: the
 * shift of the upper part of the tile (above the running dot) that matches
 * best, 0 when no shift matches clearly better than none. */
static inline int LBLift(NSData *frame, NSData *rest, LBRegion r, int tile)
{
  const unsigned char *f = [frame bytes];
  const unsigned char *g = [rest bytes];
  int top = LBAbove + tile / 8;
  int bottom = LBAbove + tile * 5 / 8;
  int left = r.w / 2 - tile / 3;
  int right = r.w / 2 + tile / 3;
  double none = 0, best = -1;
  int lift = 0, s, i, j;

  for (s = 0; s <= LBAbove - 2; s++)
    {
      double sum = 0;

      for (j = top; j < bottom; j++)
        {
          for (i = left; i < right; i++)
            {
              sum += abs((int)f[(j - s) * r.w + i] - (int)g[j * r.w + i]);
            }
        }
      if (s == 0)
        {
          none = sum;
        }
      if (best < 0 || sum < best)
        {
          best = sum;
          lift = s;
        }
    }
  return best < none * 0.6 ? lift : 0;
}

/* Whether a program whose windows are of the instance name shows one on
 * the screen: read from the window manager's list in this process, as a
 * helper program would stall the grabs for longer than a hop. */
static inline BOOL LBShown(Display *d, NSString *name)
{
  Atom list = XInternAtom(d, "_NET_CLIENT_LIST", False);
  Atom type;
  int format;
  unsigned long count = 0, after = 0, i;
  unsigned char *data = NULL;
  BOOL shown = NO;

  if (XGetWindowProperty(d, DefaultRootWindow(d), list, 0, 4096, False, XA_WINDOW, &type,
                         &format, &count, &after, &data) != Success || data == NULL)
    {
      return NO;
    }
  for (i = 0; i < count && !shown; i++)
    {
      Window w = ((Window *)data)[i];
      XClassHint hint = { NULL, NULL };
      XWindowAttributes attributes;

      if (XGetClassHint(d, w, &hint))
        {
          shown = hint.res_name != NULL && strcmp(hint.res_name, [name UTF8String]) == 0
            && XGetWindowAttributes(d, w, &attributes) && attributes.map_state == IsViewable;
          if (hint.res_name != NULL)
            {
              XFree(hint.res_name);
            }
          if (hint.res_class != NULL)
            {
              XFree(hint.res_class);
            }
        }
    }
  XFree(data);
  return shown;
}

/* A hop rises 17 points of a 64 point tile; a fifth of the tile is asked
 * of the highest lift seen, as on a loaded machine the Dock may draw only
 * every tenth of a second, and then the highest frame of the arc is about
 * 15 points up (14 and 15 on Arch and Debian at ef9d95e0 and 60efffc9). */

/* Watches the tile from just after a launch request was made: the highest
 * lift before the window showed and up to a hop after, and the highest
 * lift from a second after it showed for one and a half seconds. */
static inline BOOL LBWatch(Display *d, LBRegion r, int tile, NSData *rest, NSString *name,
                    int *during, int *after)
{
  double start = LBNow(), shown = 0, lastLook = 0;

  *during = 0;
  *after = 0;
  while (LBNow() - start < 30)
    {
      double now = LBNow();
      NSData *frame = LBGrab(d, r);
      int lift = frame != nil ? LBLift(frame, rest, r, tile) : 0;

      if (shown == 0 || now < shown + 0.4)
        {
          *during = MAX(*during, lift);
        }
      else if (now > shown + 1.0)
        {
          *after = MAX(*after, lift);
        }
      if (shown > 0 && now > shown + 2.5)
        {
          return YES;
        }
      if (shown == 0 && now - lastLook > 0.1)
        {
          lastLook = now;
          if (LBShown(d, name))
            {
              shown = LBNow();
            }
        }
      usleep(5000);
    }
  return NO;
}

/* The tile in frame (protocol coordinates, origin bottom left, of a screen
 * height high) at rest, with the pointer away from the Dock. */
static inline NSData *LBRestOfFrame(Display *d, NSRect frame, int height, LBRegion *r, int *tile)
{
  *tile = (int)NSHeight(frame);
  r->x = (int)NSMinX(frame);
  r->w = (int)NSWidth(frame);
  r->y = height - (int)NSMaxY(frame) - LBAbove;
  r->h = (int)NSHeight(frame) + LBAbove;
  if (r->y < 0 || r->w <= 0)
    {
      return nil;
    }
  return LBGrab(d, *r);
}
