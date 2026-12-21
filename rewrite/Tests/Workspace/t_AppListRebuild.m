/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The application list is rebuilt when an application is unknown or
 * changed, one run at a time and once more after changes that arrived
 * during a run (S-PREF-401, Q-B-0060, Q-B-0068). */

#include "GWInteractionRules.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0060 one run at a time, once more when needed")
  GWRebuildGate *gate = [[GWRebuildGate alloc] init];
  PASS([gate requestRun], "an idle gate starts a run");
  PASS(![gate requestRun], "a request during the run does not start a second one");
  PASS(![gate requestRun], "and many requests during the run are one");
  PASS([gate runFinished], "the run is repeated once after changes arrived");
  PASS(![gate runFinished], "the repeat ends the cycle when nothing came in meanwhile");
  PASS([gate requestRun], "the gate is idle again");
  PASS(![gate runFinished], "a run with no request during it is not repeated");
  END_SET("Q-B-0060 one run at a time, once more when needed")

  START_SET("Q-B-0068 an application that needs the list rebuilt")
  NSDate *old = [NSDate dateWithTimeIntervalSince1970:1000];
  NSDate *new = [ NSDate dateWithTimeIntervalSince1970 : 2000 ];
  PASS(GWApplicationListStale(nil, @"/A/X.app", old, new), "an unknown application");
  PASS(GWApplicationListStale(@"/B/X.app", @"/A/X.app", old, new),
       "a name that the list gives to another path");
  PASS(GWApplicationListStale(@"/A/X.app", @"/A/X.app", new, old),
       "an Info.plist newer than the last rebuild");
  PASS(!GWApplicationListStale(@"/A/X.app", @"/A/X.app", old, new), "a known, unchanged one");
  PASS(GWApplicationListStale(@"/A/X.app", @"/A/X.app", old, nil),
       "no rebuild yet: the list may predate it");
  END_SET("Q-B-0068 an application that needs the list rebuilt")

  [pool release];
  return 0;
}
