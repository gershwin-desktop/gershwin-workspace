/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_RunningMark.m - S-DOCK-059: the mark under a running application's
 * tile is the earlier Workspace's, read off the screen: a sunken box, black
 * and white, 4 by 2 pixels 2 pixels above the screen edge at scale 1 (of
 * which 3 differ from the Dock's grey) and 5 by 3 pixels 4 above it at 1.5
 * (Scale/t_ScaledRunningMark.m), centred on the tile.  The strip under the tile is grabbed before TextEdit starts and
 * once it runs; what changed is the mark. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "BounceSupport.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-059 the running mark")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    NSString *geometry;
    NSData *before = nil, *after = nil;
    const unsigned char *a, *b;
    NSRect frame;
    LBRegion r;
    Display *d;
    int height, i, j, minX = 1 << 20, maxX = -1, minY = 1 << 20, maxY = -1;
    int darkest = 255, lightest = 0, along, across, gap;
    double scale;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    d = XOpenDisplay([ShDisplay() UTF8String]);
    if (d == NULL || height <= 0)
      {
        SKIP("the display of the application cannot be read")
      }
    XSetErrorHandler(LBIgnoreErrors);
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    ShX(@"mousemove 400 300");
    [NSThread sleepForTimeInterval: 1.5];
    /* The Dock rests on the screen's edge once a stop or a bounce from an
     * earlier file is over: two reads of the tile agree and it sits at the
     * bottom, give or take the pixel of a scaled frame's rounding. */
    frame = NSZeroRect;
    for (i = 0; i < 50; i++)
      {
        NSRect was = frame;

        frame = NSRectFromString([ShTileNamed(client, @"TextEdit") objectForKey: WTPTileFrame]);
        if (i > 0 && NSEqualRects(frame, was) && !NSIsEmptyRect(frame) && NSMinY(frame) < 2)
          {
            break;
          }
        [NSThread sleepForTimeInterval: 0.2];
      }
    /* Tiles are 64 points; the screen tells the scale. */
    scale = NSHeight(frame) / 64.0;
    along = (int)floor(3 * scale) + 1;
    across = (int)lround(2 * scale);
    gap = (int)floor(2.5 * scale + 0.25);
    r.x = (int)NSMinX(frame);
    r.w = (int)NSWidth(frame);
    r.h = (int)(12 * scale);
    /* The strip ends at the screen's edge, where the mark is measured
     * from: the frame the old application reports for the tile can stand a
     * pixel off the edge at a scale factor (after the clicks of
     * t_ScaledDockClick) while the Dock itself rests on it. */
    r.y = height - r.h;
    if (!NSIsEmptyRect(frame) && NSMinY(frame) < 2)
      {
        before = LBGrab(d, r);
        ShX([NSString stringWithFormat: @"mousemove %d %d click 1 mousemove 400 300",
                                        (int)NSMidX(frame), height - (int)NSMidY(frame)]);
        for (i = 0; i < 100
               && ![[ShTileNamed(client, @"TextEdit") objectForKey: WTPTileRunning] boolValue]; i++)
          {
            [NSThread sleepForTimeInterval: 0.2];
          }
        /* The bounce and the pointer's label are over. */
        [NSThread sleepForTimeInterval: 3.0];
        ShX(@"mousemove 400 300");
        [NSThread sleepForTimeInterval: 1.0];
        after = LBGrab(d, r);
      }
    PASS(before != nil && after != nil,
         "the strip under the tile of TextEdit on a Dock at the bottom is read before and after (%s)",
         [NSStringFromRect(frame) UTF8String])
    if (before != nil && after != nil)
      {
        a = [before bytes];
        b = [after bytes];
        for (j = 0; j < r.h; j++)
          {
            for (i = 0; i < r.w; i++)
              {
                if (abs(a[j * r.w + i] - b[j * r.w + i]) > 20)
                  {
                    minX = MIN(minX, i);
                    maxX = MAX(maxX, i);
                    minY = MIN(minY, j);
                    maxY = MAX(maxY, j);
                    darkest = MIN(darkest, b[j * r.w + i]);
                    lightest = MAX(lightest, b[j * r.w + i]);
                  }
              }
          }
      }
    NSLog(@"scale %.2f: mark x %d-%d y %d-%d of %dx%d, darkest %d lightest %d",
          scale, minX, maxX, minY, maxY, r.w, r.h, darkest, lightest);
    /* At scale 1 the light right side of the box is the grey of the Dock
     * itself, so it does not show as a change. */
    if (across <= 2)
      {
        along--;
      }
    PASS(maxX - minX + 1 == along && maxY - minY + 1 == across,
         "what shows of the mark is %d by %d pixels (%d by %d)", along, across, maxX - minX + 1,
         maxY - minY + 1)
    PASS(r.h - 1 - maxY == gap, "it is %d pixels above the screen edge (%d)", gap, r.h - 1 - maxY)
    PASS(abs((minX + maxX + 1) - r.w) <= 2, "it is centred on the tile")
    PASS(darkest < 30 && lightest > 225, "it is black and white (%d, %d)", darkest, lightest)
    ShStopProgram(@"TextEdit", 10.0);
    XCloseDisplay(d);
  END_SET("S-DOCK-059 the running mark")

  [pool release];
  return 0;
}
