/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNArrivals - which operations leave what they made selected, and
 * which open its name for typing. */

#import "FSNAlias.h"
#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  PASS(FSNOperationSelectsArrivals(NSWorkspaceDuplicateOperation), "a duplicate comes up selected");
  PASS(FSNOperationSelectsArrivals(FSNWorkspaceCreateAliasOperation),
       "so does a new alias, as it is made beside its original");
  PASS(FSNOperationNamesArrival(FSNWorkspaceCreateAliasOperation) == NO,
       "an alias keeps its name without asking for one");
  PASS(FSNOperationSelectsArrivals(NSWorkspaceDestroyOperation) == NO,
       "nothing deleted is selected");

  [arp release];
  return 0;
}
