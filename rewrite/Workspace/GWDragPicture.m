/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDragPicture.h"
#import "GWInteractionRules.h"
#import <GWCore/GWCore.h>

NSImage *GWDragPictureOfItems(NSArray *items, id<GWLayoutView> layout, NSPoint *origin)
{
  NSMutableArray *shown = [NSMutableArray array];
  NSMutableArray *rects = [NSMutableArray array];
  for (GWItem *item in items) {
    NSRect rect = [layout rectOfPart:GWItemPartIcon forItem:item];
    if (NSIsEmptyRect(rect)) {
      continue;
    }
    [shown addObject:item];
    [rects addObject:[NSValue valueWithRect:rect]];
    if ([shown count] == GWDragPictureIconLimit) {
      break;
    }
  }
  NSRect frame = GWDragPictureFrame(rects, GWDragPictureMargin);
  if (NSIsEmptyRect(frame)) {
    return nil;
  }
  BOOL flipped = [[layout documentView] isFlipped];
  NSImage *picture = [[NSImage alloc] initWithSize:frame.size];
  [picture lockFocus];
  /* The margin stays clear, so a compositor shadows the icons, not a
   * square around them. */
  [[NSColor clearColor] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame)));
  for (NSUInteger i = 0; i < [shown count]; i++) {
    NSRect rect = [[rects objectAtIndex:i] rectValue];
    NSRect local = NSMakeRect(NSMinX(rect) - NSMinX(frame),
                              flipped ? NSMaxY(frame) - NSMaxY(rect) : NSMinY(rect) - NSMinY(frame),
                              NSWidth(rect), NSHeight(rect));
    NSImage *icon = GWIconForItem([shown objectAtIndex:i], MAX(NSWidth(rect), NSHeight(rect)));
    [icon drawInRect:local fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:0.75];
  }
  [picture unlockFocus];
  if (origin != NULL) {
    *origin = NSMakePoint(NSMinX(frame), flipped ? NSMaxY(frame) : NSMinY(frame));
  }
  return picture;
}
