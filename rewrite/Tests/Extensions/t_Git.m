/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Git extension's rules (S-EXT-101 to S-EXT-108): working trees found
 * from a selection without running git, the commands and their
 * arguments, the environment that never prompts, and git's status
 * output.  No git and no remote is needed. */

#include "GWGitRules.m"
#import "Testing.h"

static void MakeDir(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Git-%d", getpid()]];
  NSString *repo = [root stringByAppendingPathComponent:@"repo"];
  NSString *linked = [root stringByAppendingPathComponent:@"linked"];
  NSString *plain = [root stringByAppendingPathComponent:@"plain"];

  START_SET("working trees")
  MakeDir([repo stringByAppendingPathComponent:@".git/objects"]);
  MakeDir([repo stringByAppendingPathComponent:@"src/deep"]);
  [@"x" writeToFile:[repo stringByAppendingPathComponent:@"src/a.c"] atomically:NO];
  MakeDir(linked);
  [@"gitdir: /elsewhere" writeToFile:[linked stringByAppendingPathComponent:@".git"] atomically:NO];
  MakeDir(plain);

  PASS_EQUAL(GWGitWorkTreeRoot([repo stringByAppendingPathComponent:@"src/a.c"]), repo,
             "a file's tree is found upwards");
  PASS_EQUAL(GWGitWorkTreeRoot([repo stringByAppendingPathComponent:@"src/deep"]), repo,
             "a folder's tree is found upwards");
  PASS_EQUAL(GWGitWorkTreeRoot(repo), repo, "the top folder is in its own tree");
  PASS_EQUAL(GWGitWorkTreeRoot(linked), linked, "a .git file marks a linked tree");
  PASS(GWGitWorkTreeRoot(plain) == nil, "a plain folder is in no tree");
  PASS(GWGitWorkTreeRoot([repo stringByAppendingPathComponent:@".git/objects"]) == nil &&
           GWGitWorkTreeRoot([repo stringByAppendingPathComponent:@".git"]) == nil,
       "git's own folder is never offered");
  PASS(GWGitIsWorkTreeRoot(repo) && GWGitIsWorkTreeRoot(linked) && !GWGitIsWorkTreeRoot(plain) &&
           !GWGitIsWorkTreeRoot([repo stringByAppendingPathComponent:@"src"]),
       "only a tree's top is a tree root");

  NSArray *both = @[
    [repo stringByAppendingPathComponent:@"src/a.c"],
    [repo stringByAppendingPathComponent:@"src"]
  ];
  PASS_EQUAL(GWGitCommonWorkTree(both), repo, "a selection in one tree has that tree");
  PASS(GWGitCommonWorkTree(@[ repo, linked ]) == nil, "a selection over two trees has none");
  PASS(GWGitCommonWorkTree(@[ repo, plain ]) == nil, "a selection partly outside has none");
  PASS(GWGitCommonWorkTree(@[]) == nil, "an empty selection has none");
  PASS_EQUAL(
      GWGitRelativePaths((@[ repo, [repo stringByAppendingPathComponent:@"src/a.c"] ]), repo),
      (@[ @".", @"src/a.c" ]), "paths are given to git relative to the tree");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("working trees")

  START_SET("commands")
  NSArray *files = @[ @"src/a.c" ];
  PASS_EQUAL(GWGitArguments(GWGitCommandStatus, files, nil), (@[ @"status", @"--", @"src/a.c" ]),
             "status of the selection");
  PASS_EQUAL(GWGitArguments(GWGitCommandAdd, files, nil), (@[ @"add", @"--", @"src/a.c" ]),
             "add the selection");
  PASS_EQUAL(GWGitArguments(GWGitCommandDiscard, files, nil), (@[ @"checkout", @"--", @"src/a.c" ]),
             "discard the selection's changes");
  PASS_EQUAL(GWGitArguments(GWGitCommandCommit, files, @"Fix it"),
             (@[ @"commit", @"-m", @"Fix it" ]), "commit what is staged with the message");
  PASS(GWGitArguments(GWGitCommandCommit, files, @"  \n") == nil,
       "an empty commit message runs nothing");
  PASS_EQUAL([GWGitArguments(GWGitCommandLog, files, nil) firstObject], @"log",
             "log of the selection");
  PASS([GWGitArguments(GWGitCommandLog, files, nil) containsObject:@"--no-color"] &&
           [GWGitArguments(GWGitCommandDiff, files, nil) containsObject:@"--no-color"],
       "output for the window has no colour codes");
  PASS_EQUAL(GWGitArguments(GWGitCommandPull, files, nil), (@[ @"pull", @"--ff-only" ]),
             "pull never makes a merge commit on its own");
  PASS_EQUAL(GWGitArguments(GWGitCommandCount, files, nil),
             (@[ @"status", @"--porcelain=v1", @"-z" ]), "the badge count reads the whole tree");
  PASS(GWGitCommandUsesNetwork(GWGitCommandPull) && GWGitCommandUsesNetwork(GWGitCommandPush) &&
           !GWGitCommandUsesNetwork(GWGitCommandStatus),
       "pull and push are allowed the longer time");
  PASS_EQUAL(GWGitCommandTitle(GWGitCommandDiscard), @"Discard Changes...",
             "a command that asks first ends in an ellipsis");

  NSDictionary *environment = GWGitEnvironment(@{ @"HOME" : @"/home/u", @"GIT_EDITOR" : @"vi" });
  PASS(
      [[environment objectForKey:@"GIT_TERMINAL_PROMPT"] isEqualToString:@"0"] &&
          [[environment objectForKey:@"HOME"] isEqualToString:@"/home/u"] &&
          [[environment objectForKey:@"GIT_EDITOR"] isEqualToString:@"true"] &&
          [[environment objectForKey:@"GIT_SSH_COMMAND"] rangeOfString:@"BatchMode=yes"].location !=
              NSNotFound,
      "git never waits for a password or an editor");

  NSString *bin = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Git-bin-%d", getpid()]];
  MakeDir(bin);
  NSString *tool = [bin stringByAppendingPathComponent:@"git"];
  [@"#!/bin/sh\n" writeToFile:tool atomically:NO];
  [[NSFileManager defaultManager] setAttributes:@{
    NSFilePosixPermissions : @0755
  }
                                   ofItemAtPath:tool
                                          error:NULL];
  PASS_EQUAL(GWGitFindExecutable(@"git", [NSString stringWithFormat:@"/nonexistent:%@", bin]), tool,
             "git is found on the search path");
  PASS(GWGitFindExecutable(@"git", @"/nonexistent") == nil, "and nil when it is not there");
  [[NSFileManager defaultManager] removeItemAtPath:bin error:NULL];
  END_SET("commands")

  START_SET("status output")
  const char raw[] = " M src/a.c\0?? new file.txt\0R  b.c\0old b.c\0A  c.h\0";
  NSArray *entries = GWGitParseStatus([NSData dataWithBytes:raw length:sizeof(raw) - 1]);
  PASS([entries count] == 4, "every entry is read, a rename once");
  PASS_EQUAL([[entries objectAtIndex:0] objectForKey:@"status"], @" M", "the two status letters");
  PASS_EQUAL([[entries objectAtIndex:1] objectForKey:@"path"], @"new file.txt",
             "names with spaces are kept whole");
  PASS_EQUAL([[entries objectAtIndex:2] objectForKey:@"from"], @"old b.c",
             "a rename keeps its old name");
  PASS_EQUAL([[entries objectAtIndex:3] objectForKey:@"path"], @"c.h",
             "the entry after a rename is read");
  PASS([GWGitParseStatus([NSData data]) count] == 0, "a clean tree has no entries");
  END_SET("status output")

  START_SET("S-EXT-109 count stops at the display cap")
  /* Q-A-0049: the badge reads at most 99+, so no more than the limit is
   * counted and the rest of a huge status is never read. */
  const char sample[] = " M a\0?? b c\0R  d\0old d\0A  e\0";
  NSData *sampleData = [NSData dataWithBytes:sample length:sizeof(sample) - 1];
  BOOL chunkingsAgree = YES;
  for (NSUInteger size = 1; size <= [sampleData length]; size++) {
    GWGitStatusCounter *counter = [[[GWGitStatusCounter alloc] initWithLimit:100] autorelease];
    for (NSUInteger at = 0; at < [sampleData length]; at += size) {
      NSUInteger n = MIN(size, [sampleData length] - at);
      [counter appendData:[sampleData subdataWithRange:NSMakeRange(at, n)]];
    }
    if ([counter count] != [GWGitParseStatus(sampleData) count] || [counter reachedLimit]) {
      chunkingsAgree = NO;
    }
  }
  PASS(chunkingsAgree, "any split of the output counts what the parser reads");
  NSMutableData *huge = [NSMutableData data];
  for (int i = 0; i < 200000; i++) {
    [huge appendBytes:"?? file\0" length:8];
  }
  GWGitStatusCounter *capped = [[[GWGitStatusCounter alloc] initWithLimit:100] autorelease];
  NSUInteger fed = 0;
  while (fed < [huge length] && ![capped reachedLimit]) {
    NSUInteger n = MIN((NSUInteger)4096, [huge length] - fed);
    [capped appendData:[huge subdataWithRange:NSMakeRange(fed, n)]];
    fed += n;
  }
  PASS([capped reachedLimit] && [capped count] == 100, "counting stops at the limit");
  PASS(fed < 4096 * 2, "after about two chunks, not after the whole output (%lu bytes)",
       (unsigned long)fed);
  [capped appendData:[huge subdataWithRange:NSMakeRange(0, 4096)]];
  PASS([capped count] == 100, "a chunk after the limit is ignored");
  GWGitStatusCounter *partial = [[[GWGitStatusCounter alloc] initWithLimit:100] autorelease];
  [partial appendData:[NSData dataWithBytes:"?? no end" length:9]];
  PASS([partial count] == 0, "a field without its end is not counted, like the parser");
  END_SET("S-EXT-109 count stops at the display cap")

  START_SET("S-EXT-107 changes made outside")
  PASS(GWGitChangeAffectsCount(@"/r", @"/r/src", NO, 100), "a change in the tree counts");
  PASS(GWGitChangeAffectsCount(@"/r", @"/r/src", YES, 0), "also while a count runs");
  PASS(!GWGitChangeAffectsCount(@"/r", @"/rx/src", NO, 100), "a change beside the tree does not");
  PASS(!GWGitChangeAffectsCount(@"/r", @"/r/.git", YES, 0),
       "git's own refresh of its index during a count does not");
  PASS(!GWGitChangeAffectsCount(@"/r", @"/r/.git/refs", NO, 1), "nor just after it");
  PASS(GWGitChangeAffectsCount(@"/r", @"/r/.git", NO, 100),
       "a commit made later in another program does");
  END_SET("S-EXT-107 changes made outside")

  [pool release];
  return 0;
}
