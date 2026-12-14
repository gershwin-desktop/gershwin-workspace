/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which folders files can be dropped or pasted into: not the folder they
 * are in, not one of them or a folder inside one of them, and not a folder
 * that would put one of them onto a folder of the same name.  Every view
 * that takes drops or pastes asks these rules. */

#import "FSNFunctions.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNDropTarget_%d", (int)getpid()]];
  NSString *a = [dir stringByAppendingPathComponent:@"A"];
  NSString *b = [dir stringByAppendingPathComponent:@"B"];
  NSString *inner = [a stringByAppendingPathComponent:@"Inner"];
  NSString *same = [inner stringByAppendingPathComponent:@"B"];
  NSString *file = [inner stringByAppendingPathComponent:@"file"];
  FSNode *dirNode;

  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [fm createDirectoryAtPath:a attributes:nil];
  [fm createDirectoryAtPath:b attributes:nil];
  [fm createDirectoryAtPath:inner attributes:nil];
  [fm createDirectoryAtPath:same attributes:nil];
  [fm createFileAtPath:file contents:[NSData data] attributes:nil];
  dirNode = [FSNode nodeWithPath:dir];

  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:b], a),
       "a folder can go into a sibling");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:b], dir) == NO,
       "but not into the folder it already is in");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:a], a) == NO,
       "nor into itself");
  PASS(FSNPathsCanGoIntoFolder([NSArray arrayWithObject:a], inner) == NO,
       "nor into a folder inside it");
  PASS(FSNPathsCanGoIntoFolder([NSArray array], a) == NO, "nothing cannot go anywhere");

  PASS(FSNDropClashesWithSubfolder(dirNode, [NSArray arrayWithObject:same]),
       "a folder from inside lands on a folder of its name");
  PASS(FSNDropClashesWithSubfolder(dirNode, [NSArray arrayWithObject:file]) == NO,
       "a name no folder in it has does not");
  PASS(FSNDropClashesWithSubfolder([FSNode nodeWithPath:inner], [NSArray arrayWithObject:b])
         == NO,
       "files from outside never clash");

  /* What the drop then does with them. */
  PASS([FSNFileOperationForDrop(@"/home/u/.Trash", @"/home/u/.Trash", NSDragOperationMove)
           isEqual:@"WorkspaceRecycleOutOperation"],
       "items from the Trash are put back, whatever the drag");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationMove)
           isEqual:NSWorkspaceMoveOperation],
       "a move moves");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationCopy)
           isEqual:NSWorkspaceCopyOperation],
       "a copy copies");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationGeneric)
           isEqual:NSWorkspaceCopyOperation],
       "and so does any other drag");
  PASS([FSNFileOperationForDrop(a, @"/home/u/.Trash", NSDragOperationLink)
           isEqual:FSNLinkDropOperation()],
       "a link drag links");

  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
