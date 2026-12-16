/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Dock art fills its tile by its visible part (S-DOCK-054, T-039). */

#import "../Platform/ApplicationTestSupport.h"
#include "GWDockTile.m"
#import "Testing.h"

/* A 40 point image, transparent but for an opaque block. */
static NSImage *Block(NSRect block)
{
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(40, 40)] autorelease];
  [image lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, 40, 40), NSCompositeCopy);
  [[NSColor redColor] set];
  NSRectFill(block);
  [image unlockFocus];
  return image;
}

static BOOL Near(NSRect a, NSRect b, CGFloat slack)
{
  return fabs(NSMinX(a) - NSMinX(b)) <= slack && fabs(NSMinY(a) - NSMinY(b)) <= slack &&
         fabs(NSWidth(a) - NSWidth(b)) <= slack && fabs(NSHeight(a) - NSHeight(b)) <= slack;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-DOCK-054 the art box")
  /* Drawing needs the application, and so a display: a private one. */
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSRect fraction = GWOpaqueFractionOfImage(Block(NSMakeRect(10, 5, 20, 20)));
  PASS(Near(fraction, NSMakeRect(0.25, 0.125, 0.5, 0.5), 0.04),
       "the visible part is found, measured from the bottom left");
  PASS(NSEqualRects(GWOpaqueFractionOfImage(Block(NSMakeRect(0, 0, 40, 40))),
                    NSMakeRect(0, 0, 1, 1)),
       "a full image is all art");
  PASS(NSEqualRects(GWOpaqueFractionOfImage(nil), NSMakeRect(0, 0, 1, 1)),
       "no image measures as all art");
  PASS(NSEqualRects(GWDockArtRect(NSMakeSize(20, 10), NSMakeRect(8, 8, 48, 48)),
                    NSMakeRect(8, 20, 48, 24)),
       "the larger side fills the box, centred");
  GWDockTile *tile = [[[GWDockTile alloc] initWithKind:GWDockTileApplication name:@"A"
                                                  path:nil] autorelease];
  tile.image = Block(NSMakeRect(10, 5, 20, 20));
  PASS(Near(tile.artFraction, fraction, 0.001), "a tile measures its image when it gets it");
  END_SET("S-DOCK-054 the art box")

  [pool release];
  return 0;
}
