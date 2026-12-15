/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * t_FSNIconSelectionLook.m - a selected icon in an active window stands on
 * a grey box, its name in white on a rounded plate of the selection color,
 * as the classic desktop showed them.
 */
#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The icon view the icon asks for its colors. */
@interface TestContainer : NSView
@end

@implementation TestContainer
- (NSColor *)backgroundColor
{
  return [NSColor whiteColor];
}
- (BOOL)drawsSelectionInactive
{
  return NO;
}
@end

@interface FSNIcon (TestAccess)
- (NSRect)testLabelRect;
@end

@implementation FSNIcon (TestAccess)
- (NSRect)testLabelRect
{
  return labelRect;
}
@end

static NSColor *pixel(NSBitmapImageRep *rep, NSView *view, CGFloat x, CGFloat y)
{
  NSInteger py = [view isFlipped] ? (NSInteger)y : [rep pixelsHigh] - 1 - (NSInteger)y;

  return [[rep colorAtX:(NSInteger)x y:py] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
}

static BOOL isGrey(NSColor *c)
{
  return fabs([c redComponent] - [c blueComponent]) < 0.04 &&
         fabs([c greenComponent] - [c blueComponent]) < 0.04 && [c redComponent] < 0.97;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"MMMMMM %d", (int)getpid()]];
  NSWindow *win;
  TestContainer *box;
  FSNIcon *icon;
  NSBitmapImageRep *rep;
  NSRect lr;
  NSRect ib;
  NSColor *plate;
  NSColor *edge;
  NSColor *selection;
  BOOL white = NO;
  NSInteger x, y;

  [NSApplication sharedApplication];
  [@"x" writeToFile:path atomically:NO];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 140, 100)
                                    styleMask:NSBorderlessWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  box = [[[TestContainer alloc] initWithFrame:NSMakeRect(0, 0, 140, 100)] autorelease];
  [[win contentView] addSubview:box];
  icon = [[FSNIcon alloc] initForNode:[FSNode nodeWithPath:path]
                         nodeInfoType:FSNInfoNameType
                         extendedType:nil
                             iconSize:48
                         iconPosition:NSImageAbove
                            labelFont:[NSFont systemFontOfSize:12]
                            textColor:[NSColor controlTextColor]
                            gridIndex:NSNotFound
                            dndSource:NO
                            acceptDnd:NO
                            slideBack:NO];
  [box addSubview:icon];
  [icon decorate];
  [icon setFrame:NSMakeRect(0, 0, 140, 100)];
  [icon select];

  [icon lockFocus];
  [[NSColor whiteColor] set];
  NSRectFill([icon bounds]);
  [icon drawRect:[icon bounds]];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[icon bounds]] autorelease];
  [icon unlockFocus];

  lr = [icon testLabelRect];
  ib = [icon iconBounds];
  selection = [FSNSelectionPlateColor(YES) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

  /* Looked for along the name's middle row rather than at one point: where
   * the first glyph starts depends on the font, and a point on a glyph is
   * the name's white, not the plate behind it. */
  plate = nil;
  for (x = (NSInteger)NSMinX(lr); plate == nil && x < (NSInteger)NSMaxX(lr); x++) {
    NSColor *c = pixel(rep, icon, x, NSMidY(lr));

    if (fabs([c blueComponent] - [selection blueComponent]) < 0.05 &&
        fabs([c redComponent] - [selection redComponent]) < 0.05) {
      plate = c;
    }
  }
  PASS(plate != nil, "the name stands on the color of a selected list row");
  /* The plate reaches past the label by its padding, its corner too. */
  PASS([pixel(rep, icon, NSMinX(lr) - FSNNamePlatePadding(NSHeight(lr)), NSMinY(lr)) redComponent] >
           0.95,
       "the plate is rounded, its corners left out");
  edge = pixel(rep, icon, NSMinX(lr) - 1, NSMidY(lr));
  PASS(fabs([edge blueComponent] - [selection blueComponent]) < 0.05 &&
           fabs([edge redComponent] - [selection redComponent]) < 0.05,
       "and wider than the name, leaving room left and right of it");
  for (y = (NSInteger)NSMinY(lr); y < (NSInteger)NSMaxY(lr); y++) {
    for (x = (NSInteger)(NSMinX(lr) + NSHeight(lr)); x < (NSInteger)(NSMaxX(lr) - NSHeight(lr));
         x++) {
      NSColor *c = pixel(rep, icon, x, y);

      if ([c redComponent] > 0.9 && [c greenComponent] > 0.9 && [c blueComponent] > 0.9) {
        white = YES;
      }
    }
  }
  PASS(white, "the name is white on it");
  PASS(isGrey(pixel(rep, icon, NSMinX(ib) - 2, NSMidY(ib))),
       "the icon stands on a grey box, not a colored one");

  [icon release];
  [win release];
  [[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
  [arp release];
  return 0;
}
