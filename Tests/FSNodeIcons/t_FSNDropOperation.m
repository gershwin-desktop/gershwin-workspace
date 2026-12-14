/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* What a drop does: what the keys ask for, except that files which have to
 * stay where they are - on another volume, or in a folder they cannot leave
 * - are copied when the keys ask for nothing.  Every place files are dropped
 * on (a window, the desktop, a folder icon in the same window) goes by this
 * rule, and the drag pointer's badge shows its answer. */

#import "FSNFunctions.h"
#import "OtherVolume.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNDropOperation_%d", (int)getpid()]];
  NSString *sub = [dir stringByAppendingPathComponent:@"Sub"];

  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [fm createDirectoryAtPath:sub attributes:nil];

  PASS(FSNDropOperationForKeys(NSDragOperationMove, NO) == NSDragOperationMove,
       "with no keys held, files that may move are moved");
  PASS(FSNDropOperationForKeys(NSDragOperationMove, YES) == NSDragOperationCopy,
       "files that have to stay are copied instead");
  PASS(FSNDropOperationForKeys(NSDragOperationCopy, NO) == NSDragOperationCopy,
       "Option copies files that could move");
  PASS(FSNDropOperationForKeys(NSDragOperationLink, YES) == NSDragOperationLink,
       "Command links files that have to stay");

  PASS(FSNDropMustCopy(dir, sub) == NO, "files may move into a folder on their volume");

  {
    NSString *file = [dir stringByAppendingPathComponent:@"file"];
    FSNode *subNode = [FSNode nodeWithPath:sub];
    BOOL mustCopy = YES;

    [fm createFileAtPath:file contents:nil attributes:nil];
    PASS(FSNFolderDropOperation([NSArray array], subNode, &mustCopy) == NSDragOperationNone,
         "nothing dragged drops nowhere");
    PASS(FSNFolderDropOperation([NSArray arrayWithObject:sub], subNode, &mustCopy) ==
             NSDragOperationNone,
         "a folder does not drop into itself");
    PASS(FSNFolderDropOperation([NSArray arrayWithObject:file], [FSNode nodeWithPath:dir],
                                &mustCopy) == NSDragOperationNone,
         "files do not drop into the folder they are in");
    PASS(FSNFolderDropOperation([NSArray arrayWithObject:file], subNode, &mustCopy) ==
                 NSDragOperationMove &&
             mustCopy == NO,
         "a file moves into a folder on its volume");
  }
  START_SET("another volume")
  NSString *other = OtherVolumeThan(dir);

  if (other == nil) {
    SKIP("the machine has a single volume")
  }
  PASS(FSNDropMustCopy(dir, other) == YES, "but have to stay when going to another volume");
  PASS(FSNDropMustCopy(other, sub) == YES, "or coming from one");
  END_SET("another volume")

  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
