/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where the desktop picture goes on a monitor for each stored style
 * (S-DESK-027). */

#include "GWDesktopBackground.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect monitor = NSMakeRect(0, 0, 1000, 600);

  START_SET("S-DESK-027 the stored style codes")
  PASS(GWBackgroundCenter == 0 && GWBackgroundFit == 1 && GWBackgroundTile == 2 &&
           GWBackgroundScale == 3,
       "0 center, 1 fit, 2 tile, 3 scale: stored values never change");
  END_SET("S-DESK-027 the stored style codes")

  START_SET("S-DESK-027 where the picture goes")
  NSSize small = NSMakeSize(200, 100);
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundCenter),
                    NSMakeRect(400, 250, 200, 100)),
       "center draws the picture at its own size in the middle");
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundFit), monitor),
       "fit stretches it over the whole monitor");
  PASS(NSEqualRects(GWBackgroundPictureRect(small, monitor, GWBackgroundTile),
                    NSMakeRect(0, 500, 200, 100)),
       "tile starts at the top left");
  NSRect scaled = GWBackgroundPictureRect(NSMakeSize(400, 100), monitor, GWBackgroundScale);
  PASS(NSEqualRects(scaled, NSMakeRect(0, 175, 1000, 250)),
       "scale makes it as large as fits with its aspect kept and centers it");
  NSRect tall = GWBackgroundPictureRect(NSMakeSize(100, 400), monitor, GWBackgroundScale);
  PASS(NSEqualRects(tall, NSMakeRect(425, 0, 150, 600)), "a tall picture is limited by the height");
  PASS(NSEqualRects(GWBackgroundPictureRect(NSMakeSize(1000, 600), monitor, GWBackgroundTile),
                    NSMakeRect(0, 0, 1000, 600)),
       "a picture not smaller than the monitor in both directions is centered, not tiled");
  PASS(NSEqualRects(GWBackgroundPictureRect(NSMakeSize(2000, 1200), monitor, GWBackgroundTile),
                    NSMakeRect(-500, -300, 2000, 1200)),
       "a larger picture is centered and cut at the edges");
  PASS(GWBackgroundPictureRect(small, monitor, GWBackgroundTile).origin.y > 0,
       "a picture smaller in one direction still tiles");
  PASS(NSIsEmptyRect(GWBackgroundPictureRect(NSZeroSize, monitor, GWBackgroundCenter)),
       "no picture size, no rectangle");
  END_SET("S-DESK-027 where the picture goes")

  [pool release];
  return 0;
}
