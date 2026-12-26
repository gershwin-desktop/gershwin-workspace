/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a copy makes of items that are not plain files (S-OPS-315), with a
 * system installer's mirror copy (cpdup) as the behavior reference: hard
 * links inside the copied items stay links, symbolic links are copied as
 * links (dangling ones too) with their own owner and date, FIFOs are made
 * anew, and device nodes too when the copier is the superuser; those
 * checks run only as root. */

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>
#if defined(__linux__)
#include <sys/sysmacros.h>
#endif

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
  BOOL superuser = geteuid() == 0;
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
  symlink("a.txt", [P(t, @"rel") fileSystemRepresentation]);
  symlink("/nonexistent/gw-target", [P(t, @"dangling") fileSystemRepresentation]);
  SetDate(P(t, @"rel"), 1100000000, 0);
  mkfifo([P(t, @"pipe") fileSystemRepresentation], 0640);
  SetDate(P(t, @"pipe"), 1200000000, 0);
  if (superuser) {
    lchown([P(t, @"rel") fileSystemRepresentation], 12345, 12346);
    mknod([P(t, @"null") fileSystemRepresentation], S_IFCHR | 0666, makedev(1, 3));
    chmod([P(t, @"null") fileSystemRepresentation], 0666);
    mknod([P(t, @"disk") fileSystemRepresentation], S_IFBLK | 0640, makedev(7, 0));
    chown([P(t, @"disk") fileSystemRepresentation], 12345, 12346);
    SetDate(P(t, @"disk"), 1250000000, 0);
  }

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

  START_SET("symbolic links")
  char target[256];
  ssize_t n = readlink([P(c, @"rel") fileSystemRepresentation], target, sizeof(target));
  PASS(n == 5 && memcmp(target, "a.txt", 5) == 0 && S_ISLNK(StatOf(P(c, @"rel")).st_mode),
       "a link stays a link with its own text, not followed")
  n = readlink([P(c, @"dangling") fileSystemRepresentation], target, sizeof(target));
  PASS(n == 22 && memcmp(target, "/nonexistent/gw-target", 22) == 0,
       "a link to nothing is copied as it is")
  PASS(SameDate(P(t, @"rel"), P(c, @"rel")), "a link keeps its own date")
  if (superuser) {
    struct stat rel = StatOf(P(c, @"rel"));
    PASS(rel.st_uid == 12345 && rel.st_gid == 12346, "as root a link keeps its owner")
  }
  END_SET("symbolic links")

  START_SET("special files")
  struct stat pipe = StatOf(P(c, @"pipe"));
  PASS(S_ISFIFO(pipe.st_mode) && (pipe.st_mode & 07777) == 0640,
       "a FIFO is made anew with its mode")
  PASS(SameDate(P(t, @"pipe"), P(c, @"pipe")), "a FIFO keeps its date")
  if (superuser) {
    struct stat null = StatOf(P(c, @"null"));
    struct stat disk = StatOf(P(c, @"disk"));
    PASS(S_ISCHR(null.st_mode) && null.st_rdev == makedev(1, 3) && (null.st_mode & 07777) == 0666,
         "as root a character device is made anew with its numbers")
    PASS(S_ISBLK(disk.st_mode) && disk.st_rdev == makedev(7, 0) && (disk.st_mode & 07777) == 0640,
         "as root a block device is made anew with its numbers")
    PASS(disk.st_uid == 12345 && disk.st_gid == 12346 && SameDate(P(t, @"disk"), P(c, @"disk")),
         "as root a device keeps its owner and date")
  }
  else {
    NSLog(@"not the superuser: device nodes not checked");
  }
  END_SET("special files")

  RemoveFolder(root);
  [pool release];
  return 0;
}
