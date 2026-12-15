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

    [fm createFileAtPath:file contents:nil attributes:nil];
    PASS(FSNFolderDropOffer([NSArray array], subNode) == FSNDropRefused,
         "nothing dragged drops nowhere");
    PASS(FSNFolderDropOffer([NSArray arrayWithObject:sub], subNode) == FSNDropRefused,
         "a folder does not drop into itself");
    PASS(FSNFolderDropOffer([NSArray arrayWithObject:file], [FSNode nodeWithPath:dir]) ==
             FSNDropRefused,
         "files do not drop into the folder they are in");
    PASS(FSNFolderDropOffer([NSArray arrayWithObject:file], subNode) == FSNDropMovesUnlessAsked,
         "a file moves into a folder on its volume");
  }

  PASS(FSNDropOperationForOffer(FSNDropRefused, NSDragOperationMove) == NSDragOperationNone,
       "a refused drop does nothing whatever the keys");
  PASS(FSNDropOperationForOffer(FSNDropMovesUnlessAsked, NSDragOperationMove) ==
           NSDragOperationMove,
       "files that may move are moved with no key held");
  PASS(FSNDropOperationForOffer(FSNDropCopiesUnlessAsked, NSDragOperationMove) ==
           NSDragOperationCopy,
       "files that have to stay are copied with no key held");
  PASS(FSNDropOperationForOffer(FSNDropMovesUnlessAsked, NSDragOperationLink) ==
           NSDragOperationLink,
       "Command links");
  PASS(FSNDropOperationForOffer(FSNDropAlwaysCopies, NSDragOperationMove) == NSDragOperationCopy &&
           FSNDropOperationForOffer(FSNDropAlwaysCopies, NSDragOperationLink) ==
               NSDragOperationCopy,
       "a link dropped to become a location file is a copy whatever the keys");
  PASS(FSNDropOperationForOffer(FSNDropAlwaysMoves, NSDragOperationCopy) == NSDragOperationMove,
       "items let go of where they are stay a move");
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
