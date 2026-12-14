/* t_GitBranches.m - the branch picker lists a repository's local branches,
 * in git's order, and names the one checked out. Needs git.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#include "../../GitContextMenu/GitContextMenu.m"
#import "Testing.h"
#import <Foundation/Foundation.h>

static void git(NSString *repo, NSArray *args)
{
  NSTask *task = [[NSTask new] autorelease];

  [task setLaunchPath:@"/usr/bin/env"];
  [task setArguments:[[NSArray arrayWithObject:@"git"] arrayByAddingObjectsFromArray:args]];
  [task setCurrentDirectoryPath:repo];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  [task launch];
  [task waitUntilExit];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *repo = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GitBranches_%d", getpid()]];
  NSString *plain = [repo stringByAppendingPathComponent:@"plain"];
  GitContextMenu *menu = [[GitContextMenu new] autorelease];
  NSString *current = @"unset";
  NSArray *branches;

  [fm removeFileAtPath:repo handler:nil];
  [fm createDirectoryAtPath:repo attributes:nil];
  git(repo, @[ @"init", @"-q", @"-b", @"main" ]);
  git(repo, @[
    @"-c", @"user.name=t", @"-c", @"user.email=t@t", @"commit", @"-q", @"--allow-empty", @"-m",
    @"first"
  ]);
  git(repo, @[ @"branch", @"feature" ]);

  branches = [menu gitBranchesInRepo:repo currentBranch:&current];
  PASS([branches isEqual:(@[ @"feature", @"main" ])], "the local branches are listed");
  PASS([current isEqual:@"main"], "and the one checked out is named");

  [fm createDirectoryAtPath:plain attributes:nil];
  [fm createFileAtPath:[plain stringByAppendingPathComponent:@".git"]
              contents:[@"not a repository" dataUsingEncoding:NSUTF8StringEncoding]
            attributes:nil];
  current = @"unset";
  PASS([menu gitBranchesInRepo:plain currentBranch:&current] == nil && current == nil,
       "a folder that is no repository has no branches and none checked out");

  [fm removeFileAtPath:repo handler:nil];
  [arp release];
  return 0;
}
