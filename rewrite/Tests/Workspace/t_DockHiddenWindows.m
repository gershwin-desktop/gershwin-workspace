/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Hide is not minimize (S-DOCK-061, S-DOCK-014): the windows an
 * application's Hide put away get no miniature, and showing it again
 * brings back exactly those. */

#import "GWDockHiddenWindows.h"
#import "Testing.h"

/* Windows below 10 are of the process 1, the others of the process 2. */
static int ProcessOfWindow(NSNumber *window)
{
  return [window intValue] < 10 ? 1 : 2;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSTimeInterval settle = GWDockHideSettleInterval;
  int (^processOf)(NSNumber *) = ^int(NSNumber *window) {
    return ProcessOfWindow(window);
  };
  BOOL (^nothingShown)(int) = ^BOOL(int pid) {
    return NO;
  };

  START_SET("S-DOCK-061 a window put away by Hide has no miniature")
  GWDockHiddenWindows *hidden = [[GWDockHiddenWindows new] autorelease];
  NSArray *show = [hidden miniaturesToShow:@[ @1, @2, @11 ]
                                    listed:@[ @1, @2, @11 ]
                                       now:100
                                 processOf:processOf
                              showsWindows:nothingShown];
  PASS_EQUAL(show, (@[]), "a newly listed window waits for the rest of a Hide");
  PASS(fabs(hidden.nextDecision - (100 + settle)) < 0.001, "until the moment has passed");
  show = [hidden miniaturesToShow:@[ @1, @2, @11 ]
                           listed:@[ @1, @2, @11 ]
                              now:100 + settle
                        processOf:processOf
                     showsWindows:nothingShown];
  PASS_EQUAL(show, (@[ @11 ]),
             "two windows of a process that leave it none on the screen were hidden; "
             "a single window was minimized");
  PASS_EQUAL(hidden.processesPutAway, [NSSet setWithObject:@1], "the process that hid is told");
  PASS(hidden.nextDecision == 0, "nothing waits any more");
  /* The window manager gives a window without a tile the old minimize and
   * takes it off the list: it stays put away. */
  show = [hidden miniaturesToShow:@[ @11 ]
                           listed:@[ @11 ]
                              now:101
                        processOf:processOf
                     showsWindows:nothingShown];
  PASS_EQUAL(([hidden windowsAmong:@[ @1, @2, @11 ]]), (@[ @1, @2 ]),
             "a put away window that left the list is still put away");
  /* Brought back by hand and minimized again alone, the window is decided
   * anew. */
  [hidden miniaturesToShow:@[ @11, @2 ]
                    listed:@[ @11, @2 ]
                       now:102
                 processOf:processOf
              showsWindows:nothingShown];
  show = [hidden miniaturesToShow:@[ @11, @2 ]
                           listed:@[ @11, @2 ]
                              now:102 + settle
                        processOf:processOf
                     showsWindows:nothingShown];
  PASS_EQUAL(show, (@[ @11, @2 ]), "minimized on its own, a window has its miniature");
  PASS_EQUAL(([hidden windowsAmong:@[ @1, @2 ]]), (@[ @1 ]), "and is no longer put away");
  END_SET("S-DOCK-061 a window put away by Hide has no miniature")

  START_SET("S-DOCK-061 windows minimized while others stay")
  GWDockHiddenWindows *hidden = [[GWDockHiddenWindows new] autorelease];
  [hidden miniaturesToShow:@[ @1, @2 ]
                    listed:@[ @1, @2 ]
                       now:10
                 processOf:processOf
              showsWindows:nothingShown];
  NSArray *show = [hidden miniaturesToShow:@[ @1, @2 ]
                                    listed:@[ @1, @2 ]
                                       now:10 + settle
                                 processOf:processOf
                              showsWindows:^BOOL(int pid) {
                                return YES;
                              }];
  PASS_EQUAL(show, (@[ @1, @2 ]),
             "windows minimized while the process keeps one shown were not hidden");
  /* A window listed later than the others of its process holds them all
   * back until it has waited too. */
  [hidden miniaturesToShow:@[ @1, @2 ]
                    listed:@[ @1, @2, @3 ]
                       now:20
                 processOf:processOf
              showsWindows:nothingShown];
  [hidden miniaturesToShow:@[ @1, @2 ]
                    listed:@[ @1, @2, @3, @4 ]
                       now:20 + settle / 2
                 processOf:processOf
              showsWindows:nothingShown];
  show = [hidden miniaturesToShow:@[ @1, @2, @3, @4 ]
                           listed:@[ @1, @2, @3, @4 ]
                              now:20 + settle
                        processOf:processOf
                     showsWindows:nothingShown];
  PASS_EQUAL(show, (@[ @1, @2 ]), "the windows of one Hide wait for the last of them");
  show = [hidden miniaturesToShow:@[ @1, @2, @3, @4 ]
                           listed:@[ @1, @2, @3, @4 ]
                              now:20 + settle * 2
                        processOf:processOf
                     showsWindows:nothingShown];
  PASS_EQUAL(show, (@[ @1, @2 ]), "and are then put away together");
  END_SET("S-DOCK-061 windows minimized while others stay")

  START_SET("S-DOCK-061 the Dock's own Hide")
  GWDockHiddenWindows *hidden = [[GWDockHiddenWindows new] autorelease];
  [hidden noteWindows:@[ @5 ]];
  [hidden miniaturesToShow:@[ @5 ]
                    listed:@[ @5 ]
                       now:1
                 processOf:processOf
              showsWindows:nothingShown];
  NSArray *show = [hidden miniaturesToShow:@[ @5 ]
                                    listed:@[ @5 ]
                                       now:1 + settle
                                 processOf:processOf
                              showsWindows:nothingShown];
  PASS_EQUAL(show, (@[]), "a single window the Dock's Hide put away gets no miniature");
  PASS_EQUAL(hidden.processesPutAway, [NSSet setWithObject:@1], "its process is told");
  [hidden noteWindows:@[ @7 ]];
  PASS_EQUAL(([hidden windowsAmong:@[ @7, @5, @9 ]]), (@[ @7, @5 ]),
             "the put away windows among others, in their order, listed or not");
  [hidden forgetWindows:@[ @7 ]];
  PASS_EQUAL(([hidden windowsAmong:@[ @7, @5 ]]), (@[ @5 ]), "a window brought back is forgotten");
  [hidden keepOnlyWindowsIn:@[ @4, @6 ]];
  PASS_EQUAL(([hidden windowsAmong:@[ @5 ]]), (@[]),
             "a window gone from the client list is forgotten, its number may come again");
  END_SET("S-DOCK-061 the Dock's own Hide")

  [pool release];
  return 0;
}
