/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop's colour has one source: the stored `backcolor` record, or
 * the default of the preferences description when none is stored, turned
 * into a colour by one function used by the desktop and the Preferences
 * window (S-DESK-029). */

#import "GWDesktopBackground.h"
#import "GWDesktopLayout.h"
#import "IconLayoutStubs.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

static BOOL Same(NSColor *a, NSColor *b)
{
  CGFloat r1, g1, b1, a1, r2, g2, b2, a2;
  [[a colorUsingColorSpaceName:NSCalibratedRGBColorSpace] getRed:&r1 green:&g1 blue:&b1 alpha:&a1];
  [[b colorUsingColorSpaceName:NSCalibratedRGBColorSpace] getRed:&r2 green:&g2 blue:&b2 alpha:&a2];
  return fabs(r1 - r2) < 0.001 && fabs(g1 - g2) < 0.001 && fabs(b1 - b2) < 0.001 &&
         fabs(a1 - a2) < 0.001;
}

int main(void)
{
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-bgc-%d", getpid()]];
  setenv("GNUSTEP_USER_DEFAULTS_DIR", [home fileSystemRepresentation], 1);
  @autoreleasepool {
    START_SET("S-DESK-029 one source for the desktop colour")
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:@{} forKey:@"desktopinfo"];
    NSDictionary *record = @{@"red" : @0.1, @"green" : @0.2, @"blue" : @0.3, @"alpha" : @0.5};
    NSColor *color = GWBackgroundColorFromRecord(record);
    PASS(Same(color, [NSColor colorWithCalibratedRed:0.1 green:0.2 blue:0.3 alpha:0.5]),
         "a record becomes its colour");
    PASS([GWBackgroundRecordFromColor(color) isEqual:record] ||
             Same(GWBackgroundColorFromRecord(GWBackgroundRecordFromColor(color)), color),
         "a colour round-trips through its record");
    NSDictionary *noAlpha = @{@"red" : @0.1, @"green" : @0.2, @"blue" : @0.3};
    PASS(Same(GWBackgroundColorFromRecord(noAlpha), [NSColor colorWithCalibratedRed:0.1
                                                                              green:0.2
                                                                               blue:0.3
                                                                              alpha:1]),
         "a missing alpha is opaque");

    NSColor *defaultColor =
        GWBackgroundColorFromRecord([GWPreferencesDescriptions defaultDesktopBackgroundColor]);
    GWDesktopLayout *layout = [[GWDesktopLayout alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)];
    PASS(Same(layout.backgroundColor, defaultColor), "the layout starts with the default colour");
    NSDictionary *none = [GWPreferencesDescriptions desktopBackgroundIn:defaults];
    PASS(Same(GWBackgroundColorFromRecord([none objectForKey:@"backcolor"]), defaultColor),
         "a removed backcolor reads as the default again");
    [defaults setObject:@{ @"backcolor" : record } forKey:@"desktopinfo"];
    PASS(Same(GWBackgroundColorFromRecord([[GWPreferencesDescriptions desktopBackgroundIn:defaults]
                  objectForKey:@"backcolor"]),
              color),
         "a stored backcolor wins");
    END_SET("S-DESK-029 one source for the desktop colour")
  }
  return 0;
}
