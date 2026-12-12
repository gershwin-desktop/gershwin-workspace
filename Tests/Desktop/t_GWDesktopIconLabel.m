/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * t_GWDesktopIconLabel.m - a name on the Desktop stands on the picture as
 * light text with a dark shadow under it, not on a grey box, so it reads on
 * any picture; a selected one is on the selection's plate as in a window.
 */
#import <AppKit/AppKit.h>
#import "FSNode.h"
#import "Testing.h"
#import "../../Workspace/Desktop/GWDesktopIcon.h"

/* The label's own rectangle, read from the icon the test made. */
@interface GWDesktopIcon (TestAccess)
- (NSRect)testLabelRect;
@end

@implementation GWDesktopIcon (TestAccess)
- (NSRect)testLabelRect
{
  return labelRect;
}
@end

/* Stands in for the Desktop view the icon asks for its colors. */
@interface TestDesktop : NSView
@end

@implementation TestDesktop
- (NSColor *)backgroundColor
{
  return [NSColor colorWithCalibratedWhite:0.5 alpha:1.0];
}
@end

/* The icon drawn over a plain mid grey, the Desktop's picture. */
static NSBitmapImageRep *render(NSView *view)
{
  NSBitmapImageRep *rep;

  [view lockFocus];
  [[NSColor colorWithCalibratedWhite:0.5 alpha:1.0] set];
  NSRectFill([view bounds]);
  [view drawRect:[view bounds]];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  return rep;
}

/* Alpha and brightness at a point given in the view's own coordinates. */
static void sample(NSBitmapImageRep *rep, NSView *view, NSPoint p, CGFloat *alpha,
                   CGFloat *white)
{
  NSInteger x = (NSInteger)p.x;
  NSInteger y = [view isFlipped] ? (NSInteger)p.y : [rep pixelsHigh] - 1 - (NSInteger)p.y;
  NSColor *c = [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

  *alpha = [c alphaComponent];
  *white = ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3.0;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"WWWW MMMM %d", (int)getpid()]];
  GWDesktopIcon *icon;
  NSWindow *win;
  TestDesktop *desk;
  NSBitmapImageRep *rep;
  NSRect lr;
  CGFloat alpha, white;
  BOOL light = NO, dark = NO;
  NSInteger x, y;
  NSInteger clear = 0, total = 0;

  [NSApplication sharedApplication];
  [@"x" writeToFile:path atomically:NO];

  icon = [[GWDesktopIcon alloc] initForNode:[FSNode nodeWithPath:path]
                               nodeInfoType:FSNInfoNameType
                               extendedType:nil
                                   iconSize:48
                               iconPosition:NSImageAbove
                                  labelFont:[NSFont systemFontOfSize:12]
                                  textColor:[NSColor whiteColor]
                                  gridIndex:NSNotFound
                                  dndSource:NO
                                  acceptDnd:NO
                                  slideBack:NO];
  /* A view draws only in a window, as on the Desktop. */
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 140, 90)
                                    styleMask:NSBorderlessWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  desk = [[[TestDesktop alloc] initWithFrame:NSMakeRect(0, 0, 140, 90)] autorelease];
  [[win contentView] addSubview:desk];
  [desk addSubview:icon];
  [icon decorate];
  [icon setFrame:NSMakeRect(0, 0, 140, 90)];
  lr = [icon testLabelRect];
  rep = render(icon);

  /* Between and around the letters the picture shows through: a box
   * behind the name would cover all of it.  How much of the name's room
   * the letters and their shadow take depends on the font and on the
   * name, which carries the process number, so no one pixel is sure to
   * be clear of them. */
  for (y = (NSInteger)NSMinY(lr); y < (NSInteger)NSMaxY(lr); y++) {
    for (x = (NSInteger)NSMinX(lr); x < (NSInteger)NSMaxX(lr); x++) {
      sample(rep, icon, NSMakePoint(x, y), &alpha, &white);
      if (white > 0.9) {
        light = YES;
      }
      if (white < 0.3) {
        dark = YES;
      }
      if (fabs(white - 0.5) < 0.02) {
        clear++;
      }
      total++;
    }
  }
  PASS(total > 0 && clear * 4 > total,
       "no box is drawn behind a name on the Desktop (%ld of %ld points show the picture)",
       (long)clear, (long)total);
  PASS(light, "the name is light");
  PASS(dark, "with a dark shadow under it");

  [icon release];
  [win release];
  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
  [arp release];
  return 0;
}
