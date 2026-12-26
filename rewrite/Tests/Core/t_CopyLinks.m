/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a copy makes of items that are not plain files (S-OPS-315), with a
 * system installer's mirror copy (cpdup) as the behavior reference: hard
 * links inside the copied items stay links. */

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"dst");
  MakeFolder(root, @"src");
  MakeFolder(root, @"dst");
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *d = [[ScriptedDelegate new] autorelease];
  NSString *t = P(src, @"tree");
  NSString *c = P(dst, @"tree");

  MakeFolder(src, @"tree");
  MakeFolder(t, @"sub");
  WriteText(P(t, @"a.txt"), @"alpha");
  link([P(t, @"a.txt") fileSystemRepresentation],
       [P(t, @"sub/a-link.txt") fileSystemRepresentation]);
  link([P(t, @"a.txt") fileSystemRepresentation], [P(src, @"beside") fileSystemRepresentation]);
  WriteText(P(src, @"outside.txt"), @"out");
  link([P(src, @"outside.txt") fileSystemRepresentation],
       [P(t, @"only-name") fileSystemRepresentation]);
  WriteText(P(src, @"second.txt"), @"second");
  link([P(src, @"second.txt") fileSystemRepresentation],
       [P(src, @"second-link") fileSystemRepresentation]);

  GWOperation *op =
      Run(queue, GWOperationKindCopy, src, dst, @[ @"tree", @"second.txt", @"second-link" ], d);
  PASS(op.state == GWOperationStateDone && [d.errors count] == 0, "the items copy without an error")

  START_SET("hard links")
  struct stat one = StatOf(P(c, @"a.txt"));
  struct stat two = StatOf(P(c, @"sub/a-link.txt"));
  PASS(one.st_ino == two.st_ino && one.st_nlink == 2 && one.st_ino != StatOf(P(t, @"a.txt")).st_ino,
       "two hard links in the tree stay one file with two names in the copy")
  PASS([ReadText(P(c, @"sub/a-link.txt")) isEqual:@"alpha"], "the linked name reads the data")
  PASS(StatOf(P(c, @"only-name")).st_nlink == 1 && [ReadText(P(c, @"only-name")) isEqual:@"out"],
       "a file whose other names stay behind is copied as a file of its own")
  PASS(StatOf(P(dst, @"second.txt")).st_ino == StatOf(P(dst, @"second-link")).st_ino,
       "names of one file given as separate items of one copy stay linked")
  END_SET("hard links")

  RemoveFolder(root);
  [pool release];
  return 0;
}
