/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Expanding archives (S-OPS-702): which files are offered, the folder they
 * expand to, and what is left when it fails. */

#include "GWArchive.m"
#import "Testing.h"

static void Sh(NSString *script)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/bin/sh" arguments:@[ @"-c", script ]];
  [task waitUntilExit];
}

static NSArray *Listing(NSString *folder)
{
  return [[[NSFileManager defaultManager] directoryContentsAtPath:folder]
      sortedArrayUsingSelector:@selector(compare:)];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-OPS-702 which files are archives")
  for (NSString *name in @[
         @"a.zip", @"a.ZIP", @"a.iso", @"a.tar", @"a.tar.gz", @"a.tgz", @"a.tar.xz", @"a.7z",
         @"a.rar", @"a.gz"
       ]) {
    PASS(GWIsArchivePath(name), "%s is offered", [name UTF8String]);
  }
  for (NSString *name in @[ @"a.txt", @"a.jar", @"a.deb", @"a.img", @"a.dmg", @"zip" ]) {
    PASS(!GWIsArchivePath(name), "%s is not", [name UTF8String]);
  }
  PASS_EQUAL(GWArchiveFolderName(@"/x/a.tar.gz"), @"a", "both extensions of a.tar.gz go");
  PASS_EQUAL(GWArchiveFolderName(@"/x/b.c.zip"), @"b.c", "only the archive's extension goes");
  END_SET("S-OPS-702 which files are archives")

  START_SET("S-OPS-702 expanding")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"gw-expand-test-%d", (int)getpid()]];
  Sh([NSString stringWithFormat:@"mkdir -p '%@/src/top' && cd '%@/src' && echo a > a.txt && "
                                @"echo b > top/b.txt && tar -cf ../flat.tar a.txt && "
                                @"tar -czf ../lone.tar.gz top && echo junk > ../bad.zip",
                                root, root]);
  NSString *first = GWExpandArchive([root stringByAppendingPathComponent:@"flat.tar"]);
  PASS_EQUAL([first lastPathComponent], @"flat", "a folder named after the archive");
  PASS_EQUAL(Listing(first), @[ @"a.txt" ], "holds its files");
  NSString *second = GWExpandArchive([root stringByAppendingPathComponent:@"flat.tar"]);
  PASS_EQUAL([second lastPathComponent], @"flat 2", "a taken name is numbered, never replaced");
  NSString *lone = GWExpandArchive([root stringByAppendingPathComponent:@"lone.tar.gz"]);
  PASS_EQUAL(Listing(lone), @[ @"b.txt" ], "a lone top folder becomes the new folder");
  NSArray *before = Listing(root);
  PASS(GWExpandArchive([root stringByAppendingPathComponent:@"bad.zip"]) == nil,
       "a broken archive fails");
  PASS_EQUAL(Listing(root), before, "and leaves nothing behind");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-OPS-702 expanding")

  [pool release];
  return 0;
}
