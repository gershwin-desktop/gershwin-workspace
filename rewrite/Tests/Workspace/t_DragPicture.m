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

  [pool release];
  return 0;
}
