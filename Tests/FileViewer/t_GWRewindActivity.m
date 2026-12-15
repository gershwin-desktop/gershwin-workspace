/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWRewindActivity - looking for snapshots and restoring overlap in the
 * Rewind window without one ending the other's spinner or status. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWRewindActivity.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  unsigned a = GWRewindIdle;

  PASS(GWRewindActivityIsBusy(a) == NO, "a new window is idle");

  a = GWRewindActivityAfterEvent(a, GWRewindListStarted);
  PASS(GWRewindActivityIsBusy(a) && GWRewindActivityShownInStatus(a) == GWRewindListing,
       "looking for snapshots turns the spinner and owns the status");

  a = GWRewindActivityAfterEvent(a, GWRewindListEnded);
  a = GWRewindActivityAfterEvent(a, GWRewindRestoreStarted);
  PASS(GWRewindActivityShownInStatus(a) == GWRewindRestoring, "a restore owns the status");

  a = GWRewindActivityAfterEvent(a, GWRewindListStarted);
  PASS(GWRewindActivityShownInStatus(a) == GWRewindRestoring,
       "turning to another folder during a restore leaves the status to the restore");

  a = GWRewindActivityAfterEvent(a, GWRewindListEnded);
  PASS(GWRewindActivityIsBusy(a), "the listing ending keeps the spinner for the restore");
  PASS(GWRewindActivityShownInStatus(a) == GWRewindRestoring,
       "and does not write over the restore's status");

  a = GWRewindActivityAfterEvent(a, GWRewindListStarted);
  a = GWRewindActivityAfterEvent(a, GWRewindRestoreEnded);
  PASS(GWRewindActivityIsBusy(a), "the restore ending keeps the spinner for the listing");
  PASS(GWRewindActivityShownInStatus(a) == GWRewindListing,
       "and leaves the status to the listing");

  a = GWRewindActivityAfterEvent(a, GWRewindListEnded);
  PASS(a == GWRewindIdle && GWRewindActivityIsBusy(a) == NO, "both ended: idle again");

  a = GWRewindActivityAfterEvent(a, GWRewindRestoreEnded);
  PASS(a == GWRewindIdle, "an end with nothing running changes nothing");

  [pool release];
  return 0;
}
