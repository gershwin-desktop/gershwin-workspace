/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A window taking the keyboard from the closing key window keeps a handover
 * in force until the window manager has left focus alone for a while
 * (S-VIEW-337, Q-C-0051, Q-C-0052): during it a window other than the taker
 * refuses the manager's focus offers, and each refused offer restarts the
 * wait. */

#import "GWKeyHandover.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    id taker = [NSObject new];
    id other = [NSObject new];

    START_SET("S-VIEW-337 a handover refuses focus offers to the other windows")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    PASS(![handover refusesOfferTo:other at:0], "without a handover every window may become key");
    [handover beginForTaker:taker at:10];
    PASS([handover refusesOfferTo:other at:10.1], "another window refuses the offer");
    PASS(![handover refusesOfferTo:taker at:10.1], "the taking window accepts it");
    END_SET("S-VIEW-337 a handover refuses focus offers to the other windows")

    START_SET("S-VIEW-337 the handover ends after the manager was quiet for a while")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    [handover beginForTaker:taker at:10];
    PASS([handover refusesOfferTo:other at:10.4], "an offer within the wait is refused");
    PASS([handover refusesOfferTo:other at:10.8],
         "the wait counts from the last offer, not from the start");
    PASS(![handover refusesOfferTo:other at:11.4], "a quiet interval after the last offer ends it");
    PASS(![handover refusesOfferTo:other at:11.5], "it stays ended");
    END_SET("S-VIEW-337 the handover ends after the manager was quiet for a while")

    START_SET("S-VIEW-337 a new handover replaces the old one")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    [handover beginForTaker:taker at:10];
    [handover beginForTaker:other at:10.2];
    PASS([handover refusesOfferTo:taker at:10.3] && ![handover refusesOfferTo:other at:10.3],
         "only the latest taker is spared");
    END_SET("S-VIEW-337 a new handover replaces the old one")

    START_SET("S-VIEW-337 a handover never outlasts its limit")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    handover.longestHandover = 2;
    [handover beginForTaker:taker at:10];
    BOOL refusedThroughout = YES;
    for (NSTimeInterval t = 10.4; t < 12; t += 0.4) {
      refusedThroughout = refusedThroughout && [handover refusesOfferTo:other at:t];
    }
    PASS(refusedThroughout, "steady offers keep the handover within its limit");
    PASS(![handover refusesOfferTo:other at:12.1],
         "steady offers cannot keep it in force past the limit");
    END_SET("S-VIEW-337 a handover never outlasts its limit")

    START_SET("S-VIEW-337 the user's own click ends the handover")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    [handover beginForTaker:taker at:10];
    [handover end];
    PASS(![handover refusesOfferTo:other at:10.1], "a window the user clicked may become key");
    END_SET("S-VIEW-337 the user's own click ends the handover")

    START_SET("S-VIEW-337 a window the application makes key ends the handover")
    GWKeyHandover *handover = [[GWKeyHandover alloc] init];
    handover.quietInterval = 0.5;
    [handover beginForTaker:taker at:10];
    [handover noteKeyWindow:taker];
    PASS([handover refusesOfferTo:other at:10.1], "the taker becoming key keeps the handover");
    [handover noteKeyWindow:other];
    PASS(![handover refusesOfferTo:taker at:10.2] && ![handover refusesOfferTo:other at:10.2],
         "another window the application chose ends it");
    END_SET("S-VIEW-337 a window the application makes key ends the handover")
  }
  return 0;
}
