/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The drag picture (S-CORE-085): at most 32 icons, each drawn at three
 * quarters opacity where it sits in the view, inside a clear margin of 4
 * points.  The picture is built as it is, from a layout and a picture
 * source that this test stands in for. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDragPicture.h"
#import "GWInteractionRules.h"
#import "GWLayoutHost.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

/* A row of 32 point icons, 40 points apart, in a plain (not flipped) view. */
@interface RowLayout : NSObject <GWLayoutView>
@property (nonatomic, strong) NSView *view;
@end

#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-protocol-property-synthesis"
@implementation RowLayout
@dynamic collection;
- (NSView *)documentView
{
  if (_view == nil) {
    _view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 4000, 200)];
  }
  return _view;
}
- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSInteger index = [[item name] integerValue];
  return NSMakeRect(index * 40, 20, 32, 32);
}
@end

/* One icon over its name, in a flipped view as the icon view is.  The name
 * is drawn blue in its upper half and green in its lower half, so the test
 * sees it the right way up. */
@interface NamedLayout : NSObject <GWLayoutView>
@property (nonatomic, strong) NSView *view;
@end

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end

@implementation NamedLayout
@dynamic collection;
- (NSView *)documentView
{
  if (_view == nil) {
    _view = [[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 400)];
  }
  return _view;
}
- (NSRect)rectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  if (part == GWItemPartIcon) {
    return NSMakeRect(40, 20, 32, 32);
  }
  if (part == GWItemPartLabel) {
    return NSMakeRect(36, 56, 40, 20);
  }
  return NSMakeRect(36, 20, 40, 56);
}
- (void)drawDragNameOfItem:(GWItem *)item inRect:(NSRect)rect
{
  /* The top half is where y is smallest only in a flipped drawing. */
  BOOL flipped = [[NSView focusView] isFlipped];
  NSRect top = NSMakeRect(NSMinX(rect), flipped ? NSMinY(rect) : NSMidY(rect), NSWidth(rect),
                          NSHeight(rect) / 2);
  NSRect bottom = NSMakeRect(NSMinX(rect), flipped ? NSMidY(rect) : NSMinY(rect), NSWidth(rect),
                             NSHeight(rect) / 2);
  [[NSColor blueColor] set];
  NSRectFill(top);
  [[NSColor greenColor] set];
  NSRectFill(bottom);
}
@end

/* Opaque red, whatever the item. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:32
                                                                   pixelsHigh:32
                                                                bitsPerSample:8
                                                              samplesPerPixel:4
                                                                     hasAlpha:YES
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0] autorelease];
  unsigned char *data = [rep bitmapData];
  for (NSInteger i = 0; i < 32 * 32; i++) {
    unsigned char *p = data + i * 4;
    p[0] = 255;
    p[1] = 0;
    p[2] = 0;
    p[3] = 255;
  }
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(32, 32)] autorelease];
  [image addRepresentation:rep];
  return image;
}

NSImage *GWIconForItemShowingPreview(GWItem *item, CGFloat size, BOOL preview)
{
  return GWIconForItem(item, size);
}

static NSArray *Items(NSUInteger count)
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < count; i++) {
    [items addObject:[[[GWItem alloc]
                         initWithFolder:@"/tmp"
                                   name:[NSString stringWithFormat:@"%lu", (unsigned long)i]
                                   kind:GWItemKindFile
                               identity:[GWItemIdentity identityWithDevice:1
                                                                     inode:100 + i]] autorelease]];
  }
  return items;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-CORE-085 the drag picture")
  PASS(GWDragPictureIconLimit == 32, "the picture holds at most 32 icons");
  PASS(GWDragPictureMargin == 4, "inside a clear margin of 4 points");
  /* Drawing needs the application, and so a display: a private one. */
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  RowLayout *layout = [[[RowLayout alloc] init] autorelease];
  NSPoint origin = NSZeroPoint;
  NSImage *picture = GWDragPictureOfItems(Items(40), layout, &origin);
  /* Icons 0 to 31 span 31 * 40 + 32 points; the margin adds 4 on each side. */
  PASS(picture != nil && NSEqualSizes([picture size], NSMakeSize(1272 + 8, 32 + 8)),
       "an item beyond the 32nd is left out of the picture");
  PASS(NSEqualPoints(origin, NSMakePoint(-4, 16)), "the picture sits where the icons sit");
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithData:[picture TIFFRepresentation]] autorelease];
  NSColor *margin = [[rep colorAtX:1 y:1] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS([margin alphaComponent] < 0.02, "the margin is clear");
  NSColor *icon = [[rep colorAtX:20 y:20] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS(fabs([icon alphaComponent] - 0.75) < 0.05 && [icon redComponent] > 0.9,
       "an icon is drawn at three quarters opacity");
  PASS(GWDragPictureOfItems(@[], layout, &origin) == nil, "nothing dragged, no picture");
  END_SET("S-CORE-085 the drag picture")

  START_SET("S-CORE-085 the drag picture of the icon view shows the names")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NamedLayout *named = [[[NamedLayout alloc] init] autorelease];
  NSPoint origin = NSZeroPoint;
  NSImage *picture = GWDragPictureOfItems(Items(1), named, &origin);
  /* The icon from 20 and the name to 76, both inside the margin. */
  PASS(picture != nil && NSEqualSizes([picture size], NSMakeSize(40 + 8, 56 + 8)),
       "the picture holds the icon and its name (%s)",
       [NSStringFromSize([picture size]) UTF8String]);
  PASS(NSEqualPoints(origin, NSMakePoint(32, 80)), "and sits where they sit (%s)",
       [NSStringFromPoint(origin) UTF8String]);
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithData:[picture TIFFRepresentation]] autorelease];
  /* Bitmap row 0 is the top: the icon (rows 4 to 35), then the name (40 to
   * 59), blue above green. */
  NSColor *icon = [[rep colorAtX:20 y:20] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSColor *upper = [[rep colorAtX:24 y:44] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSColor *lower = [[rep colorAtX:24 y:55] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  PASS([icon redComponent] > 0.9 && [icon blueComponent] < 0.1, "the icon is on top");
  PASS([upper blueComponent] > 0.9 && [upper greenComponent] < 0.1 && [upper alphaComponent] > 0.9,
       "the name is under it, drawn opaque (%s)", [[upper description] UTF8String]);
  PASS([lower greenComponent] > 0.9 && [lower blueComponent] < 0.1, "and the right way up (%s)",
       [[lower description] UTF8String]);
  END_SET("S-CORE-085 the drag picture of the icon view shows the names")

  [pool release];
  return 0;
}
