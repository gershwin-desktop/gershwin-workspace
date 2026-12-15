/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_MDExtractionState - mdextractor walks the indexed folders one walk at
 * a time, however settings change while it walks. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "../../GWMetadata/gmds/mdextractor/MDExtractionState.h"

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  MDExtraction e = {MDExtractionIdle, NO};

  PASS(MDExtractionRequest(&e), "an idle extractor begins a walk when asked");
  MDExtractionBeginWalk(&e);
  PASS(MDExtractionIsRunning(e), "the walk runs");

  PASS(MDExtractionRequest(&e) == NO, "asked again while walking, no walk begins inside it");
  PASS(MDExtractionWalkEnded(&e) && MDExtractionIsRunning(e) == YES,
       "one more walk follows the running one");
  MDExtractionBeginWalk(&e);
  PASS(MDExtractionWalkEnded(&e) == NO && e.phase == MDExtractionIdle,
       "after that one the extractor is idle");

  MDExtractionBeginWalk(&e);
  MDExtractionStop(&e);
  PASS(MDExtractionIsRunning(e) == NO && e.phase == MDExtractionStopping,
       "switching indexing off makes the walk leave at the next file");
  PASS(MDExtractionRequest(&e) == NO,
       "switching it on again before the walk has left begins no second walk inside it");
  PASS(MDExtractionWalkEnded(&e), "but a new walk follows once the old one has left");
  MDExtractionBeginWalk(&e);
  PASS(MDExtractionIsRunning(e), "and runs");

  MDExtractionRequest(&e);
  MDExtractionStop(&e);
  PASS(MDExtractionWalkEnded(&e) == NO && e.phase == MDExtractionIdle,
       "switched off for good, nothing follows");

  MDExtractionStop(&e);
  PASS(e.phase == MDExtractionIdle, "stopping an idle extractor changes nothing");

  [pool release];
  return 0;
}
