/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSidebarCell - a sidebar section title is grey, the chosen place is
 * named in the selected row text color, and the cell draws its name in
 * the color it took.  Needs an X display. */

#import "Testing.h"
#import <AppKit/AppKit.h>

#include "../../Workspace/FileViewer/GWSidebarCell.m"

/* Whether any pixel the cell draws is close to pure red, a color nothing
 * but its text can take. */
static BOOL drawsRedText(GWSidebarCell *cell, NSView *view)
{
  NSRect frame = NSMakeRect(0, 0, 120, 20);
  NSBitmapImageRep *rep;
  NSInteger x;
  NSInteger y;
  BOOL found = NO;

  [view lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(frame);
  [cell drawInteriorWithFrame:frame inView:view];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:frame] autorelease];
  [view unlockFocus];
  for (y = 0; y < [rep pixelsHigh] && found == NO; y++) {
    for (x = 0; x < [rep pixelsWide] && found == NO; x++) {
      NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

      found = [c redComponent] > 0.7 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3;
    }
  }
  return found;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *win;
  NSOutlineView *outline;
  GWSidebarCell *header;
  GWSidebarCell *place;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [NSApplication sharedApplication];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200)
                                    styleMask:NSTitledWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  outline = [[[NSOutlineView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
  [[win contentView] addSubview:outline];
  [win makeKeyAndOrderFront:nil];
  [win makeFirstResponder:outline];

  header = [[[GWSidebarCell alloc] initAsHeader:YES] autorelease];
  place = [[[GWSidebarCell alloc] initAsHeader:NO] autorelease];

  [header takeTextColorForHeader:YES selected:NO inView:outline];
  PASS([[header textColor] isEqual:[NSColor controlShadowColor]], "a section title is grey");

  [place takeTextColorForHeader:NO selected:NO inView:outline];
  PASS([[place textColor] isEqual:[NSColor controlTextColor]],
       "a place is named in the control text color");

  [place takeTextColorForHeader:NO selected:YES inView:outline];
  PASS([[place textColor] isEqual:FSNSelectionPlateTextColor(FSNSelectionIsActive(outline))],
       "the chosen place is named in the selected row text color");

  [place setStringValue:@"Documents"];
  [place setTextColor:[NSColor redColor]];
  PASS(drawsRedText(place, [win contentView]), "the cell draws its name in the color it took");
  [place setTextColor:[NSColor blackColor]];
  PASS(drawsRedText(place, [win contentView]) == NO, "and not in red when it took black");

  [win release];
  [arp release];
  return 0;
}
