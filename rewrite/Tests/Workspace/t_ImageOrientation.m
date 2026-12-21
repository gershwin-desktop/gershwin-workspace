/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Every picture the application makes or draws keeps its top at the top:
 * through the one helper into flipped and unflipped views, and through the
 * routines that redraw a picture into another one (the application icon,
 * the label dot, a custom icon written and read back, the Dock tile). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWAppIcon.h"
#import "GWCustomIcons.h"
#import "GWDockTile.h"
#import "GWLabelDot.h"
#import "GWLayoutHost.h"
#import "Testing.h"

/* An opaque picture, red in its top quarter and blue below, so a
 * mirrored picture swaps the two. */
static NSImage *RedOnTop(CGFloat side)
{
  NSImage *picture = [[NSImage alloc] initWithSize:NSMakeSize(side, side)];
  [picture lockFocus];
  [[NSColor blueColor] set];
  NSRectFill(NSMakeRect(0, 0, side, side));
  [[NSColor redColor] set];
  NSRectFill(NSMakeRect(0, side * 3 / 4, side, side / 4));
  [picture unlockFocus];
  return [picture autorelease];
}

/* The same picture as pixels, with no drawing: how a file or the pasteboard delivers one. */
static NSImage *RedOnTopPixels(NSInteger side)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                   pixelsWide:side
                                                                   pixelsHigh:side
                                                                bitsPerSample:8
                                                              samplesPerPixel:4
                                                                     hasAlpha:YES
                                                                     isPlanar:NO
                                                               colorSpaceName:NSDeviceRGBColorSpace
                                                                  bytesPerRow:0
                                                                 bitsPerPixel:0] autorelease];
  for (NSInteger row = 0; row < side; row++) {
    unsigned char *line = [rep bitmapData] + row * [rep bytesPerRow];
    for (NSInteger x = 0; x < side; x++) {
      BOOL top = row < side / 4;
      line[x * 4] = top ? 255 : 0;
      line[x * 4 + 1] = 0;
      line[x * 4 + 2] = top ? 0 : 255;
      line[x * 4 + 3] = 255;
    }
  }
  NSImage *image = [[[NSImage alloc] initWithSize:NSMakeSize(side, side)] autorelease];
  [image addRepresentation:rep];
  return image;
}

/* A view that draws a picture with the code under test; flipped or not. */
@interface Probe : NSView {
  NSImage *picture;
  BOOL flipped;
}
- (id)initWithPicture:(NSImage *)image flipped:(BOOL)flip;
@end

@implementation Probe
- (id)initWithPicture:(NSImage *)image flipped:(BOOL)flip
{
  self = [super initWithFrame:NSMakeRect(0, 0, 32, 32)];
  picture = [image retain];
  flipped = flip;
  return self;
}
- (void)dealloc
{
  [picture release];
  [super dealloc];
}
- (BOOL)isFlipped
{
  return flipped;
}
- (void)drawRect:(NSRect)dirty
{
  [[NSColor whiteColor] set];
  NSRectFill([self bounds]);
  GWDrawImageUpright(picture, [self bounds], 1.0);
}
@end

/* The view's bitmap, row 0 at the top. */
static NSBitmapImageRep *Render(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  [window release];
  return rep;
}

/* The picture drawn the plain way into an unflipped view: how a Dock tile
 * or the Desktop shows it. */
static NSBitmapImageRep *Shown(NSImage *picture)
{
  return Render([[[Probe alloc] initWithPicture:picture flipped:NO] autorelease]);
}

static BOOL IsRed(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return [c redComponent] > 0.8 && [c blueComponent] < 0.3 && [c alphaComponent] > 0.8;
}

static BOOL IsBlue(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  return [c blueComponent] > 0.8 && [c redComponent] < 0.3 && [c alphaComponent] > 0.8;
}

/* Whether the picture shows red above blue as RedOnTop() made it. */
static BOOL Upright(NSImage *picture)
{
  NSBitmapImageRep *rep = Shown(picture);
  NSInteger w = [rep pixelsWide], h = [rep pixelsHigh];
  return IsRed(rep, w / 2, 1) && IsBlue(rep, w / 2, h - 2);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("pictures are never mirrored")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSImage *source = RedOnTop(64);
  PASS(Upright(RedOnTopPixels(64)), "a picture of pixels shows its top at the top");

  NSBitmapImageRep *flat = Render([[[Probe alloc] initWithPicture:source flipped:NO] autorelease]);
  NSBitmapImageRep *flip = Render([[[Probe alloc] initWithPicture:source flipped:YES] autorelease]);
  PASS(IsRed(flat, 16, 1) && IsBlue(flat, 16, 30), "the helper draws upright in an unflipped view");
  PASS(IsRed(flip, 16, 1) && IsBlue(flip, 16, 30), "the helper draws upright in a flipped view");

  PASS(Upright(GWWorkspaceIconFromImage(source, 32)), "the application icon keeps its top");
  PASS(Upright(GWImageWithLabel(source, GWLabelRed)) ||
           IsRed(Shown(GWImageWithLabel(source, GWLabelRed)), 16, 1),
       "a labelled picture keeps its top");

  GWDockTile *tile = [[[GWDockTile alloc] initWithKind:GWDockTileApplication name:@"Probe"
                                                  path:nil] autorelease];
  [tile setImage:source];
  PASS(Upright([tile imageForPixels:32]), "the Dock tile's sized picture keeps its top");

  /* A custom icon written from a picture reads back the same way up. */
  NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:@"orientation.txt"];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
  [board declareTypes:@[ NSTIFFPboardType ] owner:nil];
  [board setData:[RedOnTopPixels(64) TIFFRepresentation] forType:NSTIFFPboardType];
  NSString *why = nil;
  BOOL written = GWPasteCustomIcon(file, board, &why);
  PASS(written, "a picture becomes a custom icon (%s)", [why UTF8String]);
  if (written) {
    NSImage *back = GWCustomIconForItem([GWItem itemAtPath:file], 64);
    PASS(back != nil && Upright(back), "a custom icon written from a picture keeps its top");
  }
  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  END_SET("pictures are never mirrored")

  [pool release];
  return 0;
}
