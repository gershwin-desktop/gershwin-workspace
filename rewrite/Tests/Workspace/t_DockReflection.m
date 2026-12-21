/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The 3D Dock's reflection under each icon (S-DOCK-053, Q-B-0154): the
 * rectangle and fade as pure rules, and the cached strip measured in pixels. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWDockTile.m"
#import "Testing.h"

/* 40 points square: red above, blue in the bottom row of 4. */
static NSImage *TwoColours(void)
{
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(40, 40)] autorelease];
  [image lockFocus];
  [[NSColor redColor] set];
  NSRectFill(NSMakeRect(0, 0, 40, 40));
  [[NSColor blueColor] set];
  NSRectFill(NSMakeRect(0, 0, 40, 4));
  [image unlockFocus];
  return image;
}

/* The strip drawn over white in a view, as the Dock draws it; row 0 is the top.
 * A pixel's coverage is then what is missing of white in its red. */
static NSBitmapImageRep *Pixels(NSImage *strip)
{
  NSSize size = [strip size];
  NSRect frame = NSMakeRect(0, 0, size.width, size.height);
  NSWindow *window = [[[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:NSBorderlessWindowMask
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO] autorelease];
  NSView *view = [[[NSView alloc] initWithFrame:frame] autorelease];
  [[window contentView] addSubview:view];
  [view lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(frame);
  [strip drawInRect:frame fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:frame] autorelease];
  [view unlockFocus];
  return rep;
}

static CGFloat Coverage(NSBitmapImageRep *rep, NSInteger y)
{
  NSColor *c = [[rep colorAtX:20 y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return 1 - [c redComponent];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DOCK-053 the reflection rule")
  NSRect art = NSMakeRect(10, 20, 40, 40);
  PASS(NSEqualRects(GWDockReflectionRect(art, 0), NSMakeRect(10, 10, 40, 10)),
       "a quarter of the icon's height, just below it");
  PASS(NSEqualRects(GWDockReflectionRect(art, 16), NSMakeRect(10, 16, 40, 4)),
       "cut short where the bar ends");
  PASS(NSHeight(GWDockReflectionRect(art, 25)) == 0, "no room, no reflection");
  PASS(GWDockReflectionAlpha(0) > 0 && GWDockReflectionAlpha(0) < 1, "faint at the icon");
  PASS(GWDockReflectionAlpha(0.5) < GWDockReflectionAlpha(0.25), "fading with depth");
  PASS(GWDockReflectionAlpha(1) == 0 && GWDockReflectionAlpha(2) == 0, "gone at its far end");
  END_SET("S-DOCK-053 the reflection rule")

  START_SET("Q-B-0154 the reflection strip")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWDockTile *tile = [[[GWDockTile alloc] initWithKind:GWDockTileApplication name:@"A"
                                                  path:nil] autorelease];
  tile.image = TwoColours();
  NSImage *strip = [tile reflectionForPixels:40];
  PASS([strip size].width == 40 && [strip size].height == 10,
       "the strip is as wide as the art and a quarter as high");
  NSBitmapImageRep *rep = Pixels(strip);
  NSColor *top = [[rep colorAtX:20 y:0] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS([top blueComponent] > 0.95, "the row next to the icon is the icon's bottom row, mirrored");
  PASS(Coverage(rep, 0) > 0.2 && Coverage(rep, 0) < 0.5, "faint there");
  PASS(Coverage(rep, 8) < Coverage(rep, 0) - 0.1, "fading further down");
  PASS(Coverage(rep, 9) < 0.1, "all but gone at the far row");
  PASS([tile reflectionForPixels:40] == strip, "made once for a size");
  PASS([tile reflectionForPixels:48] != strip, "made again for another size");
  END_SET("Q-B-0154 the reflection strip")

  [pool release];
  return 0;
}
