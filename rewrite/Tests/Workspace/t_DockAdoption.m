/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Applications running when Workspace starts are adopted by their window
 * (S-PLAT-504) and the adoption is bounded (S-PLAT-505). */

#import "GWDockAdoption.h"
#import <GWPlatform/GWPlatform.h>
#import "Testing.h"

static GWClientWindow *Window(NSString *windowClass, int pid, BOOL skips)
{
  return [[[GWClientWindow alloc] initWithID:1
                                       title:@"t"
                                       class:windowClass
                                    instance:windowClass
                                         pid:pid
                                      hidden:NO
                                skipsTaskbar:skips
                                      mapped:YES] autorelease];
}

/* Window number with process pid; hidden is _NET_WM_STATE_HIDDEN, shown a
 * window on the screen (not minimized whatever else says), secondary a
 * dialog. */
static GWClientWindow *Minimized(unsigned long number, int pid, BOOL hidden, BOOL shown,
                                 BOOL secondary)
{
  GWClientWindow *window = [[[GWClientWindow alloc] initWithID:number
                                                         title:@"t"
                                                         class:@"C"
                                                      instance:@"c"
                                                           pid:pid
                                                        hidden:hidden
                                                  skipsTaskbar:NO
                                                        mapped:shown] autorelease];
  window.secondary = secondary;
  return window;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-504 adoption by window class")
  NSArray *bundles = @[ @"/A/Fire Fox.app", @"/A/Gimp.app", @"/B/Gimp.app", @"/A/Mail.app" ];
  NSArray *windows = @[
    Window(@"Firefox", 10, NO), Window(@"Gimp", 11, NO), Window(@"Unknown", 12, NO),
    Window(@"mail", 0, NO), Window(@"Mail", 13, YES), Window(@"mail", 14, NO),
    Window(@"Firefox", 15, NO)
  ];
  NSArray *found = GWAdoptionsForWindows(windows, bundles);
  PASS([found count] == 2, "only the unambiguous applications with a process are adopted");
  PASS_EQUAL([[found objectAtIndex:0] objectForKey:@"path"], @"/A/Fire Fox.app",
             "a window class fitting one bundle adopts it");
  PASS([[[found objectAtIndex:0] objectForKey:@"pid"] intValue] == 10,
       "the first window decides the process");
  PASS_EQUAL([[found objectAtIndex:1] objectForKey:@"path"], @"/A/Mail.app",
             "windows without a process or off the taskbar are passed over");
  PASS([[[found objectAtIndex:1] objectForKey:@"pid"] intValue] == 14, "the later window serves");
  PASS([GWAdoptionsForWindows(windows, @[]) count] == 0, "no bundle adopts nothing");
  END_SET("S-PLAT-504 adoption by window class")

  START_SET("S-PLAT-505 bounded adoption")
  NSArray *adoptions = @[
    @{@"path" : @"/A/X.app", @"pid" : @5}, @{@"path" : @"/A/Y.app", @"pid" : @6}
  ];
  PASS([GWAdoptionsToApply(adoptions, 3, 4, @{}) count] == 0,
       "a result of a superseded scan is dropped");
  PASS([GWAdoptionsToApply(adoptions, 4, 4, @{}) count] == 2, "a current result is applied");
  NSArray *rest = GWAdoptionsToApply(adoptions, 4, 4, @{ @"/A/X.app" : @77 });
  PASS([rest count] == 1 && [[[rest objectAtIndex:0] objectForKey:@"path"] isEqual:@"/A/Y.app"],
       "an application whose process is known is left alone");
  PASS(GWLaunchNoticeIsRedundant(77) && !GWLaunchNoticeIsRedundant(0),
       "a launch notice for a tile with a process is ignored");
  GWScanSchedule *schedule = [[[GWScanSchedule alloc] initWithFirstDelay:0.5] autorelease];
  NSUInteger rescans = 0;
  NSTimeInterval span = 0, delay;
  while (GWStartupRescanIsDue(delay = [schedule nextDelay]) && rescans < 100) {
    rescans++;
    span += delay;
  }
  PASS(rescans == 5 && span < 16,
       "S-DOCK-072 the start-up scan is made again five times in 16 seconds, then no more "
       "(%lu in %g s)",
       (unsigned long)rescans, span);
  PASS(!GWStartupRescanIsDue(-1) && !GWStartupRescanIsDue(GWScanDelayCap),
       "not after the schedule gave up, nor at its cap");
  END_SET("S-PLAT-505 bounded adoption")

  START_SET("S-DOCK-071 windows minimized before the start")
  NSArray *clients = @[
    Minimized(1, 10, NO, NO, NO), Minimized(2, 10, YES, NO, NO), Minimized(3, 11, NO, NO, NO),
    Minimized(4, 12, NO, YES, NO), Minimized(5, 99, YES, NO, NO), Minimized(6, 13, YES, NO, YES),
    Minimized(7, 14, YES, NO, NO), Minimized(8, 0, YES, NO, NO), Minimized(9, 15, YES, NO, NO)
  ];
  NSSet *iconic = [NSSet setWithObjects:@1, @4, nil];
  NSArray *adopted = GWMinimizedWindowsToAdopt(clients, iconic, [NSSet setWithObject:@7], 99, 10);
  PASS_EQUAL(adopted, (@[ @1, @2, @8, @9 ]),
             "minimized windows, by WM_STATE or _NET_WM_STATE_HIDDEN, in the client list's "
             "order; not a window on the screen, a dialog, one of Workspace's own or one a Hide "
             "put away");
  PASS_EQUAL(GWMinimizedWindowsToAdopt(clients, iconic, [NSSet set], 99, 2), (@[ @1, @2 ]),
             "no more than the limit");
  PASS([GWMinimizedWindowsToAdopt(clients, iconic, [NSSet set], 99, 0) count] == 0,
       "none with a limit of 0");
  END_SET("S-DOCK-071 windows minimized before the start")

  [pool release];
  return 0;
}
