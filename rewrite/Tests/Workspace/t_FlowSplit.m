/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How the Item Flow pane and the list below it share the item area of a
 * window, and where the divider between them is kept (S-VIEW-380,
 * S-VIEW-381). */

#import "Testing.h"
#import <GWCore/GWFolderViewState.h>

#include "../../Workspace/GWFlowSplit.m"

static NSString *TempFolder(void)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FlowSplit-%d", (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return path;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-VIEW-380 the flow pane takes its share of the item area")
  /* The earlier Workspace: 55 % of the area, the list keeping 100 points. */
  PASS(GWFlowPaneHeight(468, GWFlowDefaultShare) == 257, "a tall window: 257 of 468")
  PASS(GWFlowPaneHeight(390, GWFlowDefaultShare) == 214, "390: 214, rounded down")
  PASS(GWFlowPaneHeight(340, GWFlowDefaultShare) == 187, "340: 187")
  PASS(GWFlowPaneHeight(230, GWFlowDefaultShare) == 126, "230: 126")
  PASS(GWFlowPaneHeight(220, GWFlowDefaultShare) == 120,
       "220: 120, as the list keeps its 100 points")
  PASS(GWFlowPaneHeight(190, GWFlowDefaultShare) == 90,
       "the smallest window: the list keeps 100, the pane gets the rest")
  PASS(GWFlowPaneHeight(600, 0.01) == GWFlowMinimumHeight,
       "a tiny share still leaves the pane its minimum height")
  PASS(GWFlowPaneHeight(600, 0.99) == 600 - GWFlowListMinimumHeight,
       "a huge share still leaves the list its minimum height")
  PASS(GWFlowPaneHeight(150, GWFlowDefaultShare) == 50,
       "below both minimums the list keeps its height and the pane shrinks")
  PASS(GWFlowPaneHeight(60, GWFlowDefaultShare) == 0, "and never goes below nothing")
  PASS(GWFlowPaneHeight(500, 0.4) == 200, "another share gives another height")
  END_SET("S-VIEW-380 the flow pane takes its share of the item area")

  START_SET("S-VIEW-381 the divider sets the share")
  PASS(fabs(GWFlowShareForHeight(200, 500) - 0.4) < 1e-9, "a pane of 200 in 500 takes 0.4")
  PASS(fabs(GWFlowShareForHeight(10, 500) - GWFlowMinimumHeight / 500) < 1e-9,
       "dragged above its minimum the pane stops at the minimum")
  PASS(fabs(GWFlowShareForHeight(490, 500) - (500 - GWFlowListMinimumHeight) / 500) < 1e-9,
       "dragged into the list's minimum it stops there")
  PASS(GWFlowShareForHeight(100, 0) == GWFlowDefaultShare, "no area: the default share")
  PASS(GWFlowPaneHeight(500, GWFlowShareForHeight(321, 500)) == 321,
       "the height the divider was left at comes back from its share")
  END_SET("S-VIEW-381 the divider sets the share")

  START_SET("S-VIEW-381 the share is kept per window of a folder")
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *folder = TempFolder();
  GWFolderViewState *state = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                spatial:NO
                                                               defaults:defaults] autorelease];
  PASS(GWFlowStoredShare(state) == GWFlowDefaultShare, "a folder without one has the default")
  GWFlowStoreShare(state, 0.3);
  PASS(state.dirty, "storing it makes the state save")
  [state saveWithBarSnapshot:nil];
  GWFolderViewState *again = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                spatial:NO
                                                               defaults:defaults] autorelease];
  PASS(fabs(GWFlowStoredShare(again) - 0.3) < 1e-9, "it comes back when the folder opens again")
  GWFolderViewState *other = [[[GWFolderViewState alloc] initWithFolder:folder
                                                                spatial:NO
                                                           uniqueNumber:1
                                                               defaults:defaults] autorelease];
  PASS(GWFlowStoredShare(other) == GWFlowDefaultShare,
       "an extra window of the same folder has its own")
  [again setRemainderValue:@"tall" forKey:GWFlowShareKey];
  PASS(GWFlowStoredShare(again) == GWFlowDefaultShare, "a value that is no number is ignored")
  [again setRemainderValue:@1.5 forKey:GWFlowShareKey];
  PASS(GWFlowStoredShare(again) == GWFlowDefaultShare, "and so is a share beyond the area")
  [again setRemainderValue:@0 forKey:GWFlowShareKey];
  PASS(GWFlowStoredShare(again) == GWFlowDefaultShare, "or of nothing")
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-VIEW-381 the share is kept per window of a folder")

  [pool release];
  return 0;
}
