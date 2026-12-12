/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNOperationChanges - what a file operation took out of a folder and
 * brought into it, read the same way by the icon, list and column views.
 * Each view used to read it with its own copy of the rules, and the
 * copies had drifted: only the column view knew that emptying the trash
 * takes items out of it, and none knew that a new alias arrives. */

#import "FSNAlias.h"
#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSDictionary *
op(NSString *operation, NSString *source, NSString *destination, NSArray *files)
{
  return [NSDictionary dictionaryWithObjectsAndKeys: operation, @"operation",
                       source, @"source", destination, @"destination",
                       files, @"files", nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *ab = [NSArray arrayWithObjects: @"a", @"b", nil];
  NSArray *removed = nil, *arrived = nil;
  NSMutableDictionary *recycle;
  BOOL involved;

  involved = FSNOperationChangesInFolder(op(NSWorkspaceMoveOperation, @"/s", @"/d", ab), @"/s",
                                         &removed, &arrived);
  PASS(involved && [removed isEqual: ab] && [arrived count] == 0,
       "a move takes its items out of its source");
  FSNOperationChangesInFolder(op(NSWorkspaceMoveOperation, @"/s", @"/d", ab), @"/d",
                              &removed, &arrived);
  PASS([removed count] == 0 && [arrived isEqual: ab], "and brings them into its destination");

  involved = FSNOperationChangesInFolder(op(NSWorkspaceCopyOperation, @"/s", @"/d", ab), @"/x",
                                         &removed, &arrived);
  PASS(involved == NO && [removed count] == 0 && [arrived count] == 0,
       "a folder that is neither source nor destination is not involved");

  FSNOperationChangesInFolder(op(NSWorkspaceCopyOperation, @"/s", @"/d", ab), @"/s",
                              &removed, &arrived);
  PASS([removed count] == 0, "a copy leaves its source as it was");

  FSNOperationChangesInFolder(op(@"WorkspaceRenameOperation", @"/f/old", @"/f/new",
                                 [NSArray array]), @"/f", &removed, &arrived);
  PASS([removed isEqual: [NSArray arrayWithObject: @"old"]]
         && [arrived isEqual: [NSArray arrayWithObject: @"new"]],
       "a rename names the item's old and new paths");

  recycle = [[op(NSWorkspaceRecycleOperation, @"/f", @"/trash",
                 [NSArray arrayWithObjects: @"a 2", @"b", nil]) mutableCopy] autorelease];
  [recycle setObject: ab forKey: @"origfiles"];
  FSNOperationChangesInFolder(recycle, @"/f", &removed, &arrived);
  PASS([removed isEqual: ab], "items moved to the trash leave with the names they had");
  FSNOperationChangesInFolder(recycle, @"/trash", &removed, &arrived);
  PASS([arrived isEqual: [recycle objectForKey: @"files"]],
       "and arrive with the names the trash gave them");

  FSNOperationChangesInFolder(op(@"WorkspaceemptyTrashOperation", @"/trash", @"/trash", ab),
                              @"/trash", &removed, &arrived);
  PASS([removed isEqual: ab] && [arrived count] == 0, "emptying the trash takes its items out");

  FSNOperationChangesInFolder(op(FSNWorkspaceCreateAliasOperation, @"/f", @"/f",
                                 [NSArray arrayWithObject: @"a alias"]), @"/f",
                              &removed, &arrived);
  PASS([removed count] == 0 && [arrived isEqual: [NSArray arrayWithObject: @"a alias"]],
       "a new alias arrives beside its original, which stays");

  [arp release];
  return 0;
}
