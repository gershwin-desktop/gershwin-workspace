/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The rubber band is a grey outline over a faint grey wash, whatever lies
 * under it (S-CORE-061). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWImageDrawing.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("S-CORE-061 the band is grey")
    if (!StartApplicationServer()) {
      SKIP("no Xvfb could start")
    }
    NSBitmapImageRep *rep = GWBitmapByDrawing(NSMakeSize(40, 40), ^{
      [[NSColor whiteColor] set];
      NSRectFill(NSMakeRect(0, 0, 40, 40));
      GWDrawBand(NSMakeRect(10, 10, 20, 20));
    });
    NSColor *inside = [[rep colorAtX:20 y:20] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    NSColor *edge = [[rep colorAtX:10 y:20] colorUsingColorSpaceName:NSDeviceRGBColorSpace];
    PASS(fabs([inside redComponent] - [inside blueComponent]) < 0.02 &&
             [inside redComponent] < 0.97 && [inside redComponent] > 0.8,
         "the wash is a faint grey (%g %g)", [inside redComponent], [inside blueComponent]);
    PASS(fabs([edge redComponent] - [edge blueComponent]) < 0.02 && [edge redComponent] < 0.5,
         "the outline is a dark grey (%g %g)", [edge redComponent], [edge blueComponent]);
    END_SET("S-CORE-061 the band is grey")
  }
  return 0;
}
