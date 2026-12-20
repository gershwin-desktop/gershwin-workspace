/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where an extension's badges are drawn over an icon (S-EXT-026): the
 * picture at the lower right at four tenths of the icon's side and no
 * smaller than 10 points, the count as a red pill at the top right with
 * "99+" above 99.  The pictures are measured in a bitmap. */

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

/* Answers a solid blue picture and a count. */
@interface BadgeExtension : NSObject <GWWorkspaceExtension>
@property (nonatomic) NSInteger count;
@property (nonatomic) BOOL picture;
@end

@implementation BadgeExtension
- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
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
  return self.count;
}
@end

/* Draws the badges of one icon in a flipped view, as the icon view does. */
@interface BadgeView : NSView
@property (nonatomic, assign) GWExtensionsManager *manager;
@property (nonatomic) NSRect icon;
@end

@implementation BadgeView
- (BOOL)isFlipped
{
  return YES;
}
- (void)drawRect:(NSRect)dirty
{
  [[NSColor whiteColor] set];
  NSRectFill(dirty);
  [self.manager drawBadgesForPath:@"/tmp/badge" inIconRect:self.icon flipped:YES];
}
@end

static NSBitmapImageRep *Capture(GWExtensionsManager *manager, NSRect icon)
{
  BadgeView *view = [[[BadgeView alloc] initWithFrame:NSMakeRect(0, 0, 160, 160)] autorelease];
  view.manager = manager;
  view.icon = icon;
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
  PASS(Is(rep, 100, 48, 'r') && Is(rep, 100, 100, 'w'),
       "the count is a red pill at the top right and no picture is drawn");
  NSInteger seven = PillWidth(rep, 48);
  extension.count = 99;
  NSInteger ninetyNine = PillWidth(Capture(manager, icon), 48);
  extension.count = 100;
  NSInteger over = PillWidth(Capture(manager, icon), 48);
  extension.count = 100000;
  NSInteger huge = PillWidth(Capture(manager, icon), 48);
  PASS(seven > 0 && ninetyNine > seven, "two digits make a wider pill than one");
  PASS(over > ninetyNine, "above 99 the text is 99+, which is wider than 99");
  PASS(huge == over, "and stays 99+ however high the count");
  extension.count = 0;
  rep = Capture(manager, icon);
  PASS(PillWidth(rep, 48) == 0, "no count, no pill");
  END_SET("S-EXT-026 the picture and the count over an icon")
  [pool release];
  return 0;
}
