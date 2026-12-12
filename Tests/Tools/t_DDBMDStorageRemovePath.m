/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_DDBMDStorageRemovePath.m - DDBMDStorage removes a file of its own
 * only. Its check took a path for inside the storage when the storage's
 * path was a prefix of it and its last name appeared anywhere in it, so
 * "../store2/file" (a sibling whose name starts with the storage's) and
 * "../outside/store/file" were removed too. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include "../../Tools/ddbd/DDBMDStorage.m"

static NSString *makeFile(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath: [path stringByDeletingLastPathComponent]
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [@"x" writeToFile: path atomically: NO];
  return path;
}

static BOOL refused(DDBMDStorage *storage, NSString *path)
{
  BOOL raised = NO;

  NS_DURING
    [storage removePath: path];
  NS_HANDLER
    raised = YES;
  NS_ENDHANDLER
  return raised;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat: @"t_DDBMDStorage-%d", getpid()]];
  NSString *base = [root stringByAppendingPathComponent: @"store"];
  DDBMDStorage *storage;
  NSString *own;
  NSString *sibling;
  NSString *beyond;

  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  storage = [[DDBMDStorage alloc] initWithPath: base levelCount: 2 dirsDepth: 2];
  own = makeFile([base stringByAppendingPathComponent: @"0/1"]);
  sibling = makeFile([root stringByAppendingPathComponent: @"store2/file"]);
  beyond = makeFile([root stringByAppendingPathComponent: @"outside/store/file"]);

  START_SET("DDBMDStorage removePath:")

  PASS(refused(storage, @"../store2/file") && [fm fileExistsAtPath: sibling],
       "a file of a sibling whose name starts with the storage's is kept");
  PASS(refused(storage, @"../outside/store/file") && [fm fileExistsAtPath: beyond],
       "a file outside the storage under a folder of the same name is kept");
  PASS(refused(storage, @"0/1") == NO && [fm fileExistsAtPath: own] == NO,
       "a file of the storage is removed");

  END_SET("DDBMDStorage removePath:")

  RELEASE (storage);
  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
