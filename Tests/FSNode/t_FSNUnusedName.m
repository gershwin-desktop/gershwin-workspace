/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNUnusedName.m - a new folder gets a name no item in its folder has:
 * "New Folder", then "New Folder 2", "New Folder 3", as copies are
 * numbered. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNUnusedName_%d", (int)getpid()]];

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  START_SET("names of new items")

  PASS_EQUAL(FSNUnusedName(@"New Folder", dir), @"New Folder", "a free name is used as it is");
  [fm createDirectoryAtPath:[dir stringByAppendingPathComponent:@"New Folder"]
      withIntermediateDirectories:NO
                       attributes:nil
                            error:NULL];
  PASS_EQUAL(FSNUnusedName(@"New Folder", dir), @"New Folder 2", "the second one is number 2");
  [@"x" writeToFile:[dir stringByAppendingPathComponent:@"New Folder 2"] atomically:NO];
  PASS_EQUAL(FSNUnusedName(@"New Folder", dir), @"New Folder 3",
             "a file of the name counts as taken too");

  END_SET("names of new items")

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
