/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_CopyFidelity.m - a folder copied by an Option-drag keeps what the
 * mirror copy of a system installation (cpdup) keeps: hard links as links,
 * symbolic links as links (dangling ones too), FIFOs, every permission
 * bit, nanosecond dates with a folder's date set after its contents, the
 * holes of a sparse file, and beyond cpdup extended attributes and access
 * control lists.  S-OPS-315 to S-OPS-319.  The old application falls short
 * in places; those checks are hopes against it. */

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#if defined(__linux__)
#import <linux/fs.h>
#import <sys/ioctl.h>
#import <sys/xattr.h>
#endif

#if defined(__linux__)
#define MTIME(st) ((st).st_mtim)
#else
#define MTIME(st) ((st).st_mtimespec)
#endif

static NSFileManager *fm;

static struct stat statOf(NSString *p)
{
  struct stat st;

  memset(&st, 0, sizeof(st));
  lstat([p fileSystemRepresentation], &st);
  return st;
}

static void setDate(NSString *p, time_t seconds, long nanoseconds)
{
  struct timespec times[2];

  times[0].tv_sec = seconds;
  times[0].tv_nsec = nanoseconds;
  times[1] = times[0];
  utimensat(AT_FDCWD, [p fileSystemRepresentation], times, AT_SYMLINK_NOFOLLOW);
}

static BOOL sameDate(NSString *a, NSString *b)
{
  struct stat sa = statOf(a);
  struct stat sb = statOf(b);

  return MTIME(sa).tv_sec == MTIME(sb).tv_sec && MTIME(sa).tv_nsec == MTIME(sb).tv_nsec;
}

static NSString *in_(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent: name];
}

/* Copies name from src to dst by an Option-drag and waits until done (the
 * folder's own date, set last, has arrived). */
