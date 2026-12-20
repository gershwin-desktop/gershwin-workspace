/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0145: only the pointer's neighbourhood magnifies, the tile under the
 * pointer reaches the large size and the effect eases in and out with the
 * progress value.  Q-B-0166: the tile model keeps a known process across the
 * launch notice (the Dock's own rule of recording one only when none is
 * known runs in its window controller, which needs a display). */

#include "GWDockTile.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0145 magnified lengths")
  {
    CGFloat centres[9];
    CGFloat lengths[9];
    CGFloat mirror[9];
    NSUInteger i;
    BOOL wholeNumbers = YES;
    BOOL beyondRest = YES;

    for (i = 0; i < 9; i++) {
      centres[i] = 32 + 64.0 * i;
    }
    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4], 1, lengths);
    PASS(lengths[4] == 128, "the tile under the pointer reaches the large size");
    PASS(lengths[3] < lengths[4] && lengths[3] > 64 && lengths[2] < lengths[3] && lengths[2] > 64,
         "its neighbours grow less and less");
    PASS(lengths[1] == 64 && lengths[0] == 64 && lengths[7] == 64 && lengths[8] == 64,
         "tiles three or more away stay at rest size");
    for (i = 0; i < 9; i++) {
      wholeNumbers = wholeNumbers && lengths[i] == floor(lengths[i]);
      beyondRest = beyondRest && lengths[i] >= 64 && lengths[i] <= 128;
    }
    PASS(wholeNumbers, "lengths are whole points");
    PASS(beyondRest, "no tile is drawn below rest size or above the large size");
    PASS(lengths[3] == lengths[5] && lengths[2] == lengths[6],
         "the falloff is the same on both sides");

    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4], 0, lengths);
    for (i = 0; i < 9; i++) {
      beyondRest = beyondRest && lengths[i] == 64;
    }
    PASS(lengths[4] == 64 && beyondRest, "at progress zero every tile is at rest");
    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4], 0.5, lengths);
    PASS(lengths[4] == 96, "halfway through the ease, the tile is halfway grown");
    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4], 7, lengths);
    PASS(lengths[4] == 128, "progress above one is no more than full");
    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4] + 20, 1, lengths);
    GWDockMagnifiedLengths(centres, 9, 64, 128, 3, centres[4] + 20, 1, mirror);
    PASS(memcmp(lengths, mirror, sizeof(lengths)) == 0, "one pointer position gives one layout");
    GWDockMagnifiedLengths(centres, 9, 64, 48, 3, centres[4], 1, lengths);
    PASS(lengths[4] == 64, "a large size below rest size never shrinks a tile");
  }
  END_SET("Q-B-0145 magnified lengths")

  START_SET("Q-B-0166 launch state and process")
  {
    GWDockTile *tile = [[[GWDockTile alloc] initWithKind:GWDockTileApplication
                                                    name:@"Text Edit"
                                                    path:@"/Applications/Text Edit.app"]
        autorelease];

    PASS(tile.launchState == GWLaunchStateIdle && tile.pid == 0, "a new tile is idle, no process");
    [tile handleLaunchEvent:GWLaunchEventRequest];
    PASS(tile.launchState == GWLaunchStateLaunching && tile.launchStarted != nil,
         "a request starts the launch and its clock");
    tile.pid = 4242;
    PASS([tile handleLaunchEvent:GWLaunchEventDidLaunch] &&
             tile.launchState == GWLaunchStateRunning && tile.pid == 4242,
         "the launch notice keeps the process already known");
    PASS(![tile handleLaunchEvent:GWLaunchEventRequest] && tile.launchState == GWLaunchStateRunning,
         "a request to a running application only activates it");
    [tile handleLaunchEvent:GWLaunchEventEnded];
    PASS(tile.launchState == GWLaunchStateIdle && tile.pid == 0 && tile.launchStarted == nil,
         "ending clears the process and the clock");
  }
  END_SET("Q-B-0166 launch state and process")

  START_SET("S-DOCK-021 the launch state machine")
  {
    GWLaunchState states[3] = {GWLaunchStateIdle, GWLaunchStateLaunching, GWLaunchStateRunning};
    NSUInteger i;
    PASS(GWNextLaunchState(GWLaunchStateIdle, GWLaunchEventRequest) == GWLaunchStateLaunching,
         "a request moves idle to launching");
    PASS(GWNextLaunchState(GWLaunchStateLaunching, GWLaunchEventRequest) == GWLaunchStateLaunching,
         "a request leaves launching as it is");
    PASS(GWNextLaunchState(GWLaunchStateRunning, GWLaunchEventRequest) == GWLaunchStateRunning,
         "a request leaves running as it is (the application is only activated)");
    for (i = 0; i < 3; i++) {
      PASS(GWNextLaunchState(states[i], GWLaunchEventDidLaunch) == GWLaunchStateRunning,
           "the launch notice or a window moves any state to running");
      PASS(GWNextLaunchState(states[i], GWLaunchEventEnded) == GWLaunchStateIdle,
           "the end of the process moves any state to idle");
    }
    GWDockTile *tile = [[[GWDockTile alloc] initWithKind:GWDockTileApplication
                                                    name:@"Late"
                                                    path:@"/Applications/Late.app"]
        autorelease];
    [tile handleLaunchEvent:GWLaunchEventRequest];
    [tile handleLaunchEvent:GWLaunchEventDidLaunch];
    PASS(tile.launchState == GWLaunchStateRunning && tile.running,
         "an application whose window appears is running, so it stops bouncing");
  }
  END_SET("S-DOCK-021 the launch state machine")

  [pool release];
  return 0;
}
