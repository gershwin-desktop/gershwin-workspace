/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where an extension's badges are drawn over an icon (S-EXT-026, S-EXT-029):
 * the emblem over the middle of a folder's body, the
 * picture at the lower right at four tenths of the icon's side and no
 * smaller than 10 points, the count as a pure red pill inside the top
 * right corner with "99+" above 99, on icons of 48 points and more.  The
 * pictures are measured in a bitmap.  The count's numbers are those of the
 * shipping application's icons at 48 and 92 points, measured on screen. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWExtensionsManager.h"
#import "Testing.h"

/* The application's copy engine is not linked here. */
@interface GWOperations : NSObject
+ (instancetype)sharedOperations;
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error;
@end

@implementation GWOperations
+ (instancetype)sharedOperations
{
  return nil;
}
- (BOOL)transferPaths:(NSArray *)paths
             toFolder:(NSString *)folder
            operation:(NSDragOperation)operation
                error:(NSString **)error
{
  return NO;
}
@end

/* Answers a solid blue picture, a solid blue emblem and a count, and tells
 * its host when one of them changed, as an extension has to: the answers
 * are kept between drawings (S-EXT-025). */
@interface BadgeExtension : NSObject <GWWorkspaceExtension> {
@public
  NSInteger _count;
  BOOL _picture, _emblem;
}
@property (nonatomic, assign) id<GWExtensionHost> host;
@property (nonatomic) NSInteger count;
@property (nonatomic) BOOL picture;
@property (nonatomic) BOOL emblem;
@property (nonatomic) CGFloat emblemSide;
/* How often each question was asked. */
@property (nonatomic) NSUInteger pictureAsks, countAsks, emblemAsks;
@end

@implementation BadgeExtension
@synthesize count = _count, picture = _picture, emblem = _emblem;
- (void)setCount:(NSInteger)count
{
  _count = count;
  [self.host extensionBadgesDidChange];
}
- (void)setPicture:(BOOL)picture
{
  _picture = picture;
  [self.host extensionBadgesDidChange];
}
- (void)setEmblem:(BOOL)emblem
{
  _emblem = emblem;
  [self.host extensionBadgesDidChange];
}
- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  self.pictureAsks++;
  if (!self.picture) {
    return nil;
  }
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(32, 32)] autorelease];
  [image lockFocus];
  [[NSColor blueColor] set];
  NSRectFill(NSMakeRect(0, 0, 32, 32));
  [image unlockFocus];
  return image;
}
- (NSInteger)extensionBadgeCountForPath:(NSString *)path
{
  self.countAsks++;
  return self.count;
}
- (NSImage *)extensionEmblemForPath:(NSString *)path side:(CGFloat)side
{
  self.emblemSide = side;
  self.emblemAsks++;
  if (!self.emblem) {
    return nil;
  }
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(side, side)] autorelease];
  [image lockFocus];
  [[NSColor blueColor] set];
  NSRectFill(NSMakeRect(0, 0, side, side));
  [image unlockFocus];
  return image;
}
@end

/* Draws the badges of one icon in a flipped view, as the icon view does,
 * or in an unflipped one, as the desktop may. */
@interface BadgeView : NSView
@property (nonatomic, assign) GWExtensionsManager *manager;
@property (nonatomic) NSRect icon;
@property (nonatomic) BOOL flipped;
@end

@implementation BadgeView
- (BOOL)isFlipped
{
  return self.flipped;
}
- (void)drawRect:(NSRect)dirty
{
  [[NSColor whiteColor] set];
  NSRectFill(dirty);
  [self.manager drawBadgesForPath:@"/tmp/badge" inIconRect:self.icon flipped:self.flipped];
}
@end

static NSBitmapImageRep *CaptureView(GWExtensionsManager *manager, NSRect icon, BOOL flipped)
{
  BadgeView *view = [[[BadgeView alloc] initWithFrame:NSMakeRect(0, 0, 160, 160)] autorelease];
  view.manager = manager;
  view.icon = icon;
  view.flipped = flipped;
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  [window orderOut:nil];
  [window release];
  return rep;
}

/* A flipped view's icon rectangle reads as the bitmap's rows. */
static NSBitmapImageRep *Capture(GWExtensionsManager *manager, NSRect icon)
{
  return CaptureView(manager, icon, YES);
}

