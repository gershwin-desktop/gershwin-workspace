/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A frame of the flight to the Trash keeps the icons' soft edges under a
 * compositor, which blends them with what lies beneath. Flattened onto
 * white instead, the icons flew to the Trash on a white square. Without a
 * compositor the window is cut to a shape, and every pixel is either shown
 * or not. Either way a clear border goes around the icons, so a compositor
 * does not take the window for an opaque rectangle and draw a shadow
 * around it. */

#include "../../Workspace/GWTrashFlight.m"
#include "../../Workspace/GWTrashFlightPath.m"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* An icon that is black at opacity alpha all over: at half opacity like the
 * soft shadow around a document icon, opaque like a page filling its
 * square. */
static NSImage *blackIcon(CGFloat alpha)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:16
                                                                   pixelsHigh:16
                                                                bitsPerSample:8
                                                              samplesPerPixel:4
                                                                     hasAlpha:YES
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0] autorelease];
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(16, 16)] autorelease];
  NSInteger x;
  NSInteger y;

  for (y = 0; y < 16; y++) {
    for (x = 0; x < 16; x++) {
      [rep setColor:[NSColor colorWithDeviceRed:0 green:0 blue:0 alpha:alpha] atX:x y:y];
    }
  }
  [image addRepresentation:rep];
  return image;
}

/* How many pixels within margin pixels of the frame's edge show anything. */
static NSUInteger shownNearEdge(NSImage *frame, NSInteger margin)
{
  NSBitmapImageRep *rep = (NSBitmapImageRep *)[[frame representations] objectAtIndex:0];
  NSInteger w = [rep pixelsWide];
  NSInteger h = [rep pixelsHigh];
  NSUInteger shown = 0;
  NSInteger x;
  NSInteger y;

  for (y = 0; y < h; y++) {
    for (x = 0; x < w; x++) {
      if (x >= margin && x < w - margin && y >= margin && y < h - margin) {
        continue;
      }
      if ([[rep colorAtX:x y:y] alphaComponent] > 0.0) {
        shown++;
      }
    }
  }
  return shown;
}

/* The color in the middle of a frame. */
static NSColor *middleOf(NSImage *frame)
{
  NSBitmapImageRep *rep = (NSBitmapImageRep *)[[frame representations] objectAtIndex:0];

  return [[rep colorAtX:[rep pixelsWide] / 2
                      y:[rep pixelsHigh] / 2] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *rects = [NSArray arrayWithObject:[NSValue valueWithRect:NSMakeRect(100, 200, 16, 16)]];
  NSArray *images = [NSArray arrayWithObject:blackIcon(0.5)];
  NSArray *opaque = [NSArray arrayWithObject:blackIcon(1.0)];
  NSRect covered = NSMakeRect(100, 200, 16, 16);
  NSColor *composited;
  NSColor *shaped;

  [NSApplication sharedApplication];

  composited = middleOf(GWTrashFlightFrameImage(rects, images, covered, 1.0, YES));
  PASS(fabs([composited alphaComponent] - 0.5) < 0.05,
       "composited, a half opaque pixel stays half opaque (alpha %.2f)",
       [composited alphaComponent]);
  PASS([composited redComponent] < 0.1, "and is not lightened toward white (red %.2f)",
       [composited redComponent]);

  shaped = middleOf(GWTrashFlightFrameImage(rects, images, covered, 1.0, NO));
  PASS([shaped alphaComponent] == 0.0 || [shaped alphaComponent] == 1.0,
       "cut to a shape, a pixel is either shown or not (alpha %.2f)", [shaped alphaComponent]);

  PASS(NSEqualRects(GWTrashFlightFrameRect(covered),
                    NSInsetRect(covered, -FSNDragImageMargin, -FSNDragImageMargin)),
       "a frame covers the icons and a border around them");
  PASS(NSEqualSizes([GWTrashFlightFrameImage(rects, images, covered, 2.0, YES) size],
                    GWTrashFlightFrameRect(covered).size),
       "and is as many points big as that");
  PASS(shownNearEdge(GWTrashFlightFrameImage(rects, opaque, covered, 1.0, YES),
                     (NSInteger)FSNDragImageMargin) == 0,
       "composited, nothing shows within the border");
  PASS(shownNearEdge(GWTrashFlightFrameImage(rects, opaque, covered, 1.0, NO),
                     (NSInteger)FSNDragImageMargin) == 0,
       "cut to a shape, nothing shows within the border");

  [pool release];
  return 0;
}