static BOOL copyByDrag(WTPClient *client, NSString *src, NSString *dst, NSString *name)
{
  NSNumber *win = ItemsOpen(client, src);
  NSDictionary *answer = [client.app dragItems: [NSArray arrayWithObject: name]
                                      inWindow: win
                                        toPath: dst
                                     modifiers: @"alt"];
  BOOL ok = [WTPClient succeeded: answer];

  ITEMS_WAIT(sameDate(in_(src, name), in_(dst, name)), 20.0);
  [client waitUntilIdle: 20.0];
  ItemsClose(client, win);
  return ok;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  fm = [NSFileManager defaultManager];
  START_SET("Items: what a copy keeps")
    NSString *root, *src, *dst, *t, *c;
    struct stat one, two, sparse;
    char text[64];
    ssize_t n;
    int fd;
    BOOL sparseSource;
#if defined(__linux__)
    BOOL attribute, nodump = NO;
    int flags = 0;
#endif

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"fidelity");
    src = in_(root, @"src");
    dst = in_(root, @"dst");
    t = in_(src, @"tree");
    c = in_(dst, @"tree");
    [fm createDirectoryAtPath: in_(t, @"sub") withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createDirectoryAtPath: dst withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(in_(t, @"a.txt"), @"alpha");
    link([in_(t, @"a.txt") fileSystemRepresentation], [in_(t, @"sub/a-link.txt") fileSystemRepresentation]);
    symlink("a.txt", [in_(t, @"rel") fileSystemRepresentation]);
    symlink("/nonexistent/wtp-target", [in_(t, @"dangling") fileSystemRepresentation]);
    ItemsWrite(in_(t, @"tool"), @"#!/bin/sh\n");
    chmod([in_(t, @"tool") fileSystemRepresentation], 04755);
    [fm createDirectoryAtPath: in_(t, @"shared") withIntermediateDirectories: NO attributes: nil error: NULL];
    chmod([in_(t, @"shared") fileSystemRepresentation], 02775);
    ItemsWrite(in_(t, @"precise"), @"p");
    setDate(in_(t, @"precise"), 1300000000, 123456789);
    fd = open([in_(t, @"sparse") fileSystemRepresentation], O_WRONLY | O_CREAT, 0644);
    ftruncate(fd, 32 << 20);
    pwrite(fd, "data", 4, 16 << 20);
    close(fd);
    sparseSource = statOf(in_(t, @"sparse")).st_blocks * 512 < (16 << 20);
#if defined(__linux__)
    attribute = setxattr([in_(t, @"a.txt") fileSystemRepresentation], "user.wtp.tag", "red", 3, 0) == 0;
    ItemsWrite(in_(t, @"nodump"), @"n");
    fd = open([in_(t, @"nodump") fileSystemRepresentation], O_RDONLY);
    if (fd >= 0 && ioctl(fd, FS_IOC_GETFLAGS, &flags) == 0)
      {
        flags |= FS_NODUMP_FL;
        nodump = ioctl(fd, FS_IOC_SETFLAGS, &flags) == 0;
      }
    if (fd >= 0)
      close(fd);
#endif
    setDate(in_(t, @"sub"), 1000000000, 5);
    setDate(t, 1000000000, 0);

    PASS(copyByDrag(client, src, dst, @"tree"), "the copy drag of a folder is accepted")
    PASS([[NSString stringWithContentsOfFile: in_(c, @"a.txt") encoding: NSUTF8StringEncoding error: NULL]
           isEqual: @"alpha"], "the folder is copied with its contents")

    one = statOf(in_(c, @"a.txt"));
    two = statOf(in_(c, @"sub/a-link.txt"));
    WTP_PASS_FIXED(one.st_ino != 0 && one.st_ino == two.st_ino, "S-OPS-315",
                   "two hard links in the folder stay one file with two names");
    n = readlink([in_(c, @"rel") fileSystemRepresentation], text, sizeof(text));
    PASS(n == 5 && memcmp(text, "a.txt", 5) == 0, "a link is copied as a link, not followed")
    n = readlink([in_(c, @"dangling") fileSystemRepresentation], text, sizeof(text));
    PASS(n == 23 && memcmp(text, "/nonexistent/wtp-target", 23) == 0, "a link to nothing is copied as it is")
    PASS((statOf(in_(c, @"tool")).st_mode & 07777) == 04755,
         "the set-user-ID bit is kept (%o)", (unsigned)(statOf(in_(c, @"tool")).st_mode & 07777))
    PASS((statOf(in_(c, @"shared")).st_mode & 07777) == 02775,
         "a folder keeps its set-group-ID bit (%o)", (unsigned)(statOf(in_(c, @"shared")).st_mode & 07777))
    WTP_PASS_FIXED(sameDate(in_(t, @"precise"), in_(c, @"precise")), "S-OPS-316",
                   "a file's date keeps its nanoseconds");
    PASS(sameDate(t, c), "the folder's date is set after its contents arrived")
    WTP_PASS_FIXED(sameDate(in_(t, @"sub"), in_(c, @"sub")), "S-OPS-316",
                   "an inner folder keeps its date to the nanosecond");
    sparse = statOf(in_(c, @"sparse"));
    PASS(sparse.st_size == (32 << 20), "a sparse file keeps its size")
#if defined(SEEK_HOLE)
    if (sparseSource)
      {
        WTP_PASS_FIXED(sparse.st_blocks * 512 < (16 << 20), "S-OPS-317", "a sparse file keeps its holes");
      }
#endif
#if defined(__linux__)
    if (attribute)
      {
        n = getxattr([in_(c, @"a.txt") fileSystemRepresentation], "user.wtp.tag", text, sizeof(text));
        PASS(n == 3 && memcmp(text, "red", 3) == 0, "an extended attribute travels with the copy")
      }
    if (nodump)
      {
        flags = 0;
        fd = open([in_(c, @"nodump") fileSystemRepresentation], O_RDONLY);
        if (fd >= 0)
          {
            ioctl(fd, FS_IOC_GETFLAGS, &flags);
            close(fd);
          }
        WTP_PASS_FIXED((flags & FS_NODUMP_FL) != 0, "S-OPS-319", "the nodump flag travels with the copy");
      }
#endif

    /* Last, in a folder of its own: a copier that opens a FIFO waits for a
     * writer forever. */
    [fm createDirectoryAtPath: in_(src, @"pipes") withIntermediateDirectories: NO attributes: nil error: NULL];
    mkfifo([in_(src, @"pipes/pipe") fileSystemRepresentation], 0640);
    setDate(in_(src, @"pipes"), 1000000000, 0);
    PASS(copyByDrag(client, src, dst, @"pipes"), "the copy drag of a folder with a FIFO is accepted")
    WTP_PASS_FIXED(S_ISFIFO(statOf(in_(dst, @"pipes/pipe")).st_mode) &&
                     (statOf(in_(dst, @"pipes/pipe")).st_mode & 07777) == 0640,
                   "S-OPS-315", "a FIFO is made anew with its permissions");

    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: what a copy keeps")
  [pool release];
  return 0;
}
