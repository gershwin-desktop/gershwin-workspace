/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Icons the right way up in the flipped item views (T-040): the list,
 * column and icon views and the preview draw every picture through one
 * helper, which must not turn it upside down in a flipped view. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWLayoutHost.h"
#import "Testing.h"

/* A picture dark in its top half and light in its bottom half. */
static NSImage *TopDarkPicture(void)
{
  NSImage *picture = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
  [picture lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill(NSMakeRect(0, 0, 16, 8));
  [[NSColor blackColor] set];
  NSRectFill(NSMakeRect(0, 8, 16, 8));
  [picture unlockFocus];
  return [picture autorelease];
}

@interface FlippedCanvas : NSView
@end

@implementation FlippedCanvas

- (BOOL)isFlipped
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor grayColor] set];
  NSRectFill([self bounds]);
  GWDrawImageUpright(TopDarkPicture(), NSMakeRect(8, 8, 16, 16), 1.0);
}

@end

static CGFloat Brightness(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  return (pixel[0] + pixel[1] + pixel[2]) / (3 * 255.0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("T-040 icons upright in flipped views")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSView *canvas = [[[FlippedCanvas alloc] initWithFrame:NSMakeRect(0, 0, 32, 32)] autorelease];
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 32, 32)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:canvas];
  [window orderFront:nil];
  [canvas lockFocus];
  [canvas drawRect:[canvas bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[canvas bounds]] autorelease];
  [canvas unlockFocus];
  /* Bitmap rows count from the top. */
  CGFloat top = Brightness(rep, 16, 10);
  CGFloat bottom = Brightness(rep, 16, 21);
  PASS(top < 0.2, "the top of the picture is drawn at the top");
  PASS(bottom > 0.8, "the bottom of the picture is drawn at the bottom");
  [window release];
  END_SET("T-040 icons upright in flipped views")

  [pool release];
  return 0;
}
