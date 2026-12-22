/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDragPicture.h"
#import "GWImageDrawing.h"
#import "GWInteractionRules.h"
#import <GWCore/GWCore.h>

static const CGFloat NameOverhang = 2;

/* The name of item drawn by layout into a picture of its own, the size of its
 * label part and the selected pill reaching past it. */
static NSImage *NamePicture(id<GWLayoutView> layout, GWItem *item, NSSize size)
{
  size.width += 2 * NameOverhang;
  size.height += 2 * NameOverhang;
  NSImage *name = [[NSImage alloc] initWithSize:size];
  [name lockFocus];
  [[NSColor clearColor] set];
  NSRectFill(NSMakeRect(0, 0, size.width, size.height));
  [layout drawDragNameOfItem:item
                      inRect:NSMakeRect(NameOverhang, NameOverhang, size.width - 2 * NameOverhang,
                                        size.height - 2 * NameOverhang)];
  [name unlockFocus];
  return name;
}

/* A rectangle of the view in the picture of frame, which is never flipped. */
static NSRect InPicture(NSRect rect, NSRect frame, BOOL flipped)
{
  return NSMakeRect(NSMinX(rect) - NSMinX(frame),
                    flipped ? NSMaxY(frame) - NSMaxY(rect) : NSMinY(rect) - NSMinY(frame),
                    NSWidth(rect), NSHeight(rect));
}

NSImage *GWDragPictureOfItems(NSArray *items, id<GWLayoutView> layout, NSPoint *origin)
{
  BOOL named = [layout respondsToSelector:@selector(drawDragNameOfItem:inRect:)];
  NSMutableArray *shown = [NSMutableArray array];
  NSMutableArray *rects = [NSMutableArray array];
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *covered = [NSMutableArray array];
  for (GWItem *item in items) {
    NSRect rect = [layout rectOfPart:GWItemPartIcon forItem:item];
    if (NSIsEmptyRect(rect)) {
      continue;
    }
    NSRect name = named ? [layout rectOfPart:GWItemPartLabel forItem:item] : NSZeroRect;
    [shown addObject:item];
    [rects addObject:[NSValue valueWithRect:rect]];
    [names addObject:[NSValue valueWithRect:name]];
    [covered
        addObject:[NSValue valueWithRect:NSIsEmptyRect(name) ? rect : NSUnionRect(rect, name)]];
    if ([shown count] == GWDragPictureIconLimit) {
      break;
    }
  }
  NSRect frame = GWDragPictureFrame(covered, GWDragPictureMargin);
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
    NSRect local = InPicture(rect, frame, flipped);
    NSImage *icon = GWIconForItem([shown objectAtIndex:i], MAX(NSWidth(rect), NSHeight(rect)));
    GWDrawImageUpright(icon, local, 0.75);
    NSRect name = [[names objectAtIndex:i] rectValue];
    if (!NSIsEmptyRect(name)) {
      /* The name as the view shows it selected, opaque so it stays legible
       * over whatever the drag passes. */
      GWDrawImageUpright(NamePicture(layout, [shown objectAtIndex:i], name.size),
                         NSInsetRect(InPicture(name, frame, flipped), -NameOverhang, -NameOverhang),
                         1.0);
    }
  }
  [picture unlockFocus];
  if (origin != NULL) {
    *origin = NSMakePoint(NSMinX(frame), flipped ? NSMaxY(frame) : NSMinY(frame));
  }
  return picture;
}
