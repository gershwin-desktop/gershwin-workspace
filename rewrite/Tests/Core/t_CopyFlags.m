/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* File flags travel with a copy and are set last; an item locked by its
 * flags is unlocked to be replaced (S-OPS-319), as the mirror copy of a
 * system installation (cpdup) does.  What a user may set differs: nodump
 * is every owner's; immutable is the owner's own "uchg" on the BSDs and
 * the superuser's on Linux.  A check whose flag cannot be set here is
 * skipped with a note. */

#if defined(__linux__)
#define _GNU_SOURCE 1
#endif

#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>
#if defined(__linux__)
#include <linux/fs.h>
#include <sys/ioctl.h>
#endif

/* File flags: nodump is open to every owner, immutable needs the
 * superuser on Linux and is the user's own "uchg" on the BSDs. */
#if defined(__linux__)
static int LinuxFlags(NSString *path)
{
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK | O_NOFOLLOW);
  int flags = -1;
  if (fd >= 0) {
    if (ioctl(fd, FS_IOC_GETFLAGS, &flags) != 0) {
      flags = -1;
    }
    close(fd);
  }
  return flags;
}

static BOOL SetLinuxFlags(NSString *path, int flags)
{
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK | O_NOFOLLOW);
  if (fd < 0) {
    return NO;
  }
  BOOL ok = ioctl(fd, FS_IOC_SETFLAGS, &flags) == 0;
  close(fd);
  return ok;
}
#endif

static BOOL SetNoDump(NSString *path)
{
#if defined(__linux__)
  int flags = LinuxFlags(path);
  return flags >= 0 && SetLinuxFlags(path, flags | FS_NODUMP_FL);
#elif defined(UF_NODUMP)
  return chflags([path fileSystemRepresentation], UF_NODUMP) == 0;
#else
  (void)path;
  return NO;
#endif
}

static BOOL HasNoDump(NSString *path)
{
#if defined(__linux__)
  int flags = LinuxFlags(path);
  return flags >= 0 && (flags & FS_NODUMP_FL) != 0;
#elif defined(UF_NODUMP)
  return (StatOf(path).st_flags & UF_NODUMP) != 0;
#else
  (void)path;
  return NO;
#endif
}

static BOOL SetImmutable(NSString *path)
{
#if defined(__linux__)
  int flags = LinuxFlags(path);
  return flags >= 0 && SetLinuxFlags(path, flags | FS_IMMUTABLE_FL);
#elif defined(UF_IMMUTABLE)
  return chflags([path fileSystemRepresentation], UF_IMMUTABLE) == 0;
#else
  (void)path;
  return NO;
#endif
}

static BOOL IsImmutable(NSString *path)
{
#if defined(__linux__)
  int flags = LinuxFlags(path);
  return flags >= 0 && (flags & FS_IMMUTABLE_FL) != 0;
#elif defined(UF_IMMUTABLE)
  return (StatOf(path).st_flags & UF_IMMUTABLE) != 0;
#else
  (void)path;
  return NO;
#endif
}

static void ClearFlags(NSString *path)
{
#if defined(__linux__)
  int flags = LinuxFlags(path);
  if (flags >= 0) {
    SetLinuxFlags(path, flags & ~(FS_IMMUTABLE_FL | FS_APPEND_FL | FS_NODUMP_FL));
  }
#elif defined(UF_IMMUTABLE)
  chflags([path fileSystemRepresentation], 0);
#else
  (void)path;
#endif
}

static BOOL NoLeftovers(NSString *folder)
{
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder
                                                                             error:NULL]) {
    if ([name hasPrefix:@".gw-replace-"]) {
      return NO;
    }
  }
  return YES;
}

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
  WriteText(P(t, @"nodump"), @"n");
  BOOL nodump = SetNoDump(P(t, @"nodump"));
  MakeFolder(t, @"locked");
  WriteText(P(t, @"locked/inside"), @"in");
  WriteText(P(t, @"locked-file"), @"l");
  SetDate(P(t, @"locked-file"), 1100000000, 0);
  link([P(t, @"locked-file") fileSystemRepresentation],
       [P(t, @"second-name") fileSystemRepresentation]);
  SetDate(P(t, @"locked"), 1000000000, 0);
  BOOL immutable = SetImmutable(P(t, @"locked-file")) && SetImmutable(P(t, @"locked"));

  GWOperation *op = Run(queue, GWOperationKindCopy, src, dst, @[ @"tree" ], d);
  PASS(op.state == GWOperationStateDone && [d.errors count] == 0,
       "the tree copies without an error")

  if (nodump) {
    PASS(HasNoDump(P(c, @"nodump")), "the nodump flag travels with the copy")
  }
  else {
    NSLog(@"no nodump flag here: not checked");
  }
  if (immutable) {
    PASS(IsImmutable(P(c, @"locked-file")) && IsImmutable(P(c, @"locked")),
         "the immutable flag is set on the copy")
    PASS([ReadText(P(c, @"locked/inside")) isEqual:@"in"],
         "an immutable folder is filled before it is locked")
    PASS(SameDate(P(t, @"locked-file"), P(c, @"locked-file")) &&
             SameDate(P(t, @"locked"), P(c, @"locked")),
         "an immutable copy received its date before it was locked")
    PASS(StatOf(P(c, @"second-name")).st_ino == StatOf(P(c, @"locked-file")).st_ino,
         "an immutable file with two names keeps both as links")

    /* Replacing locked items: their flags are cleared first. */
    SetImmutable(P(c, @"locked-file"));
    SetImmutable(P(c, @"locked"));
    NSString *other = P(root, @"other");
    MakeFolder(root, @"other");
    WriteText(P(other, @"locked-file"), @"new");
    MakeFolder(other, @"locked");
    [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
    [d.conflictAnswers addObject:Answer(GWConflictChoiceReplace, NO)];
    op = Run(queue, GWOperationKindCopy, other, c, @[ @"locked-file", @"locked" ], d);
    PASS(op.state == GWOperationStateDone && [ReadText(P(c, @"locked-file")) isEqual:@"new"],
         "a locked file at the destination is replaced")
    PASS(!Exists(P(c, @"locked/inside")) && NoLeftovers(c),
         "a locked folder at the destination is replaced and nothing of it is left")
  }
  else {
    NSLog(@"no immutable flag for this user here: not checked");
  }

  for (NSString *path in @[
         P(t, @"locked"), P(t, @"locked-file"), P(c, @"locked"), P(c, @"locked-file"),
         P(c, @"second-name")
       ]) {
    ClearFlags(path);
  }
  RemoveFolder(root);
  [pool release];
  return 0;
}
