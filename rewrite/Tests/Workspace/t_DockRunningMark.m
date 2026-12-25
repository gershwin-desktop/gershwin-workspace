/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The running mark of a Dock tile (S-DOCK-059): drawn offscreen at scale 1
 * and 1.5 for a Dock at the bottom, on the left and on the right, and
 * measured.  The figures are those the earlier Workspace shows, read off
 * its screen: a sunken box 4 by 2 pixels at scale 1 and 5 by 3 at 1.5,
 * dark on its top and left, light on its bottom and right, 2 and 4 pixels
 * from the screen edge, centred on the tile. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWDockRunningMark.m"
#import "Testing.h"

/* The box of what is not the background, in pixels from the bitmap's
 * bottom left, with its darkest and lightest brightness and where they are. */
typedef struct {
  NSInteger minX, minY, maxX, maxY;
  CGFloat darkest, lightest;
  NSInteger darkX, darkY, lightX, lightY;
} Ink;

static CGFloat Brightness(NSColor *color)
{
  return ([color redComponent] + [color greenComponent] + [color blueComponent]) / 3;
}

/* The mark of a tile of cell (points) on edge, drawn at scale into a view
 * of size points over magenta, which no part of the mark has. */
static Ink Draw(NSView *view, NSRect cell, NSInteger edge, CGFloat scale)
{
  Ink ink = { NSIntegerMax, NSIntegerMax, -1, -1, 2, -1, 0, 0, 0, 0 };
  [view lockFocus];
  [[NSColor magentaColor] set];
  NSRectFill([view bounds]);
  /* The Dock's window draws in points that the toolkit makes pixels; the
   * view here is in pixels, so the test scales as the window would. */
  [NSGraphicsContext saveGraphicsState];
  NSAffineTransform *transform = [NSAffineTransform transform];
  [transform scaleBy:scale];
  [transform concat];
  GWDockDrawRunningMark(GWDockRunningMarkRect(cell, edge, scale), scale, nil);
  [NSGraphicsContext restoreGraphicsState];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  NSInteger high = [rep pixelsHigh];
  for (NSInteger row = 0; row < high; row++) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
      NSColor *c = [[rep colorAtX:x y:row] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      if ([c redComponent] > 0.95 && [c greenComponent] < 0.05 && [c blueComponent] > 0.95) {
        continue;
      }
      NSInteger y = high - 1 - row;
      ink.minX = MIN(ink.minX, x);
      ink.maxX = MAX(ink.maxX, x);
      ink.minY = MIN(ink.minY, y);
      ink.maxY = MAX(ink.maxY, y);
      CGFloat b = Brightness(c);
      if (b < ink.darkest) {
        ink.darkest = b;
        ink.darkX = x;
        ink.darkY = y;
      }
      if (b > ink.lightest) {
        ink.lightest = b;
        ink.lightX = x;
        ink.lightY = y;
      }
    }
  }
  NSLog(@"scale %.1f edge %ld: x %ld-%ld y %ld-%ld darkest %.2f at %ld,%ld lightest %.2f at "
        @"%ld,%ld",
        scale, (long)edge, (long)ink.minX, (long)ink.maxX, (long)ink.minY, (long)ink.maxY,
        ink.darkest, (long)ink.darkX, (long)ink.darkY, ink.lightest, (long)ink.lightX,
        (long)ink.lightY);
  return ink;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DOCK-059 the running mark is the earlier Workspace's")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
  [[window contentView] addSubview:view];
  CGFloat scales[2] = { 1, 1.5 };
  NSInteger along[2] = { 4, 5 }, across[2] = { 2, 3 }, gap[2] = { 2, 4 };
  for (int i = 0; i < 2; i++) {
    CGFloat s = scales[i];
    /* A tile of 64 points at a fractional place, as tiles lie on a bar. */
    NSRect cell = NSMakeRect(20.4, 0, 64, 64);
    Ink ink = Draw(view, cell, GWScreenEdgeBottom, s);
    PASS(ink.maxX - ink.minX + 1 == along[i] && ink.maxY - ink.minY + 1 == across[i],
         "at scale %.1f under the tile it is %ld by %ld pixels", s, (long)along[i],
         (long)across[i]);
    PASS(ink.minY == gap[i], "at scale %.1f it is %ld pixels above the screen edge", s,
         (long)gap[i]);
    CGFloat centre = (ink.minX + ink.maxX + 1) / 2.0;
    PASS(fabs(centre - NSMidX(cell) * s) <= 1, "at scale %.1f it is centred on the tile", s);
    PASS(ink.darkest < 0.1 && ink.lightest > 0.9,
         "at scale %.1f it is black and white, as bright as the earlier one", s);
    PASS(ink.darkY > ink.lightY || ink.darkX < ink.lightX,
         "at scale %.1f it is dark at the top left and light at the bottom right: sunken", s);

    NSRect side = NSMakeRect(0, 30.6, 64, 64);
    ink = Draw(view, side, GWScreenEdgeLeft, s);
    PASS(ink.maxX - ink.minX + 1 == across[i] && ink.maxY - ink.minY + 1 == along[i] &&
             ink.minX == gap[i],
         "at scale %.1f on the left it stands upright, %ld pixels from the edge", s, (long)gap[i]);
    PASS(fabs((ink.minY + ink.maxY + 1) / 2.0 - NSMidY(side) * s) <= 1,
         "at scale %.1f on the left it is centred beside the tile", s);
    PASS(ink.darkest < 0.1 && ink.lightest > 0.9 &&
             (ink.darkY > ink.lightY || ink.darkX < ink.lightX),
         "at scale %.1f on the left it is sunken in the same light", s);
    NSRect right = NSMakeRect(200 / s - 64, 30.6, 64, 64);
    ink = Draw(view, right, GWScreenEdgeRight, s);
    PASS(ink.maxX - ink.minX + 1 == across[i] && ink.maxY - ink.minY + 1 == along[i] &&
             (NSInteger)round(NSMaxX(right) * s) - 1 - ink.maxX == gap[i],
         "at scale %.1f on the right it stands upright, %ld pixels from the edge", s, (long)gap[i]);
  }
  [window release];
  END_SET("S-DOCK-059 the running mark is the earlier Workspace's")
  [pool release];
  return 0;
}
