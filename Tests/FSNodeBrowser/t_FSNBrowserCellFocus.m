/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNBrowserCellFocus - the item the keys move from is shown by its
 * colored plate alone: no dotted frame is drawn around it. */

#import "FSNBrowserCell.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Whether a pixel on the edge of the cell's frame is dark, as a dotted
 * focus frame drawn there would be. */
static BOOL edgeIsDark(NSBitmapImageRep *rep)
{
  NSInteger w = [rep pixelsWide];
  NSInteger h = [rep pixelsHigh];
  NSInteger x;
  NSInteger y;

  for (y = 0; y < h; y++) {
    for (x = 0; x < w; x++) {
      NSColor *c;

      if (x != 0 && y != 0 && x != w - 1 && y != h - 1) {
        continue;
      }
      c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
      if ([c redComponent] < 0.3 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3) {
        return YES;
      }
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSRect frame = NSMakeRect(10, 10, 140, 20);
  NSWindow *win;
  NSMatrix *column;
  NSView *content;
  FSNBrowserCell *cell;
  NSBitmapImageRep *rep;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  content = [win contentView];
  column = [[[NSMatrix alloc] initWithFrame:NSMakeRect(0, 0, 300, 200)] autorelease];
  [content addSubview:column];
  [win makeKeyAndOrderFront:nil];
  [win makeFirstResponder:column];

  cell = [[[FSNBrowserCell alloc] init] autorelease];
  [cell setStringValue:@"Item"];
  [cell setLeaf:YES];
  [cell setShowsFirstResponder:YES];

  /* Drawn where the window keeps its pixels: the column's own drawing is
   * not read back from a view inside it. */
  [content lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(frame);
  [cell drawInteriorWithFrame:frame inView:column];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:frame] autorelease];
  [content unlockFocus];

  PASS(edgeIsDark(rep) == NO, "the item the keys move from has no dotted frame");
  PASS([cell showsFirstResponder], "and still knows it is that item");

  [win release];
  [arp release];
  return 0;
}
