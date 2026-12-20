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
  END_SET("S-PLAT-505 bounded adoption")

  [pool release];
  return 0;
}
