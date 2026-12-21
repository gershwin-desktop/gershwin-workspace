/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-C-0024 (S-VIEW-011): the system publishes no exact label colours, so
 * the table is our own choice; what is fixed is the label numbers (1 gray
 * to 7 orange) and that each number reads as its colour. */

#import "GWLabelDot.h"
#import "Testing.h"

static NSColor *Rgb(GWLabel label)
{
  return [GWLabelColor(label) colorUsingColorSpaceName:NSCalibratedRGBColorSpace];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-C-0024 S-VIEW-011 the label numbers map to colours of the right family")
  NSColor *gray = Rgb(GWLabelGray);
  PASS(fabs([gray redComponent] - [gray greenComponent]) < 0.02 &&
           fabs([gray greenComponent] - [gray blueComponent]) < 0.02,
       "1 is gray");
  PASS([Rgb(GWLabelGreen) greenComponent] > [Rgb(GWLabelGreen) redComponent] &&
           [Rgb(GWLabelGreen) greenComponent] > [Rgb(GWLabelGreen) blueComponent],
       "2 is green");
  PASS([Rgb(GWLabelPurple) redComponent] > [Rgb(GWLabelPurple) greenComponent] &&
           [Rgb(GWLabelPurple) blueComponent] > [Rgb(GWLabelPurple) greenComponent],
       "3 is purple");
  PASS([Rgb(GWLabelBlue) blueComponent] > [Rgb(GWLabelBlue) redComponent] &&
           [Rgb(GWLabelBlue) blueComponent] > [Rgb(GWLabelBlue) greenComponent],
       "4 is blue");
  PASS([Rgb(GWLabelYellow) redComponent] > 0.8 && [Rgb(GWLabelYellow) greenComponent] > 0.8 &&
           [Rgb(GWLabelYellow) blueComponent] < 0.5,
       "5 is yellow");
  PASS([Rgb(GWLabelRed) redComponent] > 0.8 && [Rgb(GWLabelRed) greenComponent] < 0.5 &&
           [Rgb(GWLabelRed) blueComponent] < 0.5,
       "6 is red");
  PASS([Rgb(GWLabelOrange) redComponent] > 0.8 && [Rgb(GWLabelOrange) greenComponent] > 0.4 &&
           [Rgb(GWLabelOrange) greenComponent] < 0.8 && [Rgb(GWLabelOrange) blueComponent] < 0.5,
       "7 is orange");
  for (NSInteger a = GWLabelGray; a <= GWLabelOrange; a++) {
    for (NSInteger b = a + 1; b <= GWLabelOrange; b++) {
      NSColor *first = Rgb((GWLabel)a), *second = Rgb((GWLabel)b);
      PASS(fabs([first redComponent] - [second redComponent]) +
                   fabs([first greenComponent] - [second greenComponent]) +
                   fabs([first blueComponent] - [second blueComponent]) >
               0.2,
           "no two labels share a colour");
    }
  }
  END_SET("Q-C-0024 S-VIEW-011 the label numbers map to colours of the right family")

  [pool release];
  return 0;
}