/* Whether a pixel is mostly of one colour: 'r' red, 'b' blue, 'w' white. */
static BOOL Is(NSBitmapImageRep *rep, NSInteger x, NSInteger y, char colour)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  switch (colour) {
    case 'r':
      return pixel[0] > 160 && pixel[1] < 90 && pixel[2] < 90;
    case 'b':
      return pixel[2] > 160 && pixel[0] < 90 && pixel[1] < 90;
    default:
      return pixel[0] > 230 && pixel[1] > 230 && pixel[2] > 230;
  }
}

/* The red pill's width on the row through its middle; 0 for none. */
static NSInteger PillWidth(NSBitmapImageRep *rep, NSInteger y)
{
  NSInteger first = -1, last = -1;
  for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
    if (Is(rep, x, y, 'r')) {
      first = first < 0 ? x : first;
      last = x;
    }
  }
  return first < 0 ? 0 : last - first + 1;
}

/* The rows and columns with any red in them, the anti-aliased edge
 * included, as the screen measurement counted them; NSZeroRect for none. */
static NSRect RedBounds(NSBitmapImageRep *rep)
{
  NSInteger left = -1, right = -1, top = -1, bottom = -1;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
      NSUInteger pixel[5] = { 0 };
      [rep getPixel:pixel atX:x y:y];
      if (pixel[0] > 150 && pixel[0] > pixel[1] + 60 && pixel[0] > pixel[2] + 60) {
        left = left < 0 || x < left ? x : left;
        right = MAX(right, x);
        top = top < 0 ? y : top;
        bottom = y;
      }
    }
  }
  if (left < 0) {
    return NSZeroRect;
  }
  NSRect bounds = NSMakeRect(left, top, right - left + 1, bottom - top + 1);
  NSLog(@"red bounds %@", NSStringFromRect(bounds));
  return bounds;
}

/* The rows and columns that are blue; NSZeroRect for none. */
static NSRect BlueBounds(NSBitmapImageRep *rep)
{
  NSInteger left = -1, right = -1, top = -1, bottom = -1;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++) {
    for (NSInteger x = 0; x < [rep pixelsWide]; x++) {
      if (Is(rep, x, y, 'b')) {
        left = left < 0 || x < left ? x : left;
        right = MAX(right, x);
        top = top < 0 ? y : top;
        bottom = y;
      }
    }
  }
  if (left < 0) {
    return NSZeroRect;
  }
  NSRect bounds = NSMakeRect(left, top, right - left + 1, bottom - top + 1);
  NSLog(@"blue bounds %@", NSStringFromRect(bounds));
  return bounds;
}

/* Whether the pill's own red is pure: full red, no green or blue. */
static BOOL IsPureRed(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  NSLog(@"pill color at %ld,%ld: %lu %lu %lu", (long)x, (long)y, (unsigned long)pixel[0],
        (unsigned long)pixel[1], (unsigned long)pixel[2]);
  return pixel[0] > 245 && pixel[1] < 10 && pixel[2] < 10;
}

/* The first and last rows inside bounds with light text in them, the
 * pill's anti-aliased rim against the white ground left out. */
static void TextRows(NSBitmapImageRep *rep, NSRect bounds, NSInteger *first, NSInteger *last)
{
  *first = -1;
  *last = -1;
  NSInteger radius = (NSInteger)(NSHeight(bounds) / 2);
  for (NSInteger y = (NSInteger)NSMinY(bounds) + 2; y < (NSInteger)NSMaxY(bounds) - 2; y++) {
    for (NSInteger x = (NSInteger)NSMinX(bounds) + radius; x < (NSInteger)NSMaxX(bounds) - radius;
         x++) {
      NSUInteger pixel[5] = { 0 };
      [rep getPixel:pixel atX:x y:y];
      if (pixel[1] > 160 && pixel[2] > 160) {
        *first = *first < 0 ? y : *first;
        *last = y;
      }
    }
  }
  NSLog(@"text rows %ld to %ld", (long)*first, (long)*last);
}

