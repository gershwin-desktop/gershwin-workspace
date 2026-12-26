/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A copy keeps what a system installer's mirror copy keeps (the behavior
 * reference is cpdup): every permission bit, the owner where the copier
 * may set one, nanosecond dates given to folders after their contents
 * arrived (S-OPS-316), and the holes of sparse files (S-OPS-317).  Giving
 * an item to another user needs the superuser; that check runs only as
 * root. */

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
  BOOL superuser = geteuid() == 0;
  NSString *t = P(src, @"tree");
  NSString *c = P(dst, @"tree");

  MakeFolder(src, @"tree");
  MakeFolder(t, @"sub");
  WriteText(P(t, @"sub/inner"), @"i");
  WriteText(P(t, @"setuid"), @"#!/bin/sh\n");
  chmod([P(t, @"setuid") fileSystemRepresentation], 04755);
  MakeFolder(t, @"shared");
  chmod([P(t, @"shared") fileSystemRepresentation], 02775);
  MakeFolder(t, @"sticky");
  chmod([P(t, @"sticky") fileSystemRepresentation], 01777);
  MakeFolder(t, @"readonly");
  WriteText(P(t, @"readonly/inside"), @"x");
  chmod([P(t, @"readonly") fileSystemRepresentation], 0555);
  WriteText(P(t, @"precise"), @"p");
  SetDate(P(t, @"precise"), 1300000000, 123456789);
  /* 32 MiB with one written block in the middle. */
  int fd = open([P(t, @"sparse") fileSystemRepresentation], O_WRONLY | O_CREAT, 0644);
  ftruncate(fd, 32 << 20);
  pwrite(fd, "data", 4, 16 << 20);
  close(fd);
  BOOL sparseSource = StatOf(P(t, @"sparse")).st_blocks * 512 < (16 << 20);
  if (superuser) {
    WriteText(P(t, @"given"), @"g");
    chown([P(t, @"given") fileSystemRepresentation], 12345, 12346);
    chmod([P(t, @"given") fileSystemRepresentation], 06755);
    MakeFolder(t, @"given-folder");
    chown([P(t, @"given-folder") fileSystemRepresentation], 12345, 12346);
  }
  /* Last, as every entry made inside moves a folder's date. */
  SetDate(P(t, @"sub"), 1000000000, 5);
  SetDate(t, 1000000000, 0);

  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"tree" ], d);
  PASS(op.state == GWOperationStateDone && [d.errors count] == 0,
       "the tree copies without an error")

  START_SET("owners and permissions")
  PASS((StatOf(P(c, @"setuid")).st_mode & 07777) == 04755, "the set-user-ID bit is kept")
  PASS((StatOf(P(c, @"shared")).st_mode & 07777) == 02775, "a folder keeps its set-group-ID bit")
  PASS((StatOf(P(c, @"sticky")).st_mode & 07777) == 01777, "a folder keeps its sticky bit")
  PASS((StatOf(P(c, @"readonly")).st_mode & 07777) == 0555 &&
           [ReadText(P(c, @"readonly/inside")) isEqual:@"x"],
       "a read-only folder is filled first and made read-only after")
  if (superuser) {
    struct stat given = StatOf(P(c, @"given"));
    PASS(given.st_uid == 12345 && given.st_gid == 12346 && (given.st_mode & 07777) == 06755,
         "as root a file keeps another user's owner and group and its set-ID bits")
    struct stat folder = StatOf(P(c, @"given-folder"));
    PASS(folder.st_uid == 12345 && folder.st_gid == 12346,
         "as root a folder keeps another user's owner and group")
  }
  END_SET("owners and permissions")

  START_SET("dates")
  PASS(SameDate(t, c), "a folder's date is set after its contents arrived")
  PASS(SameDate(P(t, @"sub"), P(c, @"sub")), "a folder's date keeps its nanoseconds")
  PASS(SameDate(P(t, @"precise"), P(c, @"precise")), "a file's date keeps its nanoseconds")
  END_SET("dates")

  START_SET("sparse files")
  struct stat sparse = StatOf(P(c, @"sparse"));
  char middle[4] = { 0 };
  fd = open([P(c, @"sparse") fileSystemRepresentation], O_RDONLY);
  pread(fd, middle, 4, 16 << 20);
  close(fd);
  PASS(sparse.st_size == (32 << 20) && memcmp(middle, "data", 4) == 0,
       "a sparse file keeps its size and data")
#if defined(SEEK_HOLE)
  if (sparseSource) {
    PASS(sparse.st_blocks * 512 < (16 << 20), "a sparse file keeps its holes")
  }
  else {
    NSLog(@"this file system makes no holes: not checked");
  }
#endif
  END_SET("sparse files")

  START_SET("duplicate")
  op = Run(queue, GWOperationKindDuplicate, t, t, @[ @"sparse" ], nil);
  PASS(op.state == GWOperationStateDone &&
           StatOf(P(t, @"sparse copy")).st_blocks == StatOf(P(t, @"sparse")).st_blocks,
       "duplicate keeps the holes the same way")
  END_SET("duplicate")

  chmod([P(t, @"readonly") fileSystemRepresentation], 0755);
  chmod([P(c, @"readonly") fileSystemRepresentation], 0755);
  RemoveFolder(root);
  [pool release];
  return 0;
}
