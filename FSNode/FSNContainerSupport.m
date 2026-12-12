/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "FSNContainerSupport.h"
#import "FSNFunctions.h"
#import "FSNRenameController.h"
#import "FSNode.h"
#import "FSNodeRep.h"

void FSNSelectItemsBroughtIn(id host, NSString *folder, NSDictionary *opinfo)
{
  NSString *destination = [opinfo objectForKey:@"destination"];
  NSString *operation = [opinfo objectForKey:@"operation"];
  NSArray *files = [opinfo objectForKey:@"files"];

  if ([destination isEqual:folder] == NO || FSNOperationSelectsArrivals(operation) == NO) {
    return;
  }
  [host selectRepsOfPaths:[destination stringsByAppendingPaths:files]];
  [host scrollSelectionToVisible];
  if ([files count] == 1 && FSNOperationNamesArrival(operation)) {
    [[FSNRenameController sharedController] beginRenameOfRep:[[host selectedReps] lastObject]
                                                      inHost:host];
  }
}

void FSNReloadShownNodeFrom(id host, FSNode *shown, FSNode *changed)
{
  NSArray *components;
  NSUInteger i;

  if ([shown isEqual:changed]) {
    [host reloadContents];
    return;
  }
  if ([shown isSubnodeOfNode:changed] == NO) {
    return;
  }
  components = [FSNode nodeComponentsFromNode:changed toNode:shown];
  for (i = 0; i < [components count]; i++) {
    FSNode *component = [components objectAtIndex:i];

    if ([component isValid] == NO) {
      [host showContentsOfNode:[FSNode nodeWithPath:[component parentPath]]];
      return;
    }
  }
}
