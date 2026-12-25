/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which view each icon of a Trash flight leaves from (S-OPS-409,
 * S-PLAT-312): every path flies once, from the first view that shows it,
 * and a flight with no target or with reduced motion hides nothing. */

#include "GWTrashFlight.m"
#include "GWTrashFlightPath.m"
#import "Testing.h"

/* The flight's pictures and motion setting come from the application;
 * these tests look at the plan only. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

static BOOL reducedMotion;

BOOL GWReducedMotion(void)
{
  return reducedMotion;
}

/* A view that shows some paths at fixed rectangles. */
@interface FakeSource : NSObject <GWTrashFlightSource>
@property (nonatomic, copy) NSDictionary *shown;
@property (nonatomic) NSUInteger asked;
@property (nonatomic, copy) NSSet *flying;
@property (nonatomic) BOOL toldFlying;
@end

@implementation FakeSource
@synthesize shown, asked, flying, toldFlying;

- (NSDictionary *)flightRectsForPaths:(NSArray *)paths
{
  asked++;
  NSMutableDictionary *rects = [NSMutableDictionary dictionary];
  for (NSString *path in paths) {
    if ([shown objectForKey:path] != nil) {
      [rects setObject:[shown objectForKey:path] forKey:path];
    }
  }
  return rects;
}

- (void)setFlyingPaths:(NSSet *)paths
{
  self.toldFlying = YES;
  self.flying = paths;
}
@end

/* Equal but for the rounding of a division. */
static BOOL Near(NSRect a, NSRect b)
{
  return fabs(NSMinX(a) - NSMinX(b)) < 0.001 && fabs(NSMinY(a) - NSMinY(b)) < 0.001 &&
         fabs(NSWidth(a) - NSWidth(b)) < 0.001 && fabs(NSHeight(a) - NSHeight(b)) < 0.001;
}

static FakeSource *Source(NSArray *paths)
{
  FakeSource *source = [[FakeSource new] autorelease];
  NSMutableDictionary *shown = [NSMutableDictionary dictionary];
  for (NSString *path in paths) {
    [shown setObject:[NSValue valueWithRect:NSMakeRect(10, 10, 48, 48)] forKey:path];
  }
  source.shown = shown;
  return source;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  FakeSource *key = Source(@[ @"/a", @"/b" ]);
  FakeSource *other = Source(@[ @"/b", @"/c" ]);
  FakeSource *desktop = Source(@[ @"/d" ]);
  NSArray *plan = nil;

  START_SET("the plan")
  plan = GWTrashFlightPlan(@[ key, other, desktop ], @[ @"/a", @"/b", @"/c" ]);
  PASS([plan count] == 2, "views that show none of the paths are left out")
  PASS([[plan objectAtIndex:0] objectAtIndex:0] == key &&
           [[[[plan objectAtIndex:0] objectAtIndex:1] allKeys] count] == 2,
       "the first view flies every path it shows")
  PASS([[[[plan objectAtIndex:1] objectAtIndex:1] allKeys] isEqual:@[ @"/c" ]],
       "a later view flies only what is left, so no icon flies twice")
  PASS(key.asked == 1 && other.asked == 1 && desktop.asked == 0,
       "each view is asked once, and none once every path has a view")
  plan = GWTrashFlightPlan(@[ desktop ], @[ @"/x" ]);
  PASS([plan count] == 0, "a path no view shows does not fly")
  END_SET("the plan")

  START_SET("no flight")
  [GWTrashFlight flyPaths:@[ @"/d" ] fromSources:@[ desktop ] toRect:NSZeroRect];
  PASS(!desktop.toldFlying, "without a Trash on screen nothing is hidden")
  reducedMotion = YES;
  [GWTrashFlight flyPaths:@[ @"/d" ] fromSources:@[ desktop ] toRect:NSMakeRect(500, 0, 48, 48)];
  PASS(!desktop.toldFlying, "with reduced motion nothing is hidden")
  END_SET("no flight")

  START_SET("S-PLAT-206 the icon's place in the overlay")
  {
    NSRect shape, drawn;
    /* Device pixels throughout: the overlay's frame and the icon. */
    NSRect frame = NSMakeRect(100, 100, 400, 300);
    NSRect icon = NSMakeRect(300, 200, 72, 72);
    GWTrashFlightPlace(icon, frame, 1, &shape, &drawn);
    PASS(NSEqualRects(shape, NSMakeRect(200, 128, 72, 72)),
         "unscaled, the shape is the icon from the window's top left");
    PASS(NSEqualRects(drawn, NSMakeRect(200, 100, 72, 72)),
         "unscaled, the view draws it from the bottom left");
    GWTrashFlightPlace(icon, frame, 1.5, &shape, &drawn);
    PASS(NSEqualRects(shape, NSMakeRect(200, 128, 72, 72)),
         "scaled, the shape stays where the icon is on the screen, in pixels (%s)",
         [NSStringFromRect(shape) UTF8String]);
    PASS(Near(drawn, NSMakeRect(200 / 1.5, 100 / 1.5, 48, 48)),
         "scaled, the view draws it in points (%s)", [NSStringFromRect(drawn) UTF8String]);
  }
  END_SET("S-PLAT-206 the icon's place in the overlay")

  START_SET("S-OPS-409 the flight's clock starts at its first frame on screen")
  {
    NSTimeInterval began = 0;
    PASS(GWTrashFlightProgress(&began, 100.0, NO) == 0 && began == 0,
         "the frame drawn before the overlay shows is the icon's place and starts no clock");
    /* A slow start: the overlay was shown, then the move itself held the
     * run loop before the first frame. */
    PASS(GWTrashFlightProgress(&began, 100.25, YES) == 0 && began == 100.25,
         "the first frame on screen is still the icon's place, and starts the clock");
    PASS(fabs(GWTrashFlightProgress(&began, 100.55, YES) - 0.5) < 0.001,
         "then the flight goes on from there");
    PASS(GWTrashFlightProgress(&began, 100.9, YES) >= 1, "and lands after its full duration");
  }
  END_SET("S-OPS-409 the flight's clock starts at its first frame on screen")

  [pool release];
  return 0;
}
