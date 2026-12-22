/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which operation a drop on a folder offers for the keys held, move first
 * (Q-A-0156, S-CORE-088). */

#include "GWInteractionRules.m"
#import "Testing.h"
#import <GWCore/GWAdministrator.h>
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gwdrop-%@", [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]]
      stringByResolvingSymlinksInPath];
  NSString *from = [root stringByAppendingPathComponent:@"from"];
  NSString *to = [root stringByAppendingPathComponent:@"to"];
  NSString *item = [from stringByAppendingPathComponent:@"item.txt"];
  [fm createDirectoryAtPath:from withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:to withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"x" writeToFile:item atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  NSArray *paths = @[ item ];
  NSArray *noMounts = @[];

  START_SET("Q-A-0156 the held keys choose the drop operation, move first")
  PASS(GWFolderDropOperation(paths, to, 0, NO, noMounts) == NSDragOperationMove,
       "no key: the item moves");
  PASS(GWFolderDropOperation(paths, to, NSAlternateKeyMask, NO, noMounts) == NSDragOperationCopy,
       "Option asks for a copy");
  PASS(GWFolderDropOperation(paths, to, NSCommandKeyMask, NO, noMounts) == NSDragOperationLink,
       "Command asks for a link");
  PASS(GWFolderDropOperation(paths, to, NSCommandKeyMask | NSAlternateKeyMask, NO, noMounts) ==
           (NSDragOperationLink | NSDragOperationGeneric),
       "Command with Option asks for an alias, marked apart from a link");
  PASS(GWFolderDropOperation(paths, to, NSAlternateKeyMask, YES, noMounts) == NSDragOperationMove,
       "a drop on the Trash moves whatever is held");
  PASS(GWFolderDropOperation(paths, from, 0, NO, noMounts) == NSDragOperationNone,
       "a folder an item is already in takes nothing");
  if (getuid() != 0) {
    chmod([to fileSystemRepresentation], 0555);
    PASS(GWFolderDropOperation(paths, to, 0, NO, noMounts) ==
             (GWElevationToolPath() != nil ? NSDragOperationMove : NSDragOperationNone),
         "S-OPS-012 a locked folder takes the drop where an administrator could");
    chmod([to fileSystemRepresentation], 0755);
    chmod([from fileSystemRepresentation], 0555);
    PASS(GWFolderDropOperation(paths, to, 0, NO, noMounts) == NSDragOperationCopy,
         "an item that cannot leave its folder is copied instead");
    chmod([from fileSystemRepresentation], 0755);
  }
  END_SET("Q-A-0156 the held keys choose the drop operation, move first")

  START_SET("S-CORE-088 the motions of one drag do not look at the disks again")
  NSArray *session = [NSMutableArray array];
  PASS(GWFolderDropOperation(paths, to, 0, NO, session) == NSDragOperationMove, "the first motion")
  [fm removeItemAtPath:to error:NULL];
  PASS(GWFolderDropOperation(paths, to, 0, NO, session) == NSDragOperationMove,
       "a later one over the same folder answers from what is known")
  PASS(GWFolderDropOperation(paths, to, 0, NO, [NSMutableArray array]) == NSDragOperationNone,
       "another drag looks again")
  END_SET("S-CORE-088 the motions of one drag do not look at the disks again")

  [fm removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