static BOOL Near(CGFloat value, CGFloat want)
{
  return fabs(value - want) <= 1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-EXT-026 the picture and the count over an icon")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWExtensionsManager *manager = [[[GWExtensionsManager alloc] init] autorelease];
  BadgeExtension *extension = [[BadgeExtension new] autorelease];
  Class loadedClass = NSClassFromString(@"GWLoadedExtension");
  id loaded = [[[loadedClass alloc] init] autorelease];
  [loaded setValue:@"Badge" forKey:@"name"];
  [loaded setValue:extension forKey:@"instance"];
  [[manager valueForKey:@"_extensions"] addObject:loaded];
  extension.host = manager;

  NSRect icon = NSMakeRect(40, 40, 64, 64);
  extension.picture = YES;
  extension.count = 0;
  NSBitmapImageRep *rep = Capture(manager, icon);
  /* 64 points: 25 for the picture, in the lower right corner. */
  PASS(Is(rep, 100, 100, 'b') && Is(rep, 80, 100, 'b') && Is(rep, 100, 80, 'b'),
       "the picture covers the lower right of the icon");
  PASS(Is(rep, 76, 100, 'w') && Is(rep, 100, 76, 'w'),
       "and is four tenths of the icon's side, floored");
  PASS(Is(rep, 44, 100, 'w'), "the lower left is left for the alias arrow");

  rep = Capture(manager, NSMakeRect(40, 40, 16, 16));
  PASS(Is(rep, 54, 54, 'b') && Is(rep, 47, 54, 'b') && Is(rep, 44, 54, 'w'),
       "a small icon's picture is 10 points, not four tenths of 16");

  extension.picture = NO;
  extension.count = 7;
  rep = Capture(manager, icon);
  PASS(Is(rep, 96, 48, 'r') && Is(rep, 100, 100, 'w'),
       "the count is a red pill at the top right and no picture is drawn");
  NSInteger seven = PillWidth(rep, 50);
  extension.count = 99;
  NSInteger ninetyNine = PillWidth(Capture(manager, icon), 50);
  extension.count = 100;
  NSInteger over = PillWidth(Capture(manager, icon), 50);
  extension.count = 100000;
  NSInteger huge = PillWidth(Capture(manager, icon), 50);
  PASS(seven > 0 && ninetyNine > seven, "two digits make a wider pill than one");
  PASS(over > ninetyNine, "above 99 the text is 99+, which is wider than 99");
  PASS(huge == over, "and stays 99+ however high the count");

  /* The shipping application at 48 points: a pill 16 rows high from the
   * icon's second row, ending two columns inside its right edge, 18
   * columns wide for 7, 22 for 12 and 33 for 99+. */
  NSRect icon48 = NSMakeRect(40, 40, 48, 48);
  extension.count = 7;
  rep = Capture(manager, icon48);
  NSRect red = RedBounds(rep);
  PASS(Near(NSMinY(red), 42) && Near(NSHeight(red), 16),
       "at 48 points the pill is 16 high, 2 below the icon's top");
  PASS(Near(NSMaxX(red), 86), "and ends 2 inside the icon's right edge");
  PASS(Near(NSWidth(red), 18), "one digit makes a pill 18 wide");
  PASS(IsPureRed(rep, (NSInteger)NSMinX(red) + 3, (NSInteger)NSMidY(red)),
       "the pill is pure red, as the shipping application's");
  extension.count = 12;
  rep = Capture(manager, icon48);
  red = RedBounds(rep);
  PASS(Near(NSWidth(red), 22), "two digits make it 22 wide");
  NSInteger first, last;
  TextRows(rep, red, &first, &last);
  PASS(Near(first, 46) && Near(last, 53), "the digits stand in rows 6 to 13 of the icon");
  extension.count = 120;
  PASS(Near(NSWidth(RedBounds(Capture(manager, icon48))), 33), "99+ makes it 33 wide");
  extension.count = 7;
  red = RedBounds(CaptureView(manager, icon48, NO));
  PASS(Near(NSMinY(red), 160 - 88 + 2) && Near(NSMaxX(red), 86),
       "an unflipped view puts it at the same corner");

  /* At 92 points: 31 high, still 2 inside the corner, 34 wide for 7. */
  red = RedBounds(Capture(manager, NSMakeRect(40, 40, 92, 92)));
  PASS(Near(NSMinY(red), 42) && Near(NSHeight(red), 31) && Near(NSMaxX(red), 130),
       "at 92 points the pill is 31 high in the same corner");
  PASS(Near(NSWidth(red), 34), "and 34 wide for one digit");

  /* Smaller icons, the list's and column view's included, show none. */
  PASS(NSIsEmptyRect(RedBounds(Capture(manager, NSMakeRect(40, 40, 45, 45)))),
       "a 45 point icon shows no count");
  PASS(NSIsEmptyRect(RedBounds(Capture(manager, NSMakeRect(40, 40, 16, 16)))),
       "nor does a 16 point icon");

  extension.count = 0;
  rep = Capture(manager, icon);
  PASS(PillWidth(rep, 48) == 0, "no count, no pill");

  /* S-EXT-029: the emblem over the middle of the folder's body, where the
   * shipping application's disc stands, measured at 16, 32, 48 and 92
   * points: 0.48 of the side, a little right of and below the middle. */
  extension.emblem = YES;
  NSRect blue = BlueBounds(Capture(manager, icon48));
  PASS(extension.emblemSide == 23, "a 48 point icon asks for a 23 point emblem");
  PASS(NSEqualRects(blue, NSMakeRect(40 + 14, 40 + 17, 23, 23)),
       "drawn 14 right of and 17 below the icon's top left corner");
  PASS(NSEqualRects(BlueBounds(CaptureView(manager, icon48, NO)),
                    NSMakeRect(40 + 14, 160 - 88 + 17, 23, 23)),
       "in an unflipped view at the same place");
  blue = BlueBounds(Capture(manager, NSMakeRect(40, 40, 92, 92)));
  PASS(NSEqualRects(blue, NSMakeRect(40 + 26, 40 + 33, 44, 44)), "at 92 points 44 at 26, 33");
  blue = BlueBounds(Capture(manager, NSMakeRect(40, 40, 32, 32)));
  PASS(NSEqualRects(blue, NSMakeRect(40 + 10, 40 + 11, 15, 15)), "at 32 points 15 at 10, 11");
  blue = BlueBounds(Capture(manager, NSMakeRect(40, 40, 16, 16)));
  PASS(NSEqualRects(blue, NSMakeRect(40 + 5, 40 + 5, 8, 8)),
       "and on a list row's 16 point icon 8 at 5, 5");
  extension.emblem = NO;

  /* S-EXT-025: drawing an icon again asks nothing; an extension is asked
   * again after it said its badges changed, and after the answers' lifetime. */
  extension.picture = YES;
  extension.emblem = YES;
  extension.count = 7;
  Capture(manager, icon);
  NSUInteger pictures = extension.pictureAsks, counts = extension.countAsks,
             emblems = extension.emblemAsks;
  for (int i = 0; i < 20; i++) {
    rep = Capture(manager, icon);
  }
  PASS(extension.pictureAsks == pictures && extension.countAsks == counts &&
           extension.emblemAsks == emblems,
       "twenty more drawings of an icon ask its extension nothing");
  PASS(Is(rep, 100, 100, 'b') && Is(rep, 96, 48, 'r'), "and draw the badges all the same");
  Capture(manager, NSMakeRect(40, 40, 16, 16));
  PASS(extension.emblemAsks == emblems + 1 && extension.pictureAsks == pictures,
       "an emblem of another size is asked for once more, the picture is not");
  extension->_count = 12;
  NSInteger kept = PillWidth(Capture(manager, icon), 50);
  [manager extensionBadgesDidChange];
  NSInteger fresh = PillWidth(Capture(manager, icon), 50);
  PASS(extension.countAsks == counts + 1 && fresh > kept,
       "after the extension said its badges changed it is asked again, once (%lu asks, %ld > %ld)",
       (unsigned long)(extension.countAsks - counts), (long)fresh, (long)kept);
  extension->_count = 7;
  Capture(manager, icon);
  PASS(extension.countAsks == counts + 1, "an extension that says nothing is not asked at once");
  [manager setValue:@([NSDate timeIntervalSinceReferenceDate] - GWExtensionBadgeLifetime - 1)
             forKey:@"_badgesBorn"];
  PASS(PillWidth(Capture(manager, icon), 50) == kept && extension.countAsks == counts + 2,
       "but again once its answers are older than their lifetime");
  END_SET("S-EXT-026 the picture and the count over an icon")
  [pool release];
  return 0;
}
