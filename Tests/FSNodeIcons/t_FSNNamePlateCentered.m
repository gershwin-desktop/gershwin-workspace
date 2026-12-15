/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_FSNNamePlateCentered.m - the plate behind a selected icon's name has
 * as much room above the capitals as under the baseline, on one line and
 * on two, whatever theme draws the text, and the two lines of a long name
 * are set closer than the font's own line height.
 */
#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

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

/* Rows of the drawn icon, top first: where the plate is and where the
 * text of the name is. A name in capitals has no descenders, so its text
 * runs from the capitals' top to the baseline. */
typedef struct {
  NSInteger plateTop, plateBottom;
  NSInteger textRows[2][2];
  NSInteger lines;
} Measure;

/* Whether a pixel is the given color, on all three components. */
static BOOL near(NSColor *c, NSColor *ref, CGFloat tolerance)
{
  return fabs([c redComponent] - [ref redComponent]) < tolerance
         && fabs([c greenComponent] - [ref greenComponent]) < tolerance
         && fabs([c blueComponent] - [ref blueComponent]) < tolerance;
}

/* The first bitmap row, counted from the top, under the icon's image. */
static NSInteger labelTopRow(FSNIcon *icon, NSBitmapImageRep *rep)
{
  NSRect image = [icon iconBounds];

  return [icon isFlipped] ? (NSInteger)ceil(NSMaxY(image))
                          : [rep pixelsHigh] - (NSInteger)floor(NSMinY(image));
}

static Measure measure(NSString *name, BOOL wraps)
{
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"plate-%d", (int)getpid()]];
  NSString *path = [dir stringByAppendingPathComponent:name];
  NSColor *sel = [FSNSelectionPlateColor(YES) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  NSColor *ink =
      [FSNSelectionPlateTextColor(YES) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
  /* Around the icon a color that is neither the plate's nor its text's,
   * whatever the theme makes those: the default theme's plate is white. */
  NSColor *back = [NSColor colorWithCalibratedRed:1.0 green:0.0 blue:1.0 alpha:1.0];
  NSWindow *win;
  TestContainer *box;
  FSNIcon *icon;
  NSBitmapImageRep *rep;
  Measure m = {-1, -1, {{-1, -1}, {-1, -1}}, 0};
  NSInteger x, y;
  BOOL inText = NO;

  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"x" writeToFile:path atomically:NO];
  win = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 140, 120)
                                    styleMask:NSBorderlessWindowMask
                                      backing:NSBackingStoreBuffered
                                        defer:NO];
  box = [[[TestContainer alloc] initWithFrame:NSMakeRect(0, 0, 140, 120)] autorelease];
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
  [icon setWrapsLabel:wraps];
  [icon decorate];
  [icon setFrame:NSMakeRect(0, 0, 140, 120)];
  [icon select];
  [icon lockFocus];
  [back set];
  NSRectFill([icon bounds]);
  [icon drawRect:[icon bounds]];
  rep = [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[icon bounds]] autorelease];
  [icon unlockFocus];

  /* Below the icon image only: rows of the label. The image's own colors
   * depend on the icon theme and could pass for the plate's. */
  for (y = labelTopRow(icon, rep); y < [rep pixelsHigh]; y++) {
    BOOL plate = NO, text = NO;
    NSInteger left = -1, right = -1;

    for (x = 0; x < [rep pixelsWide]; x++) {
      NSColor *c =
          [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

      if (near(c, sel, 0.05)) {
        if (left < 0) {
          left = x;
        }
        right = x;
      }
    }
    plate = (left >= 0);
    /* The text color between the plate's own edges on the row is the name's. */
    for (x = left + 1; plate && x < right; x++) {
      NSColor *c =
          [[rep colorAtX:x y:y] colorUsingColorSpaceName:NSCalibratedRGBColorSpace];

      if (near(c, ink, 0.15)) {
        text = YES;
      }
    }
    if (plate) {
      if (m.plateTop < 0) {
        m.plateTop = y;
      }
      m.plateBottom = y;
    }
    if (text && !inText && m.lines < 2) {
      m.textRows[m.lines][0] = y;
      inText = YES;
    }
    if (inText && text) {
      m.textRows[m.lines][1] = y;
    }
    if (inText && !text) {
      inText = NO;
      m.lines++;
    }
  }
  NSLog(@"%@: plate rows %ld-%ld, %ld lines of text at %ld-%ld and %ld-%ld", name,
        (long)m.plateTop, (long)m.plateBottom, (long)m.lines, (long)m.textRows[0][0],
        (long)m.textRows[0][1], (long)m.textRows[1][0], (long)m.textRows[1][1]);
  [icon release];
  [win release];
  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  return m;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFont *font;
  Measure one, two;
  NSInteger above, below;

  [NSApplication sharedApplication];
  font = [NSFont systemFontOfSize:12];

  START_SET("one line")
  one = measure(@"SYSTEM DISK", YES);
  above = one.textRows[0][0] - one.plateTop;
  below = one.plateBottom - one.textRows[0][1];
  PASS(one.lines == 1 && one.plateTop >= 0, "a plate with one line of name on it");
  PASS(labs(above - below) <= 1, "as much room over the capitals as under the baseline");
  PASS(above >= 1, "the capitals do not touch the plate's top");
  PASS(one.plateBottom - one.plateTop + 1 == (NSInteger)FSNNamePlateHeight(font),
       "the plate is as tall as the capitals and the room around them");
  END_SET("one line")

  START_SET("two lines")
  two = measure(@"QUARTERLY REPORT NORTHERN", YES);
  above = two.textRows[0][0] - two.plateTop;
  below = two.plateBottom - two.textRows[1][1];
  PASS(two.lines == 2, "a long name on two lines");
  PASS(labs(above - below) <= 1, "as much room over the first line as under the last");
  PASS(two.textRows[1][0] - two.textRows[0][0] == (NSInteger)FSNWrappedLinePitch(font),
       "the second line follows at the wrapped line pitch");
  PASS(FSNWrappedLinePitch(font) < ceil([font defaultLineHeightForFont]),
       "which is closer than the font's own line height");
  PASS(two.plateTop == one.plateTop, "the plate's top stays where a one line name has it");
  END_SET("two lines")

  START_SET("descenders")
  /* Lower case without dots: the text runs from the x-height down to
   * the descenders' tips. */
  one = measure(@"pygmy spy", YES);
  below = one.plateBottom - one.textRows[0][1];
  PASS(one.lines == 1, "a name with descenders on one line");
  PASS(below >= 2, "the descenders stay clear of the plate's edge");
  END_SET("descenders")

  [arp release];
  return 0;
}
