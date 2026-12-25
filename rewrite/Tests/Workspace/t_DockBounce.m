/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The bounce of a launching tile (S-DOCK-022): its height, rhythm and
 * curve, the side it goes to, and when it ends (S-DOCK-021, S-DOCK-023). */

#include "GWDockBounce.m"
#include "GWDockWindowMatch.m"
#import "Testing.h"

/* Answers what the bounce reads of a client window. */
@interface FakeWindow : NSObject
@property (nonatomic, copy) NSString *windowClass;
@property (nonatomic, copy) NSString *windowInstance;
@property (nonatomic) int pid;
@property (nonatomic) BOOL skipsTaskbar;
@property (nonatomic) BOOL hidden;
@property (nonatomic) BOOL mapped;
@end

@implementation FakeWindow
@synthesize windowClass, windowInstance, pid, skipsTaskbar, hidden, mapped;
@end

static FakeWindow *Window(NSString *instance, int pid)
{
  FakeWindow *window = [[FakeWindow new] autorelease];
  window.windowClass = @"GNUstep";
  window.windowInstance = instance;
  window.pid = pid;
  window.mapped = YES;
  return window;
}

static BOOL Near(CGFloat a, CGFloat b)
{
  return fabs(a - b) < 0.01;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  /* Measured on the earlier Workspace: the icon rises 17 points (26 pixels
   * at scale 1.5) in a hop of 0.4 s that starts every 0.9 s, on a thrown
   * body's arc. */
  START_SET("S-DOCK-022 the bounce curve")
  PASS(Near(GWDockBouncePeriod, 0.9) && Near(GWDockBounceHopTime, 0.4),
       "a hop of 0.4 s starts every 0.9 s");
  PASS(Near(GWDockBounceLift(0), 0), "the bounce starts from rest");
  PASS(Near(GWDockBounceLift(0.2), 17), "the top of the hop is 17 points up");
  PASS(Near(GWDockBounceLift(0.1), 12.75) && Near(GWDockBounceLift(0.05), 7.4375),
       "it rises fast and slows near the top, as a thrown body does");
  PASS(Near(GWDockBounceLift(0.1), GWDockBounceLift(0.3)), "it falls as it rose");
  PASS(Near(GWDockBounceLift(0.4), 0) && Near(GWDockBounceLift(0.6), 0) &&
           Near(GWDockBounceLift(0.89), 0),
       "it rests for the rest of the period");
  PASS(Near(GWDockBounceLift(0.9 * 5 + 0.1), 12.75), "every period hops the same");
  PASS(Near(GWDockBounceLift(-1), 0), "nothing hops before the bounce starts");
  END_SET("S-DOCK-022 the bounce curve")

  START_SET("S-DOCK-022 the bounce goes away from the screen edge")
  NSRect icon = NSMakeRect(100, 10, 48, 48);
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeBottom), NSMakeRect(100, 27, 48, 48)),
       "a Dock at the bottom bounces up");
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeLeft), NSMakeRect(117, 10, 48, 48)),
       "a Dock on the left bounces to the right");
  PASS(NSEqualRects(GWDockBouncedRect(icon, 17, GWScreenEdgeRight), NSMakeRect(83, 10, 48, 48)),
       "a Dock on the right bounces to the left");
  END_SET("S-DOCK-022 the bounce goes away from the screen edge")

  START_SET("S-DOCK-022 a bounce ends at the first window")
  NSTimeInterval s = 1000;
  GWDockBounce *bounce = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  PASS([bounce isBouncingAt:s] && !bounce.settled, "a bounce starts with the launch request");
  PASS([bounce isBouncingAt:s + 0.9 * 10] && Near([bounce liftAt:s + 9.2], 17),
       "it goes on while nothing is seen");
  [bounce handleEvent:GWDockBounceEventWindowShown at:s + 9.1];
  PASS(bounce.settled, "a window settles the launch");
  PASS([bounce isBouncingAt:s + 9.35] && Near([bounce liftAt:s + 9.2], 17),
       "the hop in the air when the window shows lands");
  PASS(![bounce isBouncingAt:s + 9.4] && Near([bounce liftAt:s + 9.95], 0) &&
           Near([bounce liftAt:s + 10.0], 0),
       "and no other hop starts");

  GWDockBounce *resting = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  [resting handleEvent:GWDockBounceEventWindowShown at:s + 0.6];
  PASS(![resting isBouncingAt:s + 0.6] && Near([resting liftAt:s + 0.95], 0),
       "a window that shows during a pause stops the bounce there");

  GWDockBounce *at = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  [at handleEvent:GWDockBounceEventWindowShown at:s];
  PASS([at isBouncingAt:s + 0.2] && Near([at liftAt:s + 0.2], 17) && ![at isBouncingAt:s + 0.4],
       "a window seen as the bounce starts gives one whole hop");
  END_SET("S-DOCK-022 a bounce ends at the first window")

  START_SET("S-DOCK-023 a bounce ends with the process and in time")
  NSTimeInterval s = 2000;
  GWDockBounce *ended = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  [ended handleEvent:GWDockBounceEventEnded at:s + 0.1];
  PASS(ended.settled && ![ended isBouncingAt:s + 0.1] && Near([ended liftAt:s + 0.1], 0),
       "the end of the process stops the bounce at once, in the air too");
  [ended handleEvent:GWDockBounceEventWindowShown at:s + 0.2];
  PASS(![ended isBouncingAt:s + 0.2], "nothing starts it again");

  GWDockBounce *registered = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  [registered handleEvent:GWDockBounceEventRegistered at:s + 1];
  PASS(!registered.settled && [registered isBouncingAt:s + 1 + GWDockBounceRegisteredGrace - 0.05],
       "a registered application bounces on while its window is on its way");
  PASS(![registered isBouncingAt:s + 1 + GWDockBounceRegisteredGrace + 0.4],
       "one that shows no window stops after the grace period");
  PASS(GWDockBounceRegisteredGrace > 0 && GWDockBounceRegisteredGrace <= 3,
       "the grace period is a few seconds");
  GWDockBounce *shown = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  [shown handleEvent:GWDockBounceEventRegistered at:s + 1];
  [shown handleEvent:GWDockBounceEventWindowShown at:s + 1.5];
  PASS(![shown isBouncingAt:s + 1.5], "its window stops it before that");

  GWDockBounce *silent = [[[GWDockBounce alloc] initWithStart:s] autorelease];
  PASS(Near(GWDockBounceTimeout, 30), "a launch that shows nothing gets 30 seconds");
  PASS([silent isBouncingAt:s + GWDockBounceTimeout - 0.5],
       "a launch that shows nothing bounces until the time is up");
  PASS(![silent isBouncingAt:s + GWDockBounceTimeout + 0.4] &&
           Near([silent liftAt:s + GWDockBounceTimeout + 0.45], 0),
       "then it lands and stops");
  END_SET("S-DOCK-023 a bounce ends with the process and in time")

  START_SET("S-DOCK-025 the window that ends a bounce")
  NSArray *names = @[ @"textedit" ];
  NSSet *processes = [NSSet setWithObjects:@100, @101, nil];
  PASS(GWDockBounceWindowShown(@[ Window(@"Other", 101) ], processes, names),
       "a window of the launched process or one it started");
  PASS(GWDockBounceWindowShown(@[ Window(@"TextEdit", 0) ], processes, names),
       "a window that names the application, its process unknown");
  PASS(GWDockBounceWindowShown(@[ Window(@"Text_Edit", 7) ], [NSSet set], names),
       "a window that names the application when no process is known");
  PASS(!GWDockBounceWindowShown(@[ Window(@"Other", 7) ], processes, names),
       "not a window of another program");
  FakeWindow *skips = Window(@"TextEdit", 100);
  skips.skipsTaskbar = YES;
  FakeWindow *hidden = Window(@"TextEdit", 100);
  hidden.hidden = YES;
  FakeWindow *unmapped = Window(@"TextEdit", 100);
  unmapped.mapped = NO;
  PASS(!GWDockBounceWindowShown(@[ skips, hidden, unmapped ], processes, names),
       "not a helper window, a minimized one or one that is not on the screen");
  PASS(!GWDockBounceWindowShown(nil, processes, names), "no window, no end");
  END_SET("S-DOCK-025 the window that ends a bounce")

  [pool release];
  return 0;
}
