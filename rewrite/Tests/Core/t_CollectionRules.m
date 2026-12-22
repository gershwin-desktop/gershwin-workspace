/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Type-ahead, arrow keys, the icon grid and decoration text
 * (S-CORE-065, S-CORE-072, S-CORE-073, S-VIEW-003, S-VIEW-013, S-VIEW-032,
 * S-VIEW-121). */

#import "GWCollectionRules.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSArray *Rects(void)
{
  /* Three in a row, one below the first, one off course to the right. */
  return [NSArray arrayWithObjects:[NSValue valueWithRect:NSMakeRect(0, 0, 50, 50)],
                                   [NSValue valueWithRect:NSMakeRect(100, 0, 50, 50)],
                                   [NSValue valueWithRect:NSMakeRect(200, 0, 50, 50)],
                                   [NSValue valueWithRect:NSMakeRect(0, 100, 50, 50)],
                                   [NSValue valueWithRect:NSMakeRect(130, 70, 50, 50)], nil];
}

int main(void)
{
  @autoreleasepool {
    START_SET("type-ahead")
    NSArray *names =
        [NSArray arrayWithObjects:@"alpha.txt", @"beta.txt", @"Gamma.txt", @"gemini", nil];
    GWTypeSelect *t = [[[GWTypeSelect alloc] init] autorelease];
    PASS([t indexAfterTyping:@"g" atTime:10 inNames:names] == 2,
         "g selects the first g name, case ignored")
    PASS([t indexAfterTyping:@"e" atTime:10.5 inNames:names] == 3,
         "ge within the timeout selects gemini")
    PASS([t indexAfterTyping:@"b" atTime:12 inNames:names] == 1,
         "after the timeout the prefix starts again")
    [t reset];
    PASS([t indexAfterTyping:@"c" atTime:20 inNames:names] == 2, "no match: the name that follows")
    [t reset];
    PASS([t indexAfterTyping:@"z" atTime:30 inNames:names] == 3, "nothing follows: the last name")
    [t reset];
    PASS(![t isTypingAtTime:40], "no run is open after a reset")
    [t indexAfterTyping:@"g" atTime:50 inNames:names];
    PASS([t isTypingAtTime:50.5], "a run is open after a letter, so a space is text")
    PASS(![t isTypingAtTime:52], "and closed after the timeout")
    [t reset];
    PASS([t indexAfterTyping:@" " atTime:40 inNames:names] == NSNotFound,
         "a leading space is no text")
    PASS([t indexAfterTyping:@"\r" atTime:41 inNames:names] == NSNotFound, "nor is a control key")
    END_SET("type-ahead")

    START_SET("arrow keys")
    PASS(GWNearestRectInDirection(Rects(), 0, 1) == 1, "right goes to the neighbour in line")
    PASS(GWNearestRectInDirection(Rects(), 0, 3) == 3, "down goes to the one below")
    PASS(GWNearestRectInDirection(Rects(), 2, 1) == NSNotFound, "nothing to the right of the last")
    PASS(GWNearestRectInDirection(Rects(), 3, 0) == NSNotFound,
         "left of the first column: nothing, no wrap")
    PASS(GWNearestRectInDirection(Rects(), 1, 3) == 4,
         "an icon off course still counts within 45 degrees")
    END_SET("arrow keys")

    START_SET("icon grid")
    GWIconGrid *g = [[[GWIconGrid alloc] init] autorelease];
    g.cellWidth = 100;
    g.cellHeight = 100;
    g.margin = 0;
    g.iconOffset = NSMakePoint(50, 40);
    g.width = 300;
    NSArray *places =
        [g placesForStoredPlaces:[NSArray arrayWithObjects:[NSNull null], [NSNull null],
                                                           [NSNull null], [NSNull null], nil]];
    PASS(NSEqualPoints([[places objectAtIndex:2] pointValue], NSMakePoint(250, 40)) &&
             NSEqualPoints([[places objectAtIndex:3] pointValue], NSMakePoint(50, 140)),
         "S-VIEW-003 icons fill in reading order")
    NSValue *spot = [NSValue valueWithPoint:NSMakePoint(53, 44)];
    places = [g placesForStoredPlaces:[NSArray arrayWithObjects:spot, spot, [NSNull null], nil]];
    PASS(NSEqualPoints([[places objectAtIndex:0] pointValue], NSMakePoint(53, 44)),
         "S-VIEW-012 a stored place is kept exactly")
    PASS(!NSEqualPoints([[places objectAtIndex:1] pointValue], NSMakePoint(53, 44)),
         "S-VIEW-032 the second claim of one place falls back to the grid")
    PASS(NSEqualPoints([[places objectAtIndex:1] pointValue], NSMakePoint(150, 40)) &&
             NSEqualPoints([[places objectAtIndex:2] pointValue], NSMakePoint(250, 40)),
         "automatic icons skip the cell a placed icon holds")
    g.snapToGrid = YES;
    places = [g placesForStoredPlaces:[NSArray arrayWithObjects:spot, spot, nil]];
    PASS(NSEqualPoints([[places objectAtIndex:0] pointValue], NSMakePoint(50, 40)) &&
             NSEqualPoints([[places objectAtIndex:1] pointValue], NSMakePoint(50, 40)),
         "S-VIEW-013 snapping draws at the cell centre and two icons may share it")
    g.snapToGrid = NO;
    g.arranged = YES;
    places = [g placesForStoredPlaces:[NSArray arrayWithObjects:[NSNull null], spot, nil]];
    PASS(NSEqualPoints([[places objectAtIndex:1] pointValue], NSMakePoint(150, 40)),
         "S-VIEW-015 an arrangement ignores stored places")
    END_SET("icon grid")

    START_SET("decoration text")
    PASS([GWSizeText(0) isEqual:@"Zero bytes"], "S-VIEW-121 no bytes read Zero bytes")
    PASS([GWSizeText(999) isEqual:@"999 bytes"], "bytes below 1000")
    PASS([GWSizeText(4000) isEqual:@"4 KB"], "KB without a fraction")
    PASS([GWSizeText(4096) isEqual:@"4 KB"] && [GWSizeText(1400) isEqual:@"1 KB"] &&
             [GWSizeText(1600) isEqual:@"2 KB"],
         "S-VIEW-121 KB are rounded, so a 4096 byte block is 4 KB")
    PASS([GWSizeText(1000000) isEqual:@"1 MB"], "no .0")
    PASS([GWSizeText(5500000) isEqual:@"5.5 MB"], "one decimal below 10")
    PASS([GWSizeText(55000000) isEqual:@"55 MB"], "no decimal from 10")
    PASS([GWItemCountText(0) isEqual:@"Zero items"] && [GWItemCountText(1) isEqual:@"1 item"] &&
             [GWItemCountText(7) isEqual:@"7 items"],
         "item counts")
    NSString *plain = GWDateText([NSDate dateWithTimeIntervalSince1970:1577880000], NO);
    PASS([plain rangeOfString:@","].location == NSNotFound &&
             [[plain componentsSeparatedByString:@" "] count] >= 2,
         "S-VIEW-118 the plain date joins date and time with a space")
    NSString *today = GWDateText([NSDate date], YES);
    PASS([today hasPrefix:@"Today "] && [today rangeOfString:@","].location == NSNotFound,
         "S-VIEW-118 the relative date has no comma")
    END_SET("decoration text")

    START_SET("S-VIEW-119 date cell too narrow")
    NSDate *old = [NSDate dateWithTimeIntervalSince1970:1577880000];
    /* One unit of width per character. */
    CGFloat (^measure)(NSString *) = ^CGFloat(NSString *text) {
      return (CGFloat)[text length];
    };
    NSString *whole = GWDateText(old, NO);
    NSString *day = [[whole componentsSeparatedByString:@" "] objectAtIndex:0];
    PASS([GWDateTextFitting(old, NO, [whole length], measure) isEqual:whole],
         "a date that fits is shown whole")
    PASS([GWDateTextFitting(old, NO, [whole length] - 1, measure) isEqual:day],
         "a cell too narrow drops the time first")
    PASS([GWDateTextFitting(old, NO, 1, measure) isEqual:day],
         "a cell too narrow even for the day shows the numeric short date")
    NSString *now = GWDateText([NSDate date], YES);
    NSString *word = GWDateTextFitting([NSDate date], YES, [now length] - 1, measure);
    PASS([word isEqual:@"Today"], "Today loses its time first")
    NSString *numeric = GWDateTextFitting([NSDate date], YES, 1, measure);
    PASS(![numeric isEqual:@"Today"] && [numeric rangeOfString:@"/"].location != NSNotFound,
         "then Today gives way to the numeric short date")
    END_SET("S-VIEW-119 date cell too narrow")

    START_SET("S-CORE-080 names a rename refuses")
    PASS(GWNameIsUsable(@"Report 2.txt") && GWNameIsUsable(@".hidden"), "plain names are taken");
    PASS(!GWNameIsUsable(@"") && !GWNameIsUsable(@".") && !GWNameIsUsable(@".."),
         "nor are empty, . and ..");
    PASS(!GWNameIsUsable(@"a/b") && !GWNameIsUsable(@"a:b"), "nor a slash or a colon");
    PASS(!GWNameIsUsable(@"two\nlines") && !GWNameIsUsable(@"tab\there"),
         "nor a control character");
    PASS(GWNameIsUsable([@"" stringByPaddingToLength:255 withString:@"x" startingAtIndex:0]) &&
             !GWNameIsUsable([@"" stringByPaddingToLength:256 withString:@"x" startingAtIndex:0]),
         "at most 255 bytes");
    PASS(!GWNameIsUsable([@"" stringByPaddingToLength:128 withString:@"\u00e9" startingAtIndex:0]),
         "counted in UTF-8");
    END_SET("S-CORE-080 names a rename refuses")
  }
  return 0;
}
